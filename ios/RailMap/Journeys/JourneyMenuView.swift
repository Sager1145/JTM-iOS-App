import RailCore
import RailPresentation
import SwiftUI

/// The original journey card in a resizable presentation with a live map behind it.
struct WorkspaceJourneyMenu: View {
    @Bindable var itineraries: ItineraryStore
    let library: RideLibrary
    let controller: RailMapController
    /// Where the card is presented (`WorkspaceSurfacePolicy`). The panel fills
    /// the docked card and owns its own height; a system sheet resizes with
    /// detents and tells the map how much of it the sheet covers.
    let host: WorkspaceSurfaceHost
    let panelAtMinimum: Bool
    /// Closes the card by clearing the workspace's sheet, in either host.
    let onClose: () -> Void
    let previewGroup: JourneyGroup?
    @State private var recordID: String
    @State private var isSaving = false
    @State private var saveFailureDetail: String?
    #if os(iOS) && !targetEnvironment(macCatalyst)
    @Namespace private var groupOrigin
    #endif
    @State private var showsGroups = false
    private var groupAction: (() -> Void)? { { showsGroups = true } }
    @State private var showsDetails = false
    @State private var cardMorph = PanelMorph()
    @State private var menuMeasurements = MenuMeasurements()
    @State private var focusRequested = false
    @State private var actionHeight = WorkspaceMenuMetrics.journeyCompactHeight
    @State private var fullHeight = false
    @State private var tripNoteFlow = TripNoteFlow()
    /// The notes presenter of the details sheet. Held here, not by the sheet,
    /// so its draft survives the sheet stepping aside for a map pick.
    @State private var detailsNoteFlow = TripNoteFlow()
    @State private var detailsStepAside: TripNoteDetailsStepAside?
    /// The step-aside's own wait for a sheet to settle. Not the host's
    /// single slot: a later request there would cancel it mid-chain.
    @State private var stepAsideWait: Task<Void, Never>?
    @State private var hookToken = UUID()
    /// Which menu installed `controller.onTripNote` last, so a menu that is
    /// leaving never clears the hook of the one replacing it.
    @MainActor private static var hookOwner: UUID?
    @Environment(AppLocalization.self) private var localization
    @Environment(PresentationHost.self) private var presentationHost
    @Environment(RailNetworkStore.self) private var network
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railSheetStageAction) private var movePanel
    let presentation: (Train) -> JourneyPresentation
    let onSave: (Train, String) -> JourneyEditing.Replaced
    let onRebuild: (Train) -> Int?
    let lowerPanelForFocus: (() -> Void)?
    let onPrimary: (JourneyPresentation.PrimaryAction, Train) -> Void
    let onSecondary: (SecondaryAction, Train) -> Void
    let onEditJourney: (Train) -> Void

    init(trainID: String, itineraries: ItineraryStore, library: RideLibrary, controller: RailMapController,
         host: WorkspaceSurfaceHost, panelAtMinimum: Bool, onClose: @escaping () -> Void,
         previewGroup: JourneyGroup?, presentation: @escaping (Train) -> JourneyPresentation,
         onSave: @escaping (Train, String) -> JourneyEditing.Replaced,
         onRebuild: @escaping (Train) -> Int?,
         lowerPanelForFocus: (() -> Void)? = nil,
         onPrimary: @escaping (JourneyPresentation.PrimaryAction, Train) -> Void,
         onSecondary: @escaping (SecondaryAction, Train) -> Void,
         onEditJourney: @escaping (Train) -> Void) {
        self.itineraries = itineraries
        self.library = library
        self.controller = controller
        self.host = host
        self.panelAtMinimum = panelAtMinimum
        self.onClose = onClose
        self.previewGroup = previewGroup
        _recordID = State(initialValue: trainID)
        self.presentation = presentation
        self.onSave = onSave
        self.onRebuild = onRebuild
        self.lowerPanelForFocus = lowerPanelForFocus
        self.onPrimary = onPrimary
        self.onSecondary = onSecondary
        self.onEditJourney = onEditJourney
    }

    // Panel-hosted cards inherit the Main Menu sheet. Only standalone
    // cards install their own presentation preferences.
    private struct TripPresentation: ViewModifier {
        let host: WorkspaceSurfaceHost
        let minimum: PresentationDetent
        @Binding var fullHeight: Bool

        func body(content: Content) -> some View {
            if host == .systemSheet {
                content
                    .presentationDetents([minimum, .large], selection: Binding(
                        get: { fullHeight ? .large : minimum },
                        set: { fullHeight = $0 == .large }))
                    .presentationDragIndicator(.hidden)
                    .railMenuPresentationBackground()
                    .railMenuPresentationCornerRadius()
                    .presentationContentInteraction(.resizes)
                    .presentationBackgroundInteraction(.enabled)
                    .interactiveDismissDisabled()
            } else {
                content
            }
        }
    }

    /// The system sheet's details; the panel shows them in the card instead.
    private var systemDetailsPresented: Binding<Bool> {
        Binding(
            get: { showsDetails && host != .panel },
            set: { showsDetails = $0 })
    }

    /// The full ride detail. In the panel it replaces the card until closed
    /// (the close button steps back to the card); in a system sheet it opens
    /// full height.
    @ViewBuilder
    private func detailsPage(_ train: Train) -> some View {
        NavigationStack {
            RideDetailView(
                train: train, host: host, onSave: { save($0) },
                onSaveAwaitingPersistence: { await saveAwaitingPersistence($0) },
                onRebuild: { onRebuild(train) },
                suggestionTrains: itineraries.loaded?.trains ?? [],
                onEditJourney: { train in
                    showsDetails = false
                    presentationHost.afterTeardown { onEditJourney(train) }
                },
                tripNoteFlow: detailsNoteFlow)
                .disabled(isSaving)
                .alert(
                    localization.countryText("ios.journey.saveFailedTitle", fallback: "Could not save this journey"),
                    isPresented: Binding(get: { saveFailureDetail != nil },
                        set: { if !$0 { saveFailureDetail = nil } })
                ) {
                    Button(localization.text("ios.done", fallback: "Done"), role: .cancel) { RailTrace.mark("Button") }
                } message: {
                    Text(saveFailureDetail ?? "")
                }
                .railSheetClose(
                    Text(localization.text("ios.close", fallback: "Close")),
                    identifier: "rideDetailClose"
                ) { showsDetails = false }
        }
        .environment(localization)
        .environment(network)
        // The full ride detail, so it opens full height.
        .railSheet(.full)
    }

    private var train: Train? { itineraries.workingTrain(id: recordID) }

    // UIKit lays out the destination before it commits the detent binding.
    // Restore the action row during that spring, including a header pull
    // that started while the timeline was scrolled away from the top.
    private var atActionStop: Bool {
        let settled = host == .panel ? panelAtMinimum : !fullHeight
        return settled || (menuMeasurements.height > 0 && menuMeasurements.height <= actionHeight + 1)
    }

    var body: some View {
        Group {
            if let train {
                RideCard(
                    train: train, presentation: presentation(train),
                    dateChipTitle: TripCardDate.text(train.date, localization: localization),
                    onClose: onClose,
                    onPrimary: { action in
                        if action == .save { onEditJourney(train) }
                        else if action == .locate {
                            focusRequested = true
                            if host == .systemSheet {
                                withAnimation(RailMotion.animation(RailMotion.gesture, reduceMotion: reduceMotion)) {
                                    fullHeight = false
                                }
                            } else {
                                lowerPanelForFocus?()
                            }
                            focusIfReady()
                        } else { onPrimary(action, train) }
                    },
                    onSecondary: { action in
                        switch action {
                        case .edit: onEditJourney(train)
                        case .inspectDetails: showsDetails = true
                        default: onSecondary(action, train)
                        }
                    },
                    onSetRidden: { _ = save(RideLedger.setRidden(train, $0)) },
                    tripNoteFlow: tripNoteFlow,
                    previewGroup: previewGroup,
                    openGroups: groupAction,
                    changeMemberships: { groups in
                        var updated = train
                        updated.journeyGroups = groups
                        _ = save(updated)
                    }, atMinimum: atActionStop)
                    .accessibilityHidden(showsGroups)
                    #if os(iOS) && !targetEnvironment(macCatalyst)
                    .environment(\.groupOrigin, groupOrigin)
                    #endif
                    .sheet(isPresented: $showsGroups) {
                        JourneyGroupAssignmentView(
                            train: train, groups: itineraries.orderedJourneyGroups,
                            editing: JourneyEditing(itineraries: itineraries, library: library))
                            // Catalyst may host this sheet outside the trip's environment.
                            .environment(localization)
                            .environment(presentationHost)
                            .environment(itineraries)
                            #if os(iOS) && !targetEnvironment(macCatalyst)
                            .groupArrival(in: groupOrigin, reduced: reduceMotion)
                            #endif
                            .environment(\.closePanelSurface, PanelCloseAction(key: "groups-" + train.id) {
                                showsGroups = false
                            })
                    }
                    .tripNotesPresentation(
                        flow: tripNoteFlow, host: host, train: train,
                        trains: itineraries.loaded?.trains ?? [],
                        onSet: { notes in
                            var edited = train
                            edited.setTripNotes(notes)
                            // Answers only once persistence has: a failed write
                            // is rolled back by `startSave`, and the form, still
                            // holding its draft, offers another try.
                            return await saveAwaitingPersistence(edited)
                        })
                    .environment(cardMorph)
                    .padding(.top, RailSpacing.s16)
                    .sheet(isPresented: systemDetailsPresented) { detailsPage(train) }
                    .residentLayer(isTop: host != .panel || !showsDetails)
                    .overlay {
                        if host == .panel, showsDetails {
                            ArrivingJourneyCard(reduceMotion: reduceMotion) { detailsPage(train) }
                                .railLevel(.presentation)
                        }
                    }
            }
        }
        #if DEBUG && os(iOS) && !targetEnvironment(macCatalyst)
        .onChange(of: showsGroups) { _, active in
            RailEvents.record(.menu, active ? "assignment opened" : "assignment closed")
        }
        .onChange(of: showsDetails) { _, active in
            RailEvents.record(.menu, active ? "details opened" : "details closed")
        }
        #endif
        .coordinateSpace(name: "tripMenuTop")
        .onPreferenceChange(TripActionHeightKey.self) { height in
            if height > 0 {
                actionHeight = height
                focusIfReady()
            }
        }
        #if targetEnvironment(macCatalyst)
        // A compact Catalyst trip can also own Settings and Map Layers.
        .panelNestedSurface(showsGroups || showsDetails || tripNoteFlow.screen != nil || detailsNoteFlow.screen != nil)
        #else
        .panelNestedSurface(
            host == .panel
                && (showsGroups || showsDetails || tripNoteFlow.screen != nil || detailsNoteFlow.screen != nil))
        #endif
        .onGeometryChange(for: MenuMeasurements.self) { proxy in
            MenuMeasurements(height: proxy.size.height, bottomInset: proxy.safeAreaInsets.bottom)
        } action: { measurements in
            menuMeasurements = measurements
            // A phone panel covers the same map edge as a standalone sheet.
            // Its geometry can change before the resident detent settles.
            if host == .systemSheet || UIDevice.current.userInterfaceIdiom == .phone {
                controller.journeyMenuBottomObstruction = measurements.height + measurements.bottomInset
            }
            focusIfReady()
        }
        .onChange(of: tripNoteFlow.screen) { _, screen in
            // Tapping a marker after Locate opens over the four-action
            // stop. Give the reader and editor room for the whole form.
            // The workspace owns lowering and restoring during a map pick.
            if screen != nil, host == .panel, panelAtMinimum { movePanel?(.expanded) }
        }
        .onAppear {
            installTripNoteHooks()
            if host == .systemSheet || UIDevice.current.userInterfaceIdiom == .phone, menuMeasurements.height > 0 {
                controller.journeyMenuBottomObstruction =
                    menuMeasurements.height + menuMeasurements.bottomInset
            }
        }
        .onDisappear {
            controller.journeyMenuBottomObstruction = nil
            // A pick belongs to the menu that started it.
            tripNoteFlow.reset()
            detailsNoteFlow.reset()
            // Before the pick is cancelled: its nil answer must not reopen
            // details on a menu that is leaving.
            detailsStepAside?.abandon()
            stepAsideWait?.cancel()
            controller.cancelTripNotePickIfOwned(trainID: recordID)
            tripNoteFlow.pickPlace = nil
            detailsNoteFlow.pickPlace = nil
            detailsStepAside = nil
            if Self.hookOwner == hookToken {
                controller.onTripNote = nil
                Self.hookOwner = nil
            }
        }
        .modifier(TripPresentation(host: host, minimum: .height(actionHeight), fullHeight: $fullHeight))
        .onChange(of: train == nil, initial: true) { _, missing in
            if missing { onClose() }
        }
    }

    /// The map's "!" opens the read card from here, the one presenter, and a
    /// place pick lowers this sheet to its compact height until it finishes.
    private func installTripNoteHooks() {
        Self.hookOwner = hookToken
        controller.onTripNote = { trainID, noteID in
            guard trainID == recordID else { return }
            tripNoteFlow.screen = .read(noteID: noteID)
        }
        tripNoteFlow.pickPlace = { initial, finish in beginMapPick(initial, finish) }
        // From the details sheet the sheet steps aside first, and is back
        // before the form (or nothing, on cancel) is shown.
        let stepAside = TripNoteDetailsStepAside(
            closeDetails: { done in
                showsDetails = false
                afterSheetSettles(done)
            },
            startPick: { initial, finish in beginMapPick(initial, finish) },
            reopenDetails: { done in
                showsDetails = true
                afterSheetSettles(done)
            })
        detailsStepAside = stepAside
        detailsNoteFlow.pickPlace = { initial, finish in stepAside.pick(initial: initial, finish: finish) }
    }

    /// Runs `done` once the host has had its teardown delay and nothing is
    /// presenting or dismissing.
    private func afterSheetSettles(_ done: @escaping @MainActor () -> Void) {
        stepAsideWait?.cancel()
        stepAsideWait = Task { @MainActor in
            do {
                try await Task.sleep(for: presentationHost.teardown)
                while !presentationHost.isIdle { try await Task.sleep(for: .milliseconds(16)) }
            } catch {
                return
            }
            done()
        }
    }

    private func beginMapPick(_ initial: TripNoteAnchor?, _ finish: @escaping (TripNoteAnchor?) -> Void) {
        // One pick at a time: a second tap must not capture the lowered
        // detent as the one to restore.
        guard controller.tripNotePickTrainID == nil else { finish(nil); return }
        let restored = fullHeight
        if host == .systemSheet {
            withAnimation(RailMotion.animation(RailMotion.gesture, reduceMotion: reduceMotion)) {
                fullHeight = false
            }
        }
        controller.beginTripNotePick(trainID: recordID, initial: initial) { anchor in
            if host == .systemSheet {
                withAnimation(RailMotion.animation(RailMotion.gesture, reduceMotion: reduceMotion)) {
                    fullHeight = restored
                }
            }
            finish(anchor)
        }
    }

    /// Fit only after the sheet reports its lowest available visible edge.
    private func focusIfReady() {
        guard focusRequested, menuMeasurements.height > 0, let train else { return }
        // A phone panel also covers the map. Wait for the actual lower
        // geometry before consuming focus. Side-by-side docks fit immediately.
        if host == .systemSheet || lowerPanelForFocus != nil {
            guard menuMeasurements.height <= actionHeight + 1 else { return }
            controller.journeyMenuBottomObstruction =
                menuMeasurements.height + menuMeasurements.bottomInset
        }
        focusRequested = false
        onPrimary(.locate, train)
    }

    private struct MenuMeasurements: Equatable {
        var height: CGFloat = 0
        var bottomInset: CGFloat = 0
    }

    private func save(_ edited: Train) -> Bool { startSave(edited) != nil }

    /// A note save from a form that shows its own failure: waits for the write
    /// and clears the journey-level failure alert, so one failure raises one
    /// alert (the form's), not a second one behind the form's sheet.
    private func saveAwaitingPersistence(_ edited: Train) async -> Bool {
        guard let saving = startSave(edited) else { return false }
        let persisted = await saving.value
        saveFailureDetail = NoteSaveAlert.journeyFailureDetail(afterNoteSave: persisted, current: saveFailureDetail)
        return persisted
    }

    /// Starts a save; nil when it was refused. The task answers whether the
    /// write finally persisted.
    private func startSave(_ edited: Train) -> Task<Bool, Never>? {
        guard !isSaving else { return nil }
        let previousID = recordID
        let attempt = onSave(edited, previousID)
        guard let persistence = attempt.persistence else { return nil }
        switch attempt.outcome {
        case .saved: recordID = edited.id
        case let .savedKeepingID(keptID, _): recordID = keptID
        case .refusedImportRunning, .notFound: return nil
        }
        isSaving = true
        saveFailureDetail = nil
        return Task { @MainActor in
            let saved = await persistence.value
            isSaving = false
            guard saved.saved else {
                if attempt.rollback?() == true { recordID = previousID }
                saveFailureDetail = saved.error ?? ""
                return false
            }
            return true
        }
    }
}

/// Which failure alert a note save may leave up. The form shows its own
/// "refused" alert, so the journey-level one must stay down.
enum NoteSaveAlert {
    static func journeyFailureDetail(afterNoteSave persisted: Bool, current: String?) -> String? {
        persisted ? current : nil
    }
}
