import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// The route on screen: the saved route and its repair, the planner's
/// sections and candidates, an applied timetable's stations, closed-line
/// notices, and the direction of travel.
struct EditorRouteSection: View, JourneyEditorLabelling {
    typealias PlannedSection = JourneyEditorView.PlannedSection

    @Environment(AppLocalization.self) var localization
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(DisplaySettings.self) private var displaySettings: DisplaySettings?
    @Bindable var model: TripDraftModel
    /// The record as the editor opened it.
    let original: Train
    /// Gaps the route status reported for the saved journey; nil when
    /// nothing needs review.
    let reviewGaps: [SectionGap]?
    let compareRoutes: ((EditorRouteComparison?) -> Void)?

    @State private var includeChanges = false
    @State private var showsDirectionChoices = false
    @State private var savedLines: RiddenLineSequence?
    @State private var trackPairSections: [Int: String] = [:]

    /// Nil when nothing needs repair.
    private var repairGaps: [RouteRepair.Gap]? {
        reviewGaps?.map(RouteRepair.Gap.init)
    }

    var body: some View {
        Section {
            Group {
            if let timetableTrain = model.timetableTrain {
                timetablePassStations(timetableTrain)
            } else if model.showsRecordRoute {
                recordRouteRows
            } else if model.searching || (model.isNewTrip && model.plannedIdentity != model.routeIdentity &&
                                            model.routeProofFailure == nil) {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(text("searching", fallback: "Searching routes"))
            } else {
                sectionRows
                if let outcome = model.outcome {
                    routeOutcome(outcome)
                }
                historicalNotices
            }
            }
            // Anchor on the rows, not the Section, so scrollTo finds it.
            .id(EditorAnchor.route.rawValue)
            if let routeProofFailure = model.routeProofFailure {
                Text(routeProofFailure)
                    .railText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            directionRows
        } header: {
            EditorSectionHeading(text("route", fallback: "Route"), "point.topleft.down.to.point.bottomright.curvepath")
        }
        .task(id: trackPairKey) {
            let key = trackPairKey
            guard let package = model.package else { trackPairSections = [:]; return }
            let sections = model.draft.routeSections ?? []
            let offered = await Task.detached(priority: .utility) {
                Self.pairSections(sections, package: package)
            }.value
            guard !Task.isCancelled, key == trackPairKey else { return }
            trackPairSections = offered
        }
    }

    @ViewBuilder private var recordRouteRows: some View {
        let sequence = savedLines ?? RiddenLineSequence(train: model.draft, continuations: nil)
        let lines = sequence.sections.contains { $0.source == .recorded || $0.source == .geometry || $0.source == .solved }
            ? JourneyLineText.summary(sequence) { JourneyBranding.lineLabel($0, region: model.region.code, badges: nil) }
            : ""
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            Text(lines.isEmpty ? text("savedRoute", fallback: "Saved route") : lines)
                .font(.body.weight(.semibold))
            Text(text("stationCount", fallback: "{count} stations",
                      ["count": .string(String(model.draft.stops.count))]))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if model.draft.routeConfirmation == .pending {
                Text(localization.text("ios.route.pendingConfirmation", fallback: "Route pending confirmation"))
                    .railText(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("newTripSavedRoute")
        .task(id: model.directionKey) {
            let train = model.draft
            let lines = await Task.detached(priority: .userInitiated) {
                RailPackStore.shared.riddenLines(for: train)
            }.value
            if !Task.isCancelled { savedLines = lines }
        }
        trackPreferenceRows
        // ADR 0007 amendment 1: a section drawn from guard-rejected track, in
        // the same per-section notice row as the closed-line notices. The
        // Repair route button below covers it.
        ForEach((reviewGaps ?? []).filter(\.isUnproven), id: \.segmentIndex) { gap in
            sectionNotice(
                title: nil, warning: true,
                message: localization.text("ios.route.unprovenSection", params: [
                    "from": .string(gap.from ?? "?"), "to": .string(gap.to ?? "?"),
                ]))
                .accessibilityIdentifier("newTripUnprovenNotice-\(gap.segmentIndex)")
        }
        // region-connectivity.json: a section between regions whose rail
        // networks do not connect is never planned or saved.
        ForEach(model.regionConflicts, id: \.index) { conflict in
            sectionNotice(
                title: nil, warning: true,
                message: localization.text("ios.editor.regionsNotConnected", params: [
                    "from": .string(regionName(conflict.from)), "to": .string(regionName(conflict.to)),
                ]))
                .accessibilityIdentifier("newTripRegionNotice-\(conflict.index)")
        }
        if model.repair.pause != nil {
            // The paused span is a section like any other: same rows, same map.
            sectionRows
            Button(text("repairSkip", fallback: "Leave this part as it is")) {
                RailTrace.mark("Button")
                model.skipRepair(text: repairText)
            }
            .accessibilityIdentifier("newTripRepairSkip")
        } else if model.repair.isRunning {
            ProgressView()
                .frame(maxWidth: .infinity)
                .accessibilityLabel(text("repairing", fallback: "Repairing route"))
        } else if repairGaps != nil {
            Button {
                RailTrace.mark("Button")
                model.startRepair(gaps: repairGaps, text: repairText)
            } label: {
                Label(localization.text("ios.route.repairRoute", fallback: "Repair route"),
                      systemImage: "wrench.and.screwdriver")
                    .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
            }
            .disabled(model.package == nil)
            .accessibilityIdentifier("newTripRepairRoute")
        }
        if let summary = model.repair.summary {
            Text(summary)
                .railText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("newTripRepairSummary")
        }
    }

    /// What decides whether a saved section offers the track override.
    private struct TrackPairKey: Equatable {
        var sections: [[String?]]
        var loaded: Bool
    }

    private var trackPairKey: TrackPairKey {
        TrackPairKey(
            sections: (model.draft.routeSections ?? []).map {
                [$0.fromN02StationCode, $0.toN02StationCode, $0.lineIDs?.joined(separator: ","),
                 $0.sectionCodes?.joined(separator: ",")]
            },
            loaded: model.package != nil)
    }

    /// Per saved section that accepts the override (`overridablePairs`), the
    /// stretch it covers, so each picker is told apart.
    nonisolated private static func pairSections(_ sections: [RouteSection], package: CompactPackage) -> [Int: String] {
        let catalog = PairedTracks.Catalog.bundled.validated(against: package)
        var result: [Int: String] = [:]
        for (index, section) in sections.enumerated() {
            let pairs = catalog.overridablePairs(for: section, rows: package.lines)
            guard let first = pairs.first else { continue }
            result[index] = "\(first.from.name)–\(first.to.name)"
        }
        return result
    }

    /// One picker per section over a confirmed track pair. Automatic writes nil.
    @ViewBuilder private var trackPreferenceRows: some View {
        let sections = model.draft.routeSections ?? []
        ForEach(trackPairSections.keys.sorted().filter(sections.indices.contains), id: \.self) { index in
            let label = "\(localization.text("ios.editor.track")) (\(trackPairSections[index] ?? ""))"
            Picker(label, selection: (trackPreference(at: index)).railTraced("Picker")) {
                Text(localization.text("ios.editor.track.automatic")).tag(TrackPreference?.none)
                Text(localization.text("ios.editor.track.up")).tag(TrackPreference?.some(.up))
                Text(localization.text("ios.editor.track.down")).tag(TrackPreference?.some(.down))
            }
            .pickerStyle(.inline)
            .accessibilityLabel(label)
            .accessibilityIdentifier("rideEditorTrackPreference-\(index)")
        }
    }

    private func trackPreference(at index: Int) -> Binding<TrackPreference?> {
        Binding(
            get: { model.draft.routeSections?.indices.contains(index) == true
                ? model.draft.routeSections?[index].trackPreference : nil },
            set: { value in
                guard model.draft.routeSections?.indices.contains(index) == true else { return }
                model.draft.routeSections?[index].trackPreference = value
            })
    }

    private func previewInsertion(after index: Int, count: Int) -> some View {
        Button {
            RailTrace.mark("Button")
            guard let snapshot = model.editableRide(original: original), snapshot.stops.count == count,
                  model.selectedCorridor.map({ model.corridorConflicts($0).isEmpty }) ?? true else {
                model.stationFillMessage = "fillConflict"
                return
            }
            model.insertion = .init(after: index, recorded: true, preview: snapshot)
        } label: {
            Label(localization.text("ios.newTrip.insertStation"), systemImage: "plus.circle")
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
        }
        .jtmBorderlessAction()
        .accessibilityIdentifier("newTripInsertPreview-\(index)")
    }

    private func timetablePassStations(_ timetable: Train) -> some View {
        DisclosureGroup {
            ForEach(Array(timetable.stops.enumerated()), id: \.offset) { index, stop in
                let qualifier = recordedQualifier(code: stop.n02StationCode)
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
                        Text(BracketedStationText.title(
                            officialName: stop.name,
                            localizedTitle: localization.stationName(
                                stop.name, code: stop.n02StationCode, region: model.region),
                            regionCode: model.region.code, localization: localization))
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                        StationQualifierCaption(text: BracketedStationText.secondary(
                            officialName: stop.name, regionCode: model.region.code,
                            qualifier: qualifier, localization: localization,
                            includeCountryCode: displaySettings?.showStationCountryCode ?? false))
                    }
                    Spacer(minLength: 8)
                    Text([stop.arrival, stop.departure].compactMap { $0 }.map(JourneyTimeText.compact).joined(separator: " / "))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    StationQualifierCopy.spoken(
                        name: stop.name, countryCode: model.region.code.uppercased(),
                        qualifier: qualifier, localization: localization))
                .contextMenu {
                    let full = copyText(code: stop.n02StationCode, fallbackName: stop.name)
                    StationCopyShareMenuItems(full)
                }
                if model.isNewTrip, index + 1 < timetable.stops.count {
                    previewInsertion(after: index, count: timetable.stops.count)
                }
            }
        } label: {
            Text(text("passStations", fallback: "Stations on this route ({count})",
                      ["count": .string(String(timetable.stops.count))]))
                .accessibilityIdentifier("newTripPassStations")
        }
    }

    /// Suggestions only. Nothing is written until the reader picks one.
    private var boundForSuggestions: [String] {
        var names = model.directionLegs.reversed().compactMap(\.terminalName)
        if let last = (model.directionSource(original: original) ?? model.draft).stops.last?.name { names.insert(last, at: 0) }
        var seen: Set<String> = []
        return names.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    @ViewBuilder private var directionRows: some View {
        ForEach(Array(model.directionLegs.enumerated()), id: \.offset) { index, leg in
            HStack(spacing: RailSpacing.s8) {
                Image(systemName: leg.direction == .up ? "arrow.up.circle.fill"
                      : leg.direction == .down ? "arrow.down.circle.fill" : "questionmark.circle")
                    .foregroundStyle(leg.direction == nil ? Color.secondary : RailPalette.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
                    Text(directionWord(leg.direction))
                        .font(.subheadline.weight(.semibold))
                    if let id = leg.lineID, let line = model.lineName(for: id) {
                        let english = model.region == .jp && localization.language == .en
                            ? JapaneseRailNames.shared?.line(id: id, name: line) : nil
                        Text(english ?? line).railText(.tertiary)
                    }
                }
                Spacer(minLength: 8)
                if index == model.directionLegs.count - 1, let boundFor = model.boundFor {
                    Text(boundForText(boundFor)).railText(.tertiary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("newTripDirection-\(index)")
        }
        if !model.directionLegs.isEmpty || model.boundFor != nil {
            DisclosureGroup(isExpanded: ($showsDirectionChoices).railTraced("DisclosureGroup")) {
                ForEach(boundForSuggestions, id: \.self) { name in
                    Button(boundForText(name)) { RailTrace.mark("Button"); applyDirection(name) }
                }
                if model.showsBoundForEntry {
                    TextField(text("boundForTitle", fallback: "Direction"), text: ($model.boundForDraft).railTraced("TextField"))
                        .onSubmit({ [perform = commitDirection] in RailTrace.mark("onSubmit"); perform() })
                    HStack {
                        Button(localization.text("ios.cancel")) { RailTrace.mark("Button"); model.showsBoundForEntry = false }
                        Spacer()
                        Button(localization.text("ios.done"), action: { [perform = commitDirection] in RailTrace.mark("Button"); perform() })
                    }
                    .jtmBorderlessAction()
                } else {
                    Button(text("boundForOther", fallback: "Other…")) {
                        RailTrace.mark("Button")
                        model.boundForDraft = model.boundFor ?? ""
                        model.showsBoundForEntry = true
                    }
                }
                if model.boundFor != nil {
                    Button(text("boundForClear", fallback: "Clear"), role: .destructive) { RailTrace.mark("Button"); applyDirection(nil) }
                }
            } label: {
                LabeledContent(text("boundForTitle", fallback: "Direction")) {
                    Text(model.boundFor.map(boundForText) ?? text("boundForChoose", fallback: "Choose"))
                        .foregroundStyle(model.boundFor == nil ? .secondary : .primary)
                }
                .frame(minHeight: RailSize.touch)
            }
            .accessibilityIdentifier("newTripBoundFor")
        }
    }

    private func commitDirection() {
        let value = model.boundForDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        applyDirection(value.isEmpty ? nil : value)
    }

    private func applyDirection(_ value: String?) {
        model.draft.direction = value
        showsDirectionChoices = false
        model.showsBoundForEntry = false
    }

    @ViewBuilder private func routeOutcome(_ outcome: TripRoutePlanner.Outcome) -> some View {
        switch outcome {
        case .corridors(let corridors):
            // Every section is chosen: the passing stations are filled in.
            if let joined = corridors.first, joined.id == model.selectedCorridorID {
                passStations(joined)
            }
            if model.corridorsRemovedByDate {
                Text(text(
                    corridors.isEmpty ? "noCorridorOnDate" : "corridorsHiddenByDate",
                    fallback: corridors.isEmpty
                        ? "No route was open on this date."
                        : "Some routes are hidden because they were not open on this date."))
                    .railText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .disconnected(let junctions):
            VStack(alignment: .leading, spacing: RailSpacing.s8) {
                if !model.routeErrorCoveredByNotice {
                    routeError(disconnectedMessage(junctions))
                }
                if model.region != .jp {
                    Text(text("continueAnywayExplanation",
                              fallback: "Treat the listed stations as through-running connections."))
                        .railText(.tertiary)
                    Button(text("continueAnyway", fallback: "Continue anyway")) {
                        RailTrace.mark("Button")
                        model.allowUnverifiedConnections = true
                    }
                    .accessibilityIdentifier("newTripContinueAnyway")
                }
            }
        case .noRoute:
            if !model.routeErrorCoveredByNotice {
                routeError(text(
                    "noRoute",
                    fallback: "No rail connection between these stations."))
            }
        case .noCompanyRoute(let name):
            routeError(text(
                "noCompanyRoute",
                fallback: "No route between these stations is operated by {company}.",
                ["company": .string(name)]))
        case .sameStation:
            routeError(text("sameStation", fallback: "Choose two different stations."))
        case .connectedUnresolved(let limited):
            routeError(localization.text(limited ? "ios.newTrip.connectedLimit" : "ios.newTrip.connectedUnresolved"))
        case .truncated:
            routeError(text(
                "truncated",
                fallback: "Search limit reached. Add a via or transfer station, or split this trip."))
        }
    }

    /// One per-section notice row: closed-line notices while planning, and
    /// unproven sections of a saved route. A warning is orange with a
    /// triangle; information is secondary with the history clock.
    private func sectionNotice(
        title: String?, warning: Bool, message: String, detail: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            if let title {
                Text(title)
                    .font(.footnote.weight(.semibold)) // ui-token-ok: notice title
            }
            if warning {
                RailStatusLabel(kind: .warning, text: message)
            } else {
                Label {
                    Text(message)
                        .font(.footnote) // ui-token-ok: notice text, colour set by label
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .foregroundStyle(.secondary)
            }
            if let detail {
                Text(detail)
                    .font(.footnote) // ui-token-ok: notice detail stays at the notice's own text size
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Closed-line notices, one row per affected section, from the cached
    /// section state. No work happens here.
    @ViewBuilder private var historicalNotices: some View {
        let notices = model.plannedIdentity != model.routeIdentity ? [] : model.sections.enumerated().compactMap { index, section in
            model.historicalNotice(for: section).map { (index, section, $0) }
        }
        if !notices.isEmpty {
            let date = model.dayString(model.departure)
            ForEach(notices, id: \.0) { index, section, kind in
                sectionNotice(
                    title: model.sections.count > 1 ? "\(section.fromName) → \(section.toName)" : nil,
                    warning: kind == .warning,
                    message: kind == .info
                        ? text("historicalNotice",
                               fallback: "This trip uses a line that has since closed. It is checked against the network as it was on {date}.",
                               ["date": .string(date)])
                        : text("historicalNoRoute",
                               fallback: "No line connected these stations on {date}. If the line has closed, check the date you rode it, or add a stop along the way.",
                               ["date": .string(date)]),
                    detail: kind == .info && !model.vias.isEmpty && section.historicalProbe == .historicalOnly
                        ? text("historicalOwnTrip",
                               fallback: "Save the closed part as its own trip, without stops along the way.")
                        : nil)
                    .accessibilityIdentifier("newTripHistoricalNotice-\(index)")
            }
            if displaySettings?.networkEra == .current {
                Button(text("showHistoricalLines", fallback: "Show historical lines on the map")) {
                    RailTrace.mark("Button")
                    displaySettings?.networkEra = .historicalOverlay
                    displaySettings?.persist()
                }
                .accessibilityIdentifier("newTripShowHistoricalLines")
            }
        }
    }

    /// Sections in order, then the active one's candidates. A section with one
    /// plausible path settles alone; only the others ask.
    @ViewBuilder private var sectionRows: some View {
        if shownSections.count > 1 {
            ForEach(Array(shownSections.enumerated()), id: \.offset) { index, section in
                Button {
                    RailTrace.mark("Button")
                    model.activeSection = index
                    model.activeSectionKey = model.choiceKey(section)
                    includeChanges = false
                } label: {
                    HStack(spacing: RailSpacing.s8) {
                        Image(systemName: model.choice(for: section) != nil ? "checkmark.circle.fill"
                              : section.candidates.count > 1 ? "questionmark.circle.fill" : "exclamationmark.circle")
                            .foregroundStyle(model.choice(for: section) != nil ? RailPalette.accent : Color.orange) // status-color-ok: row icon; the state is also written in the row text
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
                            Text(text("sectionTitle", fallback: "Section {n} of {count}: {from} → {to}", [
                                "n": .string(String(index + 1)), "count": .string(String(shownSections.count)),
                                "from": .string(section.fromName), "to": .string(section.toName)]))
                                .font(.subheadline.weight(index == shownActiveSection ? .semibold : .regular))
                                .contentTransition(reduceMotion ? .opacity : .interpolate)
                                .railAnimation(RailMotion.selection, value: index == shownActiveSection, reduceMotion: reduceMotion)
                                .foregroundStyle(.primary)
                            Text(sectionStatus(section))
                                .railText(.tertiary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: RailSize.touch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
                .accessibilityIdentifier("newTripSection-\(index)")
                .accessibilityAddTraits(index == shownActiveSection ? .isSelected : [])
            }
        }
        if let active = shownSections.dropFirst(shownActiveSection).first {
            let direct = active.candidates.filter { Set($0.choice.lineIDs).count == 1 }
            let canNarrow = !model.showsRecordRoute && !direct.isEmpty && direct.count < active.candidates.count
            let chosen = model.choice(for: active)
            let keepSelected = chosen.map { id in !direct.contains { $0.id == id } } ?? false
            let candidates = canNarrow && !includeChanges && !keepSelected ? direct : active.candidates
            let ordered = model.showsRecordRoute ? candidates :
                candidates.filter { $0.id == chosen } + candidates.filter { $0.id != chosen }
            if canNarrow && !keepSelected {
                Toggle(localization.text("ios.newTrip.otherPaths"), isOn: ($includeChanges).railTraced("Toggle"))
                    .accessibilityIdentifier("newTripOtherPaths")
            }
            if model.showsRecordRoute, let section = shownSections.first {
                Text(text("repairChoose", fallback: "Choose the route between {from} and {to}",
                          ["from": .string(section.fromName), "to": .string(section.toName)]))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if candidates.count > 1, model.choice(for: active) == nil {
                Text(text(
                    "multipleRoutes",
                    fallback: "Multiple routes connect these stations — choose one"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.isNewTrip && !model.showsRecordRoute &&
                (candidates.count > 1 || candidates.isEmpty || candidates.contains(where: \.searchLimited)) {
                branchControls(active, options: candidates, index: shownActiveSection)
            }
            if candidates.contains(where: \.searchLimited) {
                Text(localization.text("ios.newTrip.limitedRoutes"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("newTripLimitedRoutes")
            }
            if !model.showsRecordRoute, model.sectionChoices[model.choiceKey(active)] != nil {
                Button(localization.text("ios.editor.automaticRoute")) {
                    RailTrace.mark("Button")
                    model.resetChoice(inSection: shownActiveSection)
                }
                .accessibilityIdentifier("newTripAutomaticRoute")
            }
            if !candidates.isEmpty, (model.isNewTrip || candidates.count > 1), let compareRoutes {
                ForEach(Array(stride(from: 0, to: candidates.count, by: JourneyEditorView.maximumDrawnRoutes)), id: \.self) { offset in
                    Button {
                        RailTrace.mark("Button")
                        let section = shownActiveSection
                        let signature = model.routeIdentity
                        let ids = ordered.map(\.id)
                        compareRoutes(EditorRouteComparison(model: model, candidates: ordered,
                            labels: ordered.map(corridorLabel), offset: offset) { index in
                            guard signature == model.routeIdentity, shownSections.indices.contains(section),
                                  ids.indices.contains(index),
                                  shownSections[section].candidates.contains(where: { $0.id == ids[index] }) else { return }
                            if model.showsRecordRoute { model.chooseRepair(index, text: repairText) }
                            else { model.choose(ids[index], inSection: section) }
                        })
                    } label: {
                        Label(localization.text("ios.newTrip.chooseOnMap") + (candidates.count <= JourneyEditorView.maximumDrawnRoutes ? "" : "  \(offset + 1)–\(min(candidates.count, offset + JourneyEditorView.maximumDrawnRoutes))"),
                              systemImage: "map")
                    }
                    .accessibilityIdentifier("newTripCompare-\(offset)")
                }
            }
            ForEach(Array(ordered.enumerated()), id: \.element.id) { index, corridor in
                corridorRow(corridor, index: index)
            }
        }
        if !model.pendingSections.isEmpty, shownSections.count > 1 {
            RailStatusLabel(kind: .warning, text: text("sectionsToChoose", fallback: "{count} sections still to choose before the stations are filled in",
                      ["count": .string(String(model.pendingSections.count))]))
                .accessibilityIdentifier("newTripSectionsPending")
        }
    }

    @ViewBuilder private func branchControls(
        _ section: PlannedSection, options: [TripRoutePlanner.Corridor], index: Int
    ) -> some View {
        let paths = options.map { $0.choice.stations.map(\.code) }
        if model.choice(for: section) == nil,
           let fork = TripRoutePlanner.firstFork(paths),
           let catalog = model.catalog,
           let junction = catalog.station(StationKey(regionCode: model.region.code, sourceCode: fork.junction)) {
            VStack(alignment: .leading, spacing: RailSpacing.s4) {
                Text(text("fork", fallback: "Which way from {station}?", ["station": .string(stationTitle(junction))]))
                    .font(.subheadline.weight(.semibold))
                Text(localization.text("ios.newTrip.forkHelp")).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(fork.branches, id: \.self) { code in
                if let station = catalog.station(StationKey(regionCode: model.region.code, sourceCode: code)),
                   !model.orderedWaypoints.contains(code) {
                    Button {
                        RailTrace.mark("Button")
                        guard model.plannedIdentity == model.routeIdentity,
                              model.sections.indices.contains(index), model.sections[index].key == section.key,
                              canInsertBranch(code, at: index, paths: paths) else { return }
                        compareRoutes?(nil)
                        let via = model.routeVia(station, stationID: nil, passengerCall: false,
                                                 candidates: options, at: index)
                        model.vias.insert(via, at: index)
                        model.activeSectionKey = nil
                        model.requestRoutes()
                    } label: {
                        Label(text("branchVia", fallback: "Via {station}",
                                   ["station": .string(stationTitle(station))]), systemImage: "arrow.triangle.branch")
                            .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                    }
                    .disabled(!canInsertBranch(code, at: index, paths: paths))
                    .accessibilityIdentifier("newTripBranch-\(code)")
                }
            }
        }
        Button {
            RailTrace.mark("Button")
            guard model.sections.indices.contains(index), model.sections[index].key == section.key else { return }
            model.insertion = .init(after: index, recorded: false)
        } label: {
            Label(localization.text("ios.newTrip.addSectionStop"), systemImage: "plus.circle")
        }
        .accessibilityIdentifier("newTripNarrowSection-\(index)")
    }

    private func canInsertBranch(_ code: String, at index: Int, paths: [[String]]) -> Bool {
        var proposed = model.orderedWaypoints
        guard proposed.indices.contains(index + 1), index <= model.vias.count else { return false }
        proposed.insert(code, at: index + 1)
        return model.orderAllowed(proposed, paths: paths)
    }

    private func corridorLabel(_ corridor: TripRoutePlanner.Corridor) -> String {
        let ids = corridor.choice.lineIDs
        return corridor.lineNames.enumerated().map { index, name in
            guard model.region == .jp, localization.language == .en else { return name }
            let id = ids.count == corridor.lineNames.count ? ids[index] : nil
            return JapaneseRailNames.shared?.line(id: id, name: name) ?? name
        }.joined(separator: JourneyLineText.separator)
    }

    private func sectionStatus(_ section: PlannedSection) -> String {
        if let id = model.choice(for: section), let corridor = section.candidates.first(where: { $0.id == id }) {
            return corridorLabel(corridor)
        }
        if section.outcome.needsMoreStops { return localization.text("ios.newTrip.refineRoute") }
        switch section.candidates.count {
        case 0: return text("sectionNoRoute", fallback: "No route")
        default:
            return text("sectionOptions", fallback: "{count} options", ["count": .string(String(section.candidates.count))])
        }
    }

    private func corridorRow(_ corridor: TripRoutePlanner.Corridor, index: Int) -> some View {
        let shown = shownSections
        let selected = !model.showsRecordRoute && shown.indices.contains(shownActiveSection)
            && model.choice(for: shown[shownActiveSection]) == corridor.id
        return Button {
            RailTrace.mark("Button")
            compareRoutes?(nil)
            if model.showsRecordRoute { model.chooseRepair(index, text: repairText) } else { model.choose(corridor.id, inSection: model.activeSection) }
        } label: {
            HStack(alignment: .top, spacing: RailSpacing.s12) {
                VStack(alignment: .leading, spacing: RailSpacing.s4) {
                    Text(corridorLabel(corridor))
                        .font(.body.weight(selected ? .semibold : .regular))
                        .contentTransition(reduceMotion ? .opacity : .interpolate)
                        .railAnimation(RailMotion.selection, value: selected, reduceMotion: reduceMotion)
                        .multilineTextAlignment(.leading)
                    if !corridor.operatorNames.isEmpty {
                        Text(corridor.operatorNames.map { JourneyBranding.companyText($0) }.joined(separator: " · "))
                            .railText(.tertiary)
                    }
                    if shown.indices.contains(shownActiveSection), shown[shownActiveSection].candidates.count > 1 {
                        Text(corridor.choice.stations.map {
                            localization.stationName($0.name, code: $0.code, region: model.region)
                        }.joined(separator: " → "))
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(stationCountText(corridor))
                        .railText(.tertiary)
                    ForEach(Array(corridor.junctions.enumerated()), id: \.offset) { _, junction in
                        if let badge = junctionBadge(junction) {
                            Text(badge)
                                .font(.caption2)
                                .foregroundStyle(junction.link == .none ? Color.primary : Color.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.headline)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 6)
            .frame(minHeight: RailSize.touch)
            .contentShape(Rectangle())
        }
        .buttonStyle(RailRowPressStyle(cornerRadius: RailRadius.control))
        .accessibilityIdentifier("newTripCorridor-\(index)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func passStations(_ corridor: TripRoutePlanner.Corridor) -> some View {
        let stations = corridor.choice.stations
        return DisclosureGroup {
            ForEach(Array(stations.enumerated()), id: \.offset) { index, visit in
                let qualifier = visitQualifier(visit, corridor: corridor)
                VStack(alignment: .leading, spacing: RailSpacing.labelValueGap) {
                    Text(BracketedStationText.title(
                        officialName: visit.name,
                        localizedTitle: localization.stationName(
                            visit.name, code: visit.code, region: model.region),
                        regionCode: model.region.code, localization: localization))
                        .fontWeight(index == 0 || index == stations.count - 1 ? .bold : .regular)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                    StationQualifierCaption(text: BracketedStationText.secondary(
                        officialName: visit.name, regionCode: model.region.code,
                        qualifier: qualifier, localization: localization,
                        includeCountryCode: displaySettings?.showStationCountryCode ?? false))
                }
                .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(StationQualifierCopy.spoken(
                    name: visit.name, countryCode: model.region.code.uppercased(),
                    qualifier: qualifier, localization: localization))
                .contextMenu {
                    let full = copyText(
                        code: visit.code, fallbackName: visit.name,
                        contextLineIDs: Set(corridor.choice.lineIDs))
                    StationCopyShareMenuItems(full)
                }
                if model.isNewTrip, index + 1 < stations.count {
                    previewInsertion(after: index, count: stations.count)
                }
            }
        } label: {
            Text(text(
                "passStations",
                fallback: "Stations on this route ({count})",
                ["count": .string(String(stations.count))]))
                .accessibilityIdentifier("newTripPassStations")
        }
    }

    private func routeError(_ message: String) -> some View {
        RailStatusLabel(kind: .error, text: message)
            .accessibilityIdentifier("newTripRouteError")
    }

    /// The sections on screen: the planner's, or the one span a paused route
    /// repair asks about. One list, one candidate row, one map treatment.
    private var shownSections: [PlannedSection] {
        guard model.showsRecordRoute else { return model.sections }
        guard let pause = model.repair.pause else { return [] }
        let candidates = pause.choices.map { TripRoutePlanner.Corridor(choice: $0) }
        return [PlannedSection(
            key: "repair", fromName: visitName(pause.fromVisitID), toName: visitName(pause.toVisitID),
            outcome: .corridors(candidates),
            proven: [], proofFailure: nil, removedByDate: false)]
    }

    private var shownActiveSection: Int { model.showsRecordRoute ? 0 : model.activeSection }
}
