import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// The one journey editor. A new trip is an empty draft; an existing trip
/// opens with its saved route drawn on the map. Changing an endpoint or a
/// via replans on the map, a route that needs review is fixed by choosing
/// between the paused span's tracks on the same map, and every other field
/// of the record is kept unless the reader edits it. The host supplies the
/// panel chrome and persists the result of `onSave`.
///
/// The draft and its planning live in `TripDraftModel`; this view is the
/// shell: navigation bar, map, the form's sections, the sheets, and the events
/// that keep the model's derived state current.
struct JourneyEditorView: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    @Environment(ItineraryStore.self) private var itineraries: ItineraryStore?
    @Environment(RiddenRouteStore.self) private var riddenRoutes: RiddenRouteStore?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let train: Train
    let isNew: Bool
    let title: String
    /// Open straight into route repair, as the journey card's Repair route does.
    let startsWithRouteRepair: Bool
    /// Saved journeys, for group and suggestion catalogs.
    let suggestionTrains: [Train]
    let onCancel: () -> Void
    let onDraftMap: (DraftMapSnapshot) -> Void
    let onDraftPreview: (Train?) -> Void
    let compareRoutes: ((EditorRouteComparison?) -> Void)?
    let onSave: (Train) -> Void

    /// Alternatives drawn on the map. Each is an overlay with its own track;
    /// more than this is clutter on a phone and memory for nothing.
    nonisolated static let maximumDrawnRoutes = 4

    @Binding private var mapSelection: EditorMapSelection?
    @State var model: TripDraftModel
    private enum Step: Int, CaseIterable {
        case basics, route, review

        var label: String {
            switch self {
            case .basics: "ios.newTrip.stepBasics"
            case .route: "ios.newTrip.stepPath"
            case .review: "ios.newTrip.stepFinish"
            }
        }
    }

    @State private var step = Step.basics
    @State private var advancing = true
    @Namespace private var stepIndicator
    private var showsRoute: Bool { !isNew || step != .basics }
    private var planKey: String {
        guard !isNew || (showsRoute && model.requestedRouteIdentity == model.routeIdentity &&
                        model.routeEdited && model.timetableTrain == nil) else { return "" }
        return model.routeIdentity
    }

    private var saving: Bool { !isNew || step == .review }
    private var canAdvance: Bool {
        if isNew, step == .basics { return model.requiredInput == nil }
        return model.canSave && !model.fillingPasses
    }

    @State private var showsDiscardConfirmation = false
    @FocusState private var trainNumberFocused: Bool
    /// The reader's usual values on this route, offered under empty fields.
    @State private var historySuggestions: [TripDraftModel.Field: String] = [:]

    init(
        train: Train,
        isNew: Bool,
        title: String,
        startsWithRouteRepair: Bool = false,
        mapSelection: Binding<EditorMapSelection?> = .constant(nil),
        suggestionTrains: [Train] = [],
        onCancel: @escaping () -> Void,
        onDraftMap: @escaping (DraftMapSnapshot) -> Void = { _ in },
        onDraftPreview: @escaping (Train?) -> Void = { _ in },
        compareRoutes: ((EditorRouteComparison?) -> Void)? = nil,
        onSave: @escaping (Train) -> Void
    ) {
        _mapSelection = mapSelection
        self.train = train
        self.isNew = isNew
        self.title = title
        self.startsWithRouteRepair = startsWithRouteRepair
        self.suggestionTrains = suggestionTrains
        self.onCancel = onCancel
        self.onDraftMap = onDraftMap
        self.onDraftPreview = onDraftPreview
        self.compareRoutes = compareRoutes
        self.onSave = onSave
        _model = State(initialValue: TripDraftModel(train: train, isNew: isNew))
    }

    private var editorStack: some View {
        let hasEdits = !model.pendingTimeInput.isEmpty || model.isDirty(original: train)
        return NavigationStack {
            // Directly use the main Metal base map (no duplicate TripMapView):
            // draft pins and live PackTripSolver preview render on the main map.
            form
            // Inside the stack: the pushed pickers need its navigation destinations.
            .modifier(PlatformEntryNavigation())
            .modifier(EditorPresentations(model: model, train: train, suggestionTrains: suggestionTrains, compareRoutes: compareRoutes))
            .navigationTitle(title)
            .railInlineNavigation()
            .toolbar {
                RailEditingToolbar(
                    cancelTitle: Text(localization.text("ios.cancel", fallback: "Cancel")),
                    cancelID: "newTripCancel",
                    onCancel: {
                        if confirming { resumeEditing(); return }
                        if hasEdits { showsDiscardConfirmation = true } else { onCancel() }
                    },
                    confirmTitle: Text(saving ? text("save", fallback: "Save") : localization.text("ios.newTrip.advance")),
                    confirmID: saving ? "newTripSave" : "newTripNext",
                    canConfirm: canAdvance && !confirming,
                    plainWhenDisabled: true,
                    // ⌘S is disabled by the same condition as the button.
                    confirmShortcut: saving ? KeyboardShortcut("s", modifiers: .command) : nil,
                    onConfirm: {
                        if saving { commit(confirmedRemoval: false) }
                        else { move(to: step == .basics ? .route : .review) }
                    })
            }
        }
        .interactiveDismissDisabled(hasEdits)
        #if targetEnvironment(macCatalyst)
        .background {
            if hasEdits {
                editorCloseProtection.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        #endif
    }

    #if targetEnvironment(macCatalyst)
    @ViewBuilder private var editorCloseProtection: some View {
        #if compiler(>=6.4)
        if #available(macCatalyst 27.0, *) {
            EditorCloseGuard(
                title: localization.text("ios.editor.discardTitle"),
                message: localization.text("ios.editor.discardDetail"),
                discard: localization.text("ios.editor.discardChanges"),
                cancel: localization.text("ios.editor.keepEditing"))
        } else {
            LegacyEditorCloseGuard()
        }
        #else
        LegacyEditorCloseGuard()
        #endif
    }
    #endif

    private var observedStack: some View {
        editorStack
        .modifier(EditorMapActions(selection: $mapSelection, model: model, blocked: confirming,
                                   returnToRoute: { if step == .review { move(to: .route) } }))
        #if DEBUG
        .onChange(of: [model.package != nil, model.origin != nil, model.destination != nil, model.canSave], initial: true) { _, flags in
            RailTrace.record("editor.state", "package=\(flags[0]) origin=\(flags[1]) destination=\(flags[2]) ready=\(flags[3])")
        }
        #endif
        .onChange(of: model.draft, initial: true) { _, value in
            model.detailIssues = RideDraftValidation.issues(
                for: value, originalID: train.id, existingIDs: itineraries?.trainIDs ?? [])
            model.saveIssues = []
        }
        .onChange(of: [model.draft.stops.first?.n02StationCode, model.draft.stops.last?.n02StationCode]) { _, _ in
            // A stop edited to another station moves the saved route's end.
            if model.showsRecordRoute, let catalog = model.catalog { model.seedStations(from: catalog) }
        }
        // Waits for the package, the seeded stations and the route status:
        // a status still resolving has no gaps yet, and a later one retries.
        .task(id: [model.package != nil, model.seededStationIdentity != nil, repairGaps != nil]) {
            guard startsWithRouteRepair, !model.repairStarted, model.package != nil,
                  model.seededStationIdentity != nil, repairGaps != nil else { return }
            model.startRepair(gaps: repairGaps, text: repairText)
        }
        .onChange(of: model.repair.pause) { _, pause in
            if pause != nil { model.mapFitRevision += 1 }
        }
        .task(id: showsRoute ? model.directionKey : nil) {
            if showsRoute { await model.loadDirections(original: train) }
        }
        .onChange(of: draftPreviewSignature, initial: true) { _, _ in
            publishMainMapDraft()
        }
        .onDisappear {
            onDraftPreview(nil)
            model.repair.cancel()
        }
        .onChange(of: model.departure) { _, newValue in
            model.departureChanged(to: newValue)
        }
        .onChange(of: model.dayString(model.departure), initial: true) { _, _ in
            publishMainMapDraft()
        }
        .onChange(of: model.arrival) { _, _ in
            model.saveIssues = []
        }
        .onChange(of: model.trainType) { _, _ in
            model.saveIssues = []
        }
        .onChange(of: model.trainNumber) { _, _ in
            model.saveIssues = []
        }
        .onChange(of: model.companyName) { _, _ in
            model.saveIssues = []
        }
        .task(id: model.region.code) {
            await RegistryIdentityLookup.waitUntilSettled(region: model.region.code)
            model.registryEpoch += 1
        }
        .onChange(of: model.region) { old, _ in
            model.regionChanged(from: old)
        }
        .onChange(of: model.origin) { _, _ in
            model.allowUnverifiedConnections = false
            model.refreshCompanyCache()
        }
        .onChange(of: model.destination) { _, _ in
            model.allowUnverifiedConnections = false
            model.refreshCompanyCache()
        }
        .onChange(of: model.vias) { _, _ in
            model.allowUnverifiedConnections = false
        }
        .onChange(of: model.endpointIdentity) { _, _ in
            // Frame the trip as soon as an endpoint moves, before the route arrives.
            model.mapFitRevision += 1
        }
        .onChange(of: model.companyOptions) { _, options in
            if !model.companyName.isEmpty, !options.contains(model.companyName), model.companyName != model.seed.company {
                model.companyName = ""
            }
        }
        .onChange(of: model.selectedCorridorID) { _, _ in
            model.autofillFailed = false
            model.saveIssues = []
        }
    }

    var body: some View {
        observedStack
        .task(id: model.region) { await model.loadRegion() }
        .task(id: model.catalog != nil) { await model.locateNearbyStations() }
        .task(id: [model.region.code, model.origin?.name, model.destination?.name, model.originLine?.name]) {
            let values = await model.historySuggestions(among: suggestionTrains)
            guard !Task.isCancelled else { return }
            historySuggestions = values
        }
        .onDisappear { model.ticketMatchTask?.cancel() }
        .task(id: model.guidanceKey) { await model.updateGuidance() }
        .onChange(of: model.routeIdentity) { _, _ in compareRoutes?(nil) }
        .task(id: planKey) {
            guard !planKey.isEmpty else {
                model.searching = false
                if isNew, model.plannedIdentity != model.routeIdentity {
                    model.sections = []
                    model.outcome = nil
                    model.selectedCorridorID = nil
                }
                return
            }
            guard !isNew || model.plannedIdentity != model.routeIdentity else { return }
            await model.planRoute()
        }
#if DEBUG
        // UI tests stand in for the camera: the lines a scan would read.
        .task(id: model.catalog != nil) {
            guard isNew, model.catalog != nil, model.ticketFillCount == nil, let region = model.ticketRegion,
                  let raw = UITestLaunchConfiguration.current[.ticket], !raw.isEmpty else { return }
            let lines = raw.split(separator: "|").map { RecognizedLine(text: String($0)) }
            model.fillFromTicket(TicketParser.parse(lines: lines, region: region))
        }
        // Test control channel: lend this editor's own actions (AppControlHost).
        .modifier(AppControlEditorRegistration(handle: appControlHandle))
#endif
    }

    private var confirming: Bool { showsDiscardConfirmation || model.removal != nil }

    private func resumeEditing() {
        showsDiscardConfirmation = false
        model.removal = nil
    }

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let request = model.removal {
                Text(localization.text("ios.routeGuide.removalTitle")).font(.headline)
                Text(localization.text("ios.routeGuide.removalDetail",
                    params: ["stations": .string(request.stations.joined(separator: "、"))]))
                Button(localization.text("ios.routeGuide.removeAndApply"), role: .destructive) {
                    RailTrace.mark("Button")
                    resumeEditing()
                    switch request.action {
                    case .save: commit(confirmedRemoval: true)
                    case .repair(let index): model.chooseRepair(index, confirmedRemoval: true, text: repairText)
                    }
                }
                .accessibilityIdentifier("newTripRemoveStops")
            } else {
                Text(localization.text("ios.editor.discardTitle")).font(.headline)
                Text(localization.text("ios.editor.discardDetail"))
                Button(localization.text("ios.editor.discardChanges"), role: .destructive) { RailTrace.mark("Button"); onCancel() }
                    .accessibilityIdentifier("newTripDiscard")
            }
            Button(localization.text("ios.editor.keepEditing"), action: { [perform = resumeEditing] in RailTrace.mark("Button"); perform() })
        }
        .buttonStyle(.railSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }

    private func move(to target: Step) {
        guard !confirming, target != step else { return }
        if target.rawValue > step.rawValue {
            guard target.rawValue == step.rawValue + 1, canAdvance else { return }
        }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        compareRoutes?(nil)
        advancing = target.rawValue > step.rawValue
        step = target
    }

    private var progress: some View {
        HStack(spacing: RailSpacing.s8) {
            ForEach(Step.allCases, id: \.rawValue) { item in
                let current = step == item
                let done = item.rawValue < step.rawValue
                Button { RailTrace.mark("Button"); move(to: item) } label: {
                    VStack(spacing: RailSpacing.s8) {
                        HStack(spacing: 4) {
                            if done { Image(systemName: "checkmark") }
                            else { Text("\(item.rawValue + 1)").monospacedDigit() }
                            Text(localization.text(item.label)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .font(.subheadline.weight(current ? .semibold : .medium))
                        .contentTransition(reduceMotion ? .opacity : .interpolate)
                        .foregroundStyle(done || current ? RailPalette.accent : Color.primary)
                        Capsule()
                            .fill(done ? RailPalette.accent.opacity(0.38) : Color.secondary.opacity(0.15))
                            .frame(height: RailSize.indicator)
                            .overlay {
                                if current {
                                    Capsule().fill(.tint)
                                        .railSelectionIndicator(in: stepIndicator, reduceMotion: reduceMotion)
                                }
                            }
                    }
                    .frame(maxWidth: .infinity, minHeight: RailSize.touch)
                    .contentShape(.rect)
                }
                .buttonStyle(RailPressStyle())
                .disabled(!current && !done && (!canAdvance || item.rawValue != step.rawValue + 1))
                .accessibilityAddTraits(current ? .isSelected : [])
                .accessibilityIdentifier("newTripStep-\(item.rawValue)")
            }
        }
        .padding(.horizontal, RailSpacing.screenInset)
        .railAnimation(RailMotion.selection, value: step, reduceMotion: reduceMotion)
        .sensoryFeedback(.selection, trigger: step)
    }

    private func jump(to anchor: EditorAnchor, proxy: ScrollViewProxy) {
        if isNew {
            let target: Step = switch anchor {
            case .fill, .time, .service: .basics
            case .origin: step == .basics ? .basics : .route
            case .route, .stops: .route
            default: .review
            }
            move(to: target)
        }
        Task { @MainActor in
            await Task.yield()
            withAnimation(reduceMotion ? nil : RailMotion.spring) { proxy.scrollTo(anchor.rawValue, anchor: .top) }
        }
    }

    private var form: some View {
        ScrollViewReader { proxy in
            ZStack {
                formContent
                    .id(step)
                    .transition(RailMotion.page(forward: advancing, reduceMotion: reduceMotion))
            }
                .railViewportHits()
                .railAnimation(RailMotion.navigation, value: step, reduceMotion: reduceMotion)
                .disabled(confirming)
                .railPinnedBar(edge: .top) {
                    if confirming {
                        confirmation.transition(RailMotion.disclosure(reduceMotion: reduceMotion))
                    } else if isNew {
                        VStack(spacing: 0) {
                            progress
                            if let blocker = model.saveBlocker, step != .basics || model.requiredInput != nil,
                               blocker != .findingRoute || !model.awaitingRouteRequest {
                                let confirmDate = blocker == .dateRequired && !model.pendingTimeInput.contains(.date)
                                Button {
                                    RailTrace.mark("Button")
                                    if confirmDate {
                                        model.setDay(model.departure, isDeparture: true)
                                    } else {
                                        jump(to: blocker.anchor, proxy: proxy)
                                    }
                                } label: {
                                    Label(confirmDate
                                        ? localization.text("ios.editor.useSelectedDate") + " " + model.dayString(model.departure)
                                        : localization.text(blocker.key),
                                        systemImage: confirmDate ? "calendar.badge.checkmark" : "arrow.down.circle")
                                        .font(.subheadline.weight(.medium))
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(nil)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                                        .padding(.horizontal, RailSpacing.screenInset)
                                }
                                .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                                .foregroundStyle(.primary)
                                .accessibilityIdentifier("newTripSaveStatus")
                            }
                            if !model.saveIssues.isEmpty || model.autofillFailed {
                                EditorSaveStatusRow(model: model) { jump(to: $0, proxy: proxy) }
                            }
                        }
                    } else {
                        EditorSaveStatusRow(model: model) { jump(to: $0, proxy: proxy) }
                    }
                }
                .railAnimation(RailMotion.enter, value: confirming, reduceMotion: reduceMotion)
        }
    }

    private var reviewSummary: some View {
        Section {
            VStack(alignment: .leading, spacing: 9) {
                Text([model.dayString(model.departure), model.resolvedTrainNumber]
                    .filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                ForEach([true, false], id: \.self) { start in
                    HStack(spacing: 10) {
                        Image(systemName: start ? "circle" : "circle.inset.filled").foregroundStyle(.tint)
                        Text(stationTitle(start ? model.origin : model.destination)).font(.headline)
                        Spacer()
                        if let clock = model.scheduledClock(isDeparture: start) {
                            Text(JourneyTimeText.compact(clock)).font(.headline.monospacedDigit())
                        }
                    }
                }
                let names = model.routeLineIDs.compactMap { id -> String? in
                    guard let name = model.databaseLineName(for: id) ?? model.lineName(for: id) else { return nil }
                    if model.region == .jp, localization.language == .en {
                        return JapaneseRailNames.shared?.line(id: id, name: name) ?? name
                    }
                    return name
                }
                if !names.isEmpty { Text(names.joined(separator: " → ")).font(.subheadline).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 5)
        }
    }

    private var formContent: some View {
        RailMenuForm {
            if model.loadFailed {
                RailStatusLabel(kind: .error, text: text(
                    "loadFailed", fallback: "The rail data for this region could not be loaded."))
            }
            if !isNew || step == .basics {
                EditorQuickFillSection(model: model)
                EditorStationsSection(model: model, showsInsertions: !isNew)
                EditorTimeSection(model: model, advanceFromArrival: { trainNumberFocused = true })
                EditorServiceSection(model: model, suggestions: historySuggestions, numberFocus: $trainNumberFocused)
            }
            if !isNew || step == .route {
                if isNew { EditorStationsSection(model: model) }
                if model.awaitingRouteRequest {
                    Section {
                        Button { RailTrace.mark("Button"); model.requestRoutes() } label: {
                            Label(localization.text("ios.newTrip.findRoutes"), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                .frame(maxWidth: .infinity, minHeight: RailSize.touch)
                        }
                        .buttonStyle(.railPrimary(fillsWidth: true))
                        .disabled(model.requiredInput != nil || model.package == nil || model.invalidNewOrder)
                        .accessibilityIdentifier("newTripFindRoutes")
                        .id(EditorAnchor.route.rawValue)
                    } footer: {
                        Text(localization.text("ios.newTrip.beforeRoutes"))
                    }
                } else if model.timetableTrain != nil || model.hasRecordRoute || (model.origin != nil && model.destination != nil) {
                    EditorRouteSection(model: model, original: train, reviewGaps: reviewGaps, compareRoutes: compareRoutes)
                }
                if model.isNewTrip, model.requiredInput == nil, !model.awaitingRouteRequest {
                    EditorStationFill(model: model, original: train)
                }
                JourneyEditorDetails(
                    draft: $model.draft, region: model.region, showsStops: model.showsRecordRoute,
                    suggestionTrains: suggestionTrains, issues: model.detailIssues,
                    expanded: $model.detailsExpanded, part: .stops, stationModel: model)
            }
            if !isNew || step == .review {
                if isNew { reviewSummary }
                EditorStatusSection(model: model)
                EditorVehicleSection(model: model, suggestions: historySuggestions)
                EditorTicketSection(model: model)
                JourneyEditorDetails(
                    draft: $model.draft, region: model.region, showsStops: model.showsRecordRoute,
                    suggestionTrains: suggestionTrains, issues: model.detailIssues,
                    expanded: $model.detailsExpanded, part: .more, stationModel: model)
            }
        }
        .tripEntryForm()
        .accessibilityIdentifier("newTripForm")
        .scrollDismissesKeyboard(.interactively)
        // Number pads (cars, car ridden, fare) have no Return key.
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(localization.text("ios.done", fallback: "Done")) {
                    RailTrace.mark("Button")
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .accessibilityIdentifier("newTripKeyboardDone")
            }
        }
    }

    private func commit(confirmedRemoval: Bool) {
        model.commit(
            confirmedRemoval: confirmedRemoval, original: train,
            existingIDs: itineraries?.trainIDs ?? [], onSave: onSave)
    }

    // MARK: - saved route and repair

    /// Gaps the route status reported for the saved journey, while the draft
    /// still visits the same stations. Nil when nothing needs repair.
    private var repairGaps: [RouteRepair.Gap]? {
        reviewGaps?.map(RouteRepair.Gap.init)
    }

    private var reviewGaps: [SectionGap]? {
        guard !isNew, model.showsRecordRoute,
              model.draft.stops.count == train.stops.count,
              zip(model.draft.stops, train.stops).allSatisfy({
                  $0.n02StationCode == $1.n02StationCode && $0.name == $1.name
              }),
              let status = riddenRoutes?.status(
                  forTrainID: train.id,
                  pendingConfirmationIDs: itineraries?.pendingConfirmationIDs ?? []),
              case .needsReview(_, _, let gaps) = status, !gaps.isEmpty else { return nil }
        return gaps
    }
}

/// Every editor destination stays in the panel’s navigation stack.
private struct EditorPresentations: ViewModifier {
    @Bindable var model: TripDraftModel
    let train: Train
    let suggestionTrains: [Train]

    var compareRoutes: ((EditorRouteComparison?) -> Void)?

    /// An empty station field starts with the search box focused.
    private func startsEmpty(_ field: TripDraftModel.StationField) -> Bool {
        switch field {
        case .origin: model.origin == nil
        case .destination: model.destination == nil
        case .via: true
        }
    }

    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $model.showsTicketScan) {
                if let region = model.ticketRegion {
                    TicketScanView(region: region) { reading in model.fillFromTicket(reading) }
                }
            }
            .navigationDestination(isPresented: $model.showsFillDetails) {
                EditorFillDetailsSheet(model: model, original: train)
            }
            .onChange(of: model.showsFillDetails) { _, open in
                if !open {
                    model.showsCompletion = false
                    model.showsTimetablePicker = false
                }
            }
            .navigationDestination(isPresented: $model.showsVehiclePicker) {
                VehiclePickerView(
                    vehicleType: model.readerBinding(
                        .vehicleType, get: { model.draft.vehicleType }, set: { model.draft.vehicleType = $0 }),
                    suggestions: model.vehicleSuggestions(among: suggestionTrains))
            }
            .navigationDestination(for: RecordedServiceDestination.self) { destination in
                ServiceRangeEditorView(train: $model.draft, leg: destination.leg)
            }
            .navigationDestination(for: RecordedStopDestination.self) { destination in
                RecordedStopEditor(draft: $model.draft, stationModel: model, index: destination.index)
            }
            .navigationDestination(item: $model.stationEdit) { edit in
                StationPickerView(
                    regionCode: model.region.code,
                    rideDate: model.dateChosen ? model.dayString(model.departure) : nil,
                    onSelectWithLine: { station, _, id in model.selectStation(station, id: id, for: edit) },
                    focusesSearchOnAppear: true,
                    stationAllowed: { model.allows(edit, station: $0) },
                    preferredLineIDs: Set(model.routeLineIDs))
            }
            .navigationDestination(item: $model.insertion) { insertion in
                EditorInsertionView(model: model, insertion: insertion, compareRoutes: compareRoutes)
            }
            .navigationDestination(item: $model.picking) { field in
                if model.catalog != nil {
                    EndpointPicker(model: model, field: field, focusesSearch: startsEmpty(field))
                }
            }
    }
}

extension JourneyEditorView {
    var draftPreviewSignature: String {
        let o = model.origin?.key.sourceCode ?? ""
        let d = model.destination?.key.sourceCode ?? ""
        let vs = model.vias.map(\.station.key.sourceCode).joined(separator: ",")
        let day = model.dayString(model.departure)
        let depClock = model.scheduledClock(isDeparture: true) ?? ""
        let arrClock = model.scheduledClock(isDeparture: false) ?? ""
        let visits = (model.timetableTrain?.stops ?? model.draft.stops).map { $0.n02StationCode ?? "" }
        let corr = (showsRoute ? "route|" : "pins|") + (model.selectedCorridor?.id ?? "") + visits.joined(separator: ",")
        return "\(model.region.code)|\(o)|\(vs)|\(d)|\(day)|\(depClock)|\(arrClock)|\(model.trainType)|\(model.resolvedTrainNumber)|\(model.companyName)|\(corr)|\(model.routeEdited)"
    }

    func publishMainMapDraft() {
        let day = model.dayString(model.departure)
        var stations: [(station: CatalogStation, stopType: String, id: UUID)] = []
        if let origin = model.origin { stations.append((origin, "origin", model.originPinID)) }
        for via in model.vias { stations.append((via.station, "stop", via.id)) }
        if let destination = model.destination { stations.append((destination, "destination", model.destinationPinID)) }

        let depTimeText = model.scheduledClock(isDeparture: true) ?? ""
        let arrTimeText = model.scheduledClock(isDeparture: false) ?? ""
        let arrDayOffset = !arrTimeText.isEmpty
            ? model.extraDays(from: model.headerServiceDate(), to: model.arrival)
            : 0
        let pins: [DraftStopPin] = stations.map { item in
            let timeText: String
            let dayOffset: Int
            switch item.stopType {
            case "origin":
                timeText = depTimeText
                dayOffset = 0
            case "destination":
                timeText = arrTimeText
                dayOffset = arrDayOffset
            default:
                timeText = ""
                dayOffset = 0
            }
            return DraftStopPin(
                occurrenceID: item.id,
                name: item.station.name,
                stopType: item.stopType,
                timeText: timeText,
                dayOffset: dayOffset,
                latitude: item.station.latitude,
                longitude: item.station.longitude)
        }
        model.draftMapRevision += 1
        onDraftMap(DraftMapSnapshot(
            revision: model.draftMapRevision, pins: pins, networkRideDate: day))

        guard showsRoute, stations.count >= 2 else {
            onDraftPreview(nil)
            return
        }
        var preview: Train
        if let timetable = model.timetableTrain {
            preview = model.timetableResult(timetable, original: train)
        } else if let corridor = model.selectedCorridor, let built = model.corridorDraft(for: corridor) {
            preview = built
        } else if !model.routeEdited, model.draft.stops.count >= 2 {
            preview = model.draft
            preview.region = model.region.code
            preview.date = day
            if !model.trainType.isEmpty { preview.trainType = model.trainType }
            if !model.companyName.isEmpty { preview.company = model.companyName }
        } else if isNew {
            // The renderer can solve a two-stop train by itself. Never pass
            // that scaffold while the reader is still deciding a section.
            onDraftPreview(nil)
            return
        } else {
            preview = model.draft
            preview.region = model.region.code
            preview.date = day
            preview.trainType = model.trainType
            if !model.companyName.isEmpty { preview.company = model.companyName }
            preview.routeSections = nil
            preview.stops = stations.map { item in
                Stop(
                    name: item.station.name,
                    n02StationCode: item.station.key.sourceCode,
                    stopType: item.stopType,
                    rideSegment: true)
            }
        }
        preview.id = "__draft_preview__"
        preview.visible = true
        preview.routeConfirmation = nil
        onDraftPreview(preview)
    }
}

#if DEBUG
extension JourneyEditorView {
    /// This editor's own station assignment, planner state, section choice and
    /// save, for the test control channel; see `AppControlHost`.
    var appControlHandle: AppControlEditorHandle {
        AppControlEditorHandle(
            trainID: train.id, isNew: isNew,
            isReady: { (model.catalog != nil && model.package != nil) || model.loadFailed },
            loadFailed: { model.loadFailed },
            region: { model.region.code },
            station: { query in
                let exact = model.mapStations.filter { $0.key.sourceCode == query }
                if !exact.isEmpty { return exact }
                let named = model.mapStations.filter { $0.name == query }
                return named.isEmpty ? model.mapStations.filter { $0.aliases.contains(query) } : named
            },
            setRoute: { from, to, via in
                if let from { model.assign(from, to: .origin, reduceMotion: reduceMotion) }
                if let to { model.assign(to, to: .destination, reduceMotion: reduceMotion) }
                if let via {
                    model.vias = []
                    for station in via { model.assign(station, to: .via, reduceMotion: reduceMotion) }
                }
            },
            setDay: { day in
                let clock = model.region.clock
                guard let target = RecordDate.date(from: day, in: clock),
                      let current = RecordDate.date(from: model.dayString(model.departure), in: clock) else { return }
                let moved = clock.calendar.dateComponents([.day], from: current, to: target).day ?? 0
                model.departure = clock.calendar.date(byAdding: .day, value: moved, to: model.departure) ?? model.departure
            },
            requestPlan: {
                if isNew, model.requiredInput == nil {
                    step = .route
                    model.requestRoutes()
                }
            },
            choose: { id, index in
                guard model.sections.indices.contains(index),
                      model.sections[index].candidates.contains(where: { $0.id == id }) else { return false }
                model.choose(id, inSection: index)
                return true
            },
            commit: { confirmed in commit(confirmedRemoval: confirmed) },
            snapshot: { appControlSnapshot },
            autofillProbe: { appControlAutofillProbe },
            fillTicket: { lines in
                guard let region = model.ticketRegion else { return ["error": "no paper tickets in this region"] }
                let reading = TicketParser.parse(lines: lines.map { RecognizedLine(text: $0) }, region: region)
                let written = model.fillFromTicket(reading)
                return [
                    "written": .number(Double(written)),
                    "filled": .object(model.filledBy.reduce(into: [:]) { result, item in
                        result[String(describing: item.key)] = .string(item.value.rawValue)
                    }),
                    "trainNumber": .string(model.trainNumber), "trainType": .string(model.trainType),
                    "origin": .string(model.origin?.name ?? ""), "destination": .string(model.destination?.name ?? ""),
                    "departure": .string(model.dayString(model.departure) + " " + model.clock(model.departure, extraDays: 0)),
                ]
            })
    }

    /// What `corridorDraft(for:)` hands `LocalJourneyAutofill.proposal` for the
    /// selected corridor, rebuilt without side effects, for diagnosing a save
    /// that ends in `autofillFailed`. Mirrors the endpoint replacement there.
    private var appControlAutofillProbe: AppControlJSON {
        func encode(_ value: some Encodable) -> AppControlJSON {
            (try? JSONEncoder().encode(value)).flatMap { try? JSONDecoder().decode(AppControlJSON.self, from: $0) } ?? .null
        }
        guard let corridor = model.selectedCorridor, let origin = model.origin, let destination = model.destination else {
            return ["selectedCorridor": .null, "hasRecordRoute": .bool(model.hasRecordRoute), "draft": encode(model.draft)]
        }
        var input = model.draft
        input.region = model.region.code
        let replaced = !model.hasRecordRoute || input.stops.count < 2
        if replaced {
            input.stops = [
                model.endpointStop(origin, stationID: model.originStationID, stopType: "origin", ridden: model.isRidden),
                model.endpointStop(destination, stationID: model.destinationStationID, stopType: "destination", ridden: model.isRidden),
            ]
        }
        let proposal = LocalJourneyAutofill.proposal(train: input, choice: corridor.choice)
        let sections = input.routeSections ?? []
        return [
            "hasRecordRoute": .bool(model.hasRecordRoute),
            "region": .string(model.region.code),
            "endpointsReplaced": .bool(replaced),
            "corridorID": .string(corridor.id),
            "corridorLineIDs": .array(corridor.choice.lineIDs.map { .string($0) }),
            "corridorSectionCount": .number(Double(corridor.choice.sectionCodes.count)),
            "draft": encode(model.draft),
            "input": encode(input),
            "inputRouteSectionCount": .number(Double(sections.count)),
            "inputFirstSection": sections.first.map(encode) ?? .null,
            "inputLastSection": sections.last.map(encode) ?? .null,
            "inputRouteConfirmation": encode(input.routeConfirmation),
            "proposalNil": .bool(proposal == nil),
            "proposalStopCount": .number(Double(proposal?.train.stops.count ?? -1)),
            "candidateTrainNil": .bool(model.candidateTrain(for: corridor) == nil),
            "corridorDraftNil": .bool(model.corridorDraft(for: corridor) == nil),
        ]
    }

    private var appControlSnapshot: AppControlEditorSnapshot {
        typealias Snapshot = AppControlEditorSnapshot
        let planned = model.plannedIdentity == model.routeIdentity
        let notices: [String] = [
            model.timetableTrain != nil ? "timetableApplied" : nil,
            model.awaitingRouteRequest ? "awaitingRouteRequest" : nil,
            model.loadFailed ? "loadFailed" : nil,
            model.autofillFailed ? "autofillFailed" : nil,
            model.corridorsRemovedByDate ? "corridorsHiddenByDate" : nil,
            model.routeProofFailure.map { "routeProofFailure: \($0)" },
            model.historicalSaveAllowed ? "historicalSaveAllowed" : nil,
        ].compactMap { $0 }
        let sectionList = model.sections.enumerated().map { index, section in
            let (name, detail) = Snapshot.outcomeName(section.outcome)
            let notice: String? = switch model.historicalNotice(for: section) {
            case .info: "info"
            case .warning: "warning"
            case nil: nil
            }
            let probe: String? = switch section.historicalProbe {
            case .some(.current): "current"
            case .some(.historicalOnly): "historicalOnly"
            case .some(.none): "none"
            case nil: nil
            }
            return Snapshot.Section(
                key: section.key, index: index, from: section.fromName, to: section.toName, outcome: name, outcomeDetail: detail,
                candidates: section.candidates.map {
                    Snapshot.candidate($0, proven: section.proven, historical: section.historical)
                },
                chosen: model.choice(for: section), historicalNotice: notice, historicalProbe: probe,
                proofFailure: section.proofFailure, removedByDate: section.removedByDate)
        }
        let corridor = model.selectedCorridor
        let removalStations: [String]? = model.removal.flatMap { request -> [String]? in
            if case .save = request.action { return request.stations }
            return nil
        }
        return AppControlEditorSnapshot(
            trainID: train.id, isNew: isNew, region: model.region.code,
            ready: model.catalog != nil && model.package != nil, searching: model.searching, planned: planned,
            routeEdited: model.routeEdited, canSave: model.canSave, date: model.dayString(model.departure),
            origin: model.origin.map {
                Snapshot.Station(code: $0.key.sourceCode, name: $0.name, stationID: model.originStationID, lineID: model.originLine?.id)
            },
            destination: model.destination.map {
                Snapshot.Station(code: $0.key.sourceCode, name: $0.name, stationID: model.destinationStationID,
                                 lineID: model.destinationLine?.id)
            },
            vias: model.vias.map { Snapshot.Station(code: $0.station.key.sourceCode, name: $0.station.name) },
            sections: sectionList, pendingSections: model.pendingSections, selectedCorridorID: model.selectedCorridorID,
            joinedOutcome: model.outcome.map { Snapshot.outcomeName($0).0 },
            passStations: corridor?.choice.stations.map { Snapshot.Station(code: $0.code, name: $0.name) } ?? [],
            conflicts: corridor.map { model.corridorConflicts($0).map(\.name) } ?? [],
            removalPending: removalStations,
            notices: notices,
            saveIssues: model.saveIssues.map { "\($0.severity):\($0.field):\($0.literal ?? $0.key)" },
            sectionChoices: model.sectionChoices.reduce(into: [:]) { result, item in
                result[item.key.replacingOccurrences(of: "\u{1f}", with: "|")] = item.value
            },
            allowUnverifiedConnections: model.allowUnverifiedConnections,
            physicallyResolvedCorridorIDs: model.physicallyResolvedCorridorIDs.sorted(),
            trainType: model.trainType, company: model.companyName)
    }
}

/// Registers the open editor with the control channel while it is on screen.
private struct AppControlEditorRegistration: ViewModifier {
    let handle: AppControlEditorHandle
    @State private var token = UUID()
    func body(content: Content) -> some View {
        content
            .onAppear { AppControlHost.shared.register(editor: handle, token: token) }
            .onDisappear { AppControlHost.shared.unregister(editor: token) }
    }
}
#endif

#if targetEnvironment(macCatalyst) && compiler(>=6.4)
/// A Catalyst window can close independently of its sheets. Install the
/// system confirmation only in the scene actually hosting the dirty editor.
@available(macCatalyst 27.0, *)
struct EditorCloseGuard: UIViewRepresentable {
    let title: String
    let message: String
    let discard: String
    let cancel: String

    final class Probe: UIView {
        weak var scene: UIWindowScene?
        var previous: UISceneClosureConfirmation?
        var confirmation: UISceneClosureConfirmation?
        var configuredTitle: String?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attach(to: window?.windowScene)
        }

        func attach(to next: UIWindowScene?) {
            guard scene !== next else { return }
            scene?.closureConfirmation = previous
            previous = next?.closureConfirmation
            scene = next
            next?.closureConfirmation = confirmation
        }
    }

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        guard view.configuredTitle != title else { return }
        view.configuredTitle = title
        view.confirmation = UISceneClosureConfirmation(title: title, message: message, actions: [
            UIAlertAction(title: discard, style: .destructive),
            UIAlertAction(title: cancel, style: .cancel)
        ])
        view.scene?.closureConfirmation = view.confirmation
    }

    static func dismantleUIView(_ view: Probe, coordinator: ()) {
        view.attach(to: nil)
    }
}
#endif

#if targetEnvironment(macCatalyst)
/// Older Catalyst has no scene closure confirmation. Keep the window open
/// until Save or the editor's Cancel / Discard flow resolves the draft.
struct LegacyEditorCloseGuard: UIViewRepresentable {
    final class Probe: UIView {
        weak var behaviors: UISceneWindowingBehaviors?
        private var wasClosable = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attach(to: window?.windowScene?.windowingBehaviors)
        }

        func attach(to next: UISceneWindowingBehaviors?) {
            guard behaviors !== next else { return }
            behaviors?.isClosable = wasClosable
            behaviors = next
            guard let next else { return }
            wasClosable = next.isClosable
            next.isClosable = false
        }
    }

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}
    static func dismantleUIView(_ view: Probe, coordinator: ()) { view.attach(to: nil) }
}
#endif
