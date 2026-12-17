import RailCore
import RailPresentation
import SwiftUI

private struct DetailActionSizing: ViewModifier {
    var prominent = false
    var visualHeight: CGFloat?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let visualHeight {
            if prominent {
                content.buttonStyle(.railPrimary(visualHeight: visualHeight))
            } else {
                content.buttonStyle(.railSecondary(visualHeight: visualHeight))
            }
        } else if prominent {
            content.buttonStyle(.railPrimary)
        } else {
            content.railMinimumTouchTarget()
        }
    }
}

/// A recorded journey expressed with Flighty's information hierarchy while
/// remaining a railway screen: service identity first, station pair second,
/// then the chronological stop timeline and lower-priority metadata.
struct RideDetailView: View {
    let train: Train
    /// Where the notes read card and form are presented; see `WorkspaceSurfacePolicy`.
    var host: WorkspaceSurfaceHost = .systemSheet
    var onSave: ((Train) -> Bool)?
    /// Answers only once the write has persisted (or failed), for the note
    /// form, which keeps its draft until then.
    var onSaveAwaitingPersistence: ((Train) async -> Bool)?
    var onRebuild: (() -> Int?)?
    var suggestionTrains: [Train] = []
    var onEditJourney: ((Train) -> Void)? = nil
    /// The presenter for this screen's notes, owned by whoever presents the
    /// screen so an unsaved draft survives the screen stepping aside for a
    /// map pick. Notes are offered only with it.
    var tripNoteFlow: TripNoteFlow?

    @Environment(AppLocalization.self) private var localization
    @State private var showsEditor = false
    /// Stands in for `tripNoteFlow` where notes are not offered, so the
    /// presentation modifier below always has a flow to watch.
    @State private var inertTripNoteFlow = TripNoteFlow()

    var body: some View {
        RideDetailContent(
            train: train,
            onRebuild: onRebuild,
            onEditStops: onSave == nil ? nil : { beginEdit() },
            // §8.5's "从地图隐藏" is an edit to one field of the record, so it
            // travels through the same atomic save every other edit does
            // rather than through a second write path of its own.
            onSetVisible: onSave.map { save in
                { visible in
                    var updated = train
                    updated.visible = visible
                    _ = save(updated)
                }
            },
            // The same shape, and for the same reason: confirming a ride is an
            // edit to the record's own `ride_segment` flags, so it travels
            // through the one atomic save rather than a second write path.
            onSetRidden: onSave.map { save in
                { ridden in _ = save(RideLedger.setRidden(train, ridden)) }
            },
            // Notes are offered only where their save can wait for the write.
            tripNoteFlow: offersNotes ? tripNoteFlow : nil)
            .navigationTitle(train.number)
            .railInlineNavigation()
            .tripNotesPresentation(
                flow: tripNoteFlow ?? inertTripNoteFlow, host: host, train: train, trains: suggestionTrains,
                onSet: onSaveAwaitingPersistence.map { save in
                    { (notes: [TripNote]) async -> Bool in
                        var updated = train
                        updated.setTripNotes(notes)
                        return await save(updated)
                    }
                })
            .toolbar {
                // Share is the journey card's header button — the one share
                // entry for a journey (pass 2). The details sheet opens from
                // that card, so a second share here was the same verb twice.
                if offersNotes, let tripNoteFlow {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(localization.text("ios.tripNotes.add"), systemImage: "exclamationmark.bubble") {
                            tripNoteFlow.beginAdd(train: train)
                        }
                        .accessibilityIdentifier("tripNotesAdd")
                    }
                }
                if onSave != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(localization.text("ios.edit", fallback: "Edit"), systemImage: "pencil") {
                            beginEdit()
                        }
                        .accessibilityIdentifier("rideDetailEdit")
                    }
                }
            }
            .sheet(isPresented: $showsEditor) {
                JourneyEditorView(
                    train: train,
                    isNew: false,
                    title: localization.text("ios.editJourney", fallback: "Edit journey"),
                    suggestionTrains: suggestionTrains,
                    onCancel: { showsEditor = false },
                    onSave: { edited in
                        if onSave?(edited) == true {
                            showsEditor = false
                        }
                    })
                .railSheet(.full)
            }
    }

    private var offersNotes: Bool { onSaveAwaitingPersistence != nil && tripNoteFlow != nil }

    private func beginEdit() {
        if let onEditJourney {
            onEditJourney(train)
        } else {
            showsEditor = true
        }
    }
}

/// The journey itself, with no navigation of its own.
///
/// Split out because two surfaces show exactly this and disagree about
/// everything around it: the sidebar pushes it into a navigation stack with a
/// title and an Edit button, and the ride panel morphs its own header above it
/// and supplies its own actions. Duplicating the stop timeline to serve both
/// would mean fixing every timeline bug twice.
///
/// ## The card order is the specification
///
/// §5.3 fixes it — identity, route timing, stop timeline, route state, service
/// metadata, advanced record details — and names the thing that must not
/// happen: "不得默认把 `id`、`route_policy`、`route_sections` 展开在 Hero
/// 附近". Those three now live behind one disclosure at the bottom, where they
/// were previously in the second card on screen.
///
/// `includesIdentity` is the one seam between the two surfaces. The pushed
/// version needs the identity card because its navigation bar only carries the
/// train number; the panel version does not, because its header *is* the
/// identity and is still on screen at every stage.
struct RideDetailContent: View {
    let train: Train
    var onRebuild: (() -> Int?)?
    var includesIdentity = true
    /// Whether this surface needs its own origin/destination summary card.
    ///
    /// The selected-journey panel already presents the same stations and times
    /// in `RouteTimingView` immediately above its actions. Repeating them in a
    /// second card adds no information, so that caller turns this off. The
    /// pushed detail screen keeps it because it has no summary above the cards.
    var includesStationPair = true
    /// What a card inside this content is filled with.
    ///
    /// Pushed into a navigation stack it sits on a grouped background and
    /// wants the opaque one. Inside the ride panel it sits on a material over
    /// the map, and an opaque fill there paints over the very translucency the
    /// panel exists to have — so the panel passes a tint instead.
    var surface: AnyShapeStyle = AnyShapeStyle(.background)
    /// Whether this brings its own `ScrollView`.
    ///
    /// The ride panel puts an action row above the journey and needs both to
    /// scroll as one column, so it supplies the scroll view and asks for the
    /// cards alone. The `LazyVStack` stays lazy either way — laziness comes
    /// from the enclosing scroll view, not from this one.
    var scrolls = true
    /// §8.4: the recovery a failed route should offer *first*, ahead of a
    /// retry loop. Absent on surfaces that carry their own Edit action.
    var onEditStops: (() -> Void)?
    /// §8.5: hide from the map, or put it back. Absent on surfaces that have
    /// their own visibility control, so the reader is never offered two.
    var onSetVisible: ((Bool) -> Void)?
    /// §5.3: say that this journey was ridden, or take it back.
    ///
    /// The passport counts what the record says, and only the reader may say
    /// it — this is where they do. Absent on a read-only surface, where the
    /// state is still reported and simply cannot be changed.
    var onSetRidden: ((Bool) -> Void)?
    /// Trip event notes: the presenter shared with the surface's own "Add
    /// note" button. Nil on a read-only surface, which then shows no notes card.
    var tripNoteFlow: TripNoteFlow?
    var actionButtonHeight: CGFloat? = nil

    @Environment(AppLocalization.self) private var localization
    @Environment(DisplaySettings.self) private var displaySettings: DisplaySettings?
    /// The loaded packages, for the passenger spelling of a detected line —
    /// see ``RouteLogoSquare``, which declares this the same way.
    @Environment(RailNetworkStore.self) private var network: RailNetworkStore?
    @Environment(ItineraryStore.self) private var itineraries: ItineraryStore?
    @Environment(RiddenRouteStore.self) private var riddenRoutes: RiddenRouteStore?
    @Environment(\.colorScheme) private var colorScheme
    @State private var rebuild: RebuildPhase = .idle
    @State private var prepared: JourneyDetailSnapshot?
    @State private var expansionRequest: DetailRequest?
    /// What the expanded timeline was prepared for. Its interval colours
    /// depend on the badges, the look, the region and the detected lines, so
    /// a change to any of them prepares it again off the UI thread.
    private struct ExpansionKey: Equatable {
        let request: DetailRequest
        let badges: RouteBadgeIndex?
        let dark: Bool
        let region: String
        let linesReady: Bool
    }
    @State private var expansion: (key: ExpansionKey, visits: [TripTimelineVisit],
                                   intervals: [[TripTimelineStyle.Line]], partial: Bool)?
    private struct RecordedTimeline: Sendable {
        let visits: [TripTimelineVisit]
        let intervals: [[TripTimelineStyle.Line]]
        let overnight: Int?
    }
    @State private var recorded: RecordedTimeline?
    @State private var detectedLines: RiddenLineSequence?
    @State private var routeSummary = ""

    private struct DetailPreparation: Equatable {
        let request: DetailRequest
        let badges: RouteBadgeIndex?
        let language: Localization.Language
        let pending: Bool
        let showsIdentity: Bool
        let dark: Bool
    }
    @State private var detailRegion: Region = .jp

    private enum RebuildPhase: Equatable {
        case idle
        case done(sections: Int)
    }

    @ScaledMetric(relativeTo: .subheadline) private var timeColumnWidth: CGFloat = 52

    private struct DetailRequest: Equatable {
        let train: Train

        static func == (lhs: Self, rhs: Self) -> Bool {
            // Retained COW buffers distinguish exact record edits, including
            // Unicode spelling changes that Swift String equality folds.
            lhs.train == rhs.train
                && ArrayGeneration.same(lhs.train.stops, rhs.train.stops)
                && ArrayGeneration.same(lhs.train.routeSections ?? [], rhs.train.routeSections ?? [])
        }
    }

    var body: some View {
        Group {
            if let prepared, DetailRequest(train: prepared.train) == DetailRequest(train: train) {
                if scrolls {
                    ScrollView { cards(prepared) }
                        .accessibilityIdentifier("rideDetailScrollView")
                } else {
                    cards(prepared)
                }
            } else {
                ProgressView(localization.journeyText("ios.journey.loadingTitle"))
                    .frame(maxWidth: .infinity)
                    .padding(RailSpacing.screenInset)
            }
        }
        .task(id: DetailPreparation(
            request: DetailRequest(train: train), badges: network?.badges,
            language: localization.language, pending: pendingConfirmationIDs.contains(train.id),
            showsIdentity: includesIdentity, dark: colorScheme == .dark
        )) {
            let train = train
            let pending = pendingConfirmationIDs.contains(train.id)
            let dark = colorScheme == .dark
            let badges = network?.badges
            let showSummary = includesIdentity && !pendingConfirmationIDs.contains(train.id)
            let worker = Task.detached(priority: .userInitiated) {
                try Task.checkCancellation()
                let result = JourneyDetailSnapshot(train: train)
                try Task.checkCancellation()
                let lines = RailPackStore.shared.riddenLines(for: train, badges: badges)
                try Task.checkCancellation()
                let summary = showSummary ? JourneyBranding.routeText(of: train, sequence: lines, badges: badges) : ""
                // Prepare the recorded timeline once, off the UI thread.
                // Scrolling, closing and other body updates reuse these arrays.
                let region = Region.resolved(train)
                var record = train
                if pending { record.routeConfirmation = .pending }
                let sequence = pending ? RiddenLineSequence(train: record) : lines
                let visits = train.stops.enumerated().map {
                    TripTimelineVisit(stop: $0.element, recordedIndex: $0.offset)
                }
                let intervals = TripTimelineStyle(train: train, region: region.code, badges: badges,
                                                  dark: dark).intervals(sequence, visits: visits)
                let overnight = Dates.dayBreaks(train).first.flatMap { boundary in
                    train.stops.indices.first { $0 > boundary.index && train.stops[$0].stopType != "pass_through" }
                }
                return (result, region, lines, summary,
                        RecordedTimeline(visits: visits, intervals: intervals, overnight: overnight))
            }
            do {
                let result = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                try Task.checkCancellation()
                prepared = result.0
                detailRegion = result.1
                detectedLines = result.2
                routeSummary = result.3
                recorded = result.4
            } catch { }
        }
    }

    private func cards(_ detail: JourneyDetailSnapshot) -> some View {
        LazyVStack(spacing: RailSpacing.s16) {
            if includesIdentity { identityCard }
            if includesStationPair { stationPairCard }
            if includesIdentity, !train.journeyGroups.isEmpty {
                Label(train.journeyGroups.map(\.name).joined(separator: " · "), systemImage: "folder")
                    .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let recorded { timelineCard(detail, recorded: recorded) }
            if let tripNoteFlow, !(train.tripNotes ?? []).isEmpty {
                TripNotesCard(train: train, flow: tripNoteFlow, surface: surface)
            }
            if confirmation == .notRidden { notRiddenCard }
            if train.visible == false { hiddenCard }
            if riddenRoutes != nil { routeStateCard }
            serviceCard
            advancedCard(detail)
        }
        .padding(.horizontal, RailSpacing.screenInset)
        .padding(.vertical, RailSpacing.s12)
    }

    // MARK: - 1. Identity

    /// The same identity the list row shows, in the same order: the mark, the
    /// service, the date, then what railway it ran on.
    ///
    /// It matters that this is the same shape as ``JourneySummaryRow``'s
    /// header rather than merely the same facts. A reader arrives here by
    /// tapping a row, and the row they tapped led with an operator's mark and
    /// a bold service name; a screen that opens with a generic tram symbol
    /// beside the same name reads as a different journey for the moment it
    /// takes to check.
    private var identityCard: some View {
        HStack(alignment: .center, spacing: RailSpacing.s12) {
            RouteLogoSquare(train: train, side: 44)

            VStack(alignment: .leading, spacing: RailSpacing.s4) {
                HStack(alignment: .firstTextBaseline, spacing: RailSpacing.s8) {
                    Text(train.number)
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if let date = train.date, !date.isEmpty {
                        Text(date)
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                let subtitle = identityDetailText
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(RailSpacing.cardPadding)
        .background(
            surface,
            in: RoundedRectangle(
                cornerRadius: RailStyle.cardCornerRadius,
                style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var pendingConfirmationIDs: Set<String> {
        itineraries?.pendingConfirmationIDs ?? []
    }

    /// §5.5, from the route store. With no store injected the phase is idle,
    /// which the resolver reports as unknown unless this record is unconfirmed.
    private var routeStatus: RideRouteStatus {
        if let riddenRoutes {
            return riddenRoutes.status(
                forTrainID: train.id, pendingConfirmationIDs: pendingConfirmationIDs)
        }
        return RouteStatusResolver.status(
            id: train.id, resolvingIDs: [], entries: [:], phase: .idle,
            pendingConfirmationIDs: pendingConfirmationIDs)
    }

    /// 「特急 · 東海道本線 · JR東海」 — the type, then the line and its
    /// operator, resolved by the same lookup that chose the mark beside them.
    /// Reads the detected route ahead of the recorded names, so this redraws
    /// once ``TraversedLineDetector`` lands.
    private var identityDetailText: String {
        let route = pendingConfirmationIDs.contains(train.id) ? "" : routeSummary
        return [train.trainType.flatMap { $0.isEmpty ? nil : $0 },
                route.isEmpty ? nil : route]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// The ridden lines, per section, from the one derivation every trip
    /// surface reads. Redraws when the solve or the detected geometry lands.
    private var lineSequence: RiddenLineSequence {
        guard !pendingConfirmationIDs.contains(train.id) else {
            var pending = train
            pending.routeConfirmation = .pending
            return RiddenLineSequence(train: pending)
        }
        return detectedLines ?? RiddenLineSequence(train: train)
    }

    // MARK: - 2. Route timing (§7.3)

    @ViewBuilder
    private var stationPairCard: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s12) {
            HStack(alignment: .top, spacing: RailSpacing.s12) {
                stationSummary(
                    stop: train.boardingStopIndex.map { train.stops[$0] },
                    fallbackName: train.origin,
                    fallbackCode: train.originStationCode,
                    role: localization.countryText("popup.departure", fallback: "Departure"),
                    isArrival: false
                )
                    .accessibilityIdentifier("rideDetailDeparture")
                Spacer(minLength: 8)
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                    .padding(.top, RailSpacing.s8)
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                stationSummary(
                    stop: train.alightingStopIndex.map { train.stops[$0] },
                    fallbackName: train.destination,
                    fallbackCode: train.destinationStationCode,
                    role: localization.countryText("popup.arrival", fallback: "Arrival"),
                    isArrival: true
                )
                    .accessibilityIdentifier("rideDetailArrival")
                    .multilineTextAlignment(.trailing)
            }
            // §7.3 / §10.4: the 24+ hour spelling stays exactly as recorded —
            // `25:10` is business data, not a formatting accident — and the
            // detail is where it gets explained instead of rewritten.
            if crossesMidnight {
                Text(localization.text("ios.detail.crossDay"))
                    .railText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(RailSpacing.cardPadding)
        .background(
            surface,
            in: RoundedRectangle(
                cornerRadius: RailStyle.cardCornerRadius,
                style: .continuous))
    }

    private func stationSummary(
        stop: Stop?,
        fallbackName: String,
        fallbackCode: String?,
        role: String,
        isArrival: Bool
    ) -> some View {
        let timing = stop.flatMap { isArrival
            ? RideCardTimeText.arrivalDisplay(of: $0) : RideCardTimeText.departureDisplay(of: $0) }
        let spokenTime = timing.map { timing -> String in
            StopTimingStatus.spoken(role: nil, timing, localization: localization)
        }
        let platform = stop?.platformNumber.flatMap { $0 >= 0 ? $0 : nil }
        // The record's own spelling goes to the readings table with the code
        // the record carries; what the reader sees is the answer.
        let official = stop?.name ?? fallbackName
        let localized = localization.stationName(
            official, in: train, code: stop == nil ? fallbackCode : stop?.n02StationCode)
        let identity = endpointIdentity(stop: stop, isArrival: isArrival)
        let display = BracketedStationText.title(
            officialName: official, localizedTitle: localized,
            regionCode: detailRegion.code, localization: localization)
        let caption = BracketedStationText.secondary(
            officialName: official, regionCode: detailRegion.code,
            qualifier: identity.qualifier, localization: localization,
            includeCountryCode: displaySettings?.showStationCountryCode ?? false)
        return VStack(alignment: isArrival ? .trailing : .leading, spacing: RailSpacing.s4) {
            Text(role)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(display)
                .font(.title3.bold())
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            if stop != nil, !caption.isEmpty {
                Text(caption)
                    .railText(.tertiary)
                    .lineLimit(2)
                    .multilineTextAlignment(isArrival ? .trailing : .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if stop?.stationID?.isEmpty != false {
                Text(localization.text(RegistryStationDisplay.unresolvedKey))
                    .railText(.tertiary)
            }
            if let timing {
                HStack(spacing: RailSpacing.s4) {
                    let shown = JourneyTimeText(timing.shown)
                    Text(shown.clock).font(.headline).monospacedDigit()
                    if let scheduled = timing.scheduled {
                        let plan = JourneyTimeText(scheduled)
                        Text(plan.dayOffset == shown.dayOffset ? plan.clock : JourneyTimeText.compact(scheduled))
                            .font(.subheadline)
                            .monospacedDigit()
                            .strikethrough()
                            .foregroundStyle(.secondary)
                    }
                    dayTag(shown.dayOffset)
                }
                DelayMarker(display: timing, font: .caption)
            }
            if let platform {
                PlatformBadge(number: platform, compact: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [role, stationSpoken(identity), spokenTime,
             platform.map { localization.platformText($0) }]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        )
        .contextMenu {
            StationCopyShareMenuItems(resolving: {
                stationCopyText(stop: stop, index: isArrival ? max(train.stops.count - 1, 0) : 0)
            })
        }
    }

    // MARK: - 3. Stop timeline (§7.4)

    private func timelineCard(_ detail: JourneyDetailSnapshot, recorded: RecordedTimeline) -> some View {
        let request = DetailRequest(train: train)
        let enabled = expansionRequest == request && !pendingConfirmationIDs.contains(train.id)
        let key = ExpansionKey(request: request, badges: network?.badges, dark: colorScheme == .dark,
                               region: detailRegion.code, linesReady: detectedLines != nil)
        let ready = expansion?.key == key
        let current = enabled && ready ? expansion : nil
        let expanded = current?.visits ?? []
        let visits = expanded.isEmpty ? recorded.visits : expanded
        let overnight = recorded.overnight
        let intervals = expanded.isEmpty ? recorded.intervals : current?.intervals ?? recorded.intervals
        return LazyVStack(alignment: .leading, spacing: 0) {
            Text(localization.countryText("sec.stops", fallback: "Stops"))
                .railText(.cardTitle)
            Toggle(localization.text("ios.detail.autoPasses"), isOn: Binding(
                get: { enabled },
                set: { expansionRequest = $0 ? request : nil }
            ))
            .disabled(train.requiresRouteConfirmation || pendingConfirmationIDs.contains(train.id))
            .accessibilityIdentifier("rideDetailAutoPasses")
            .task(id: enabled ? key : nil) {
                guard enabled, !ready else { return }
                let train = train, sequence = detectedLines
                let badges = key.badges, region = key.region, dark = key.dark
                let worker = Task.detached(priority: .userInitiated) {
                    let rows = RailPackStore.shared.timelineVisits(for: train, badges: badges)
                    let intervals = TripTimelineStyle(train: train, region: region, badges: badges, dark: dark)
                        .intervals(sequence ?? RiddenLineSequence(train: train), visits: rows.visits)
                    return (rows.visits, intervals, rows.partial)
                }
                let rows = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
                if !Task.isCancelled { expansion = (key, rows.0, rows.1, rows.2) }
            }
            .padding(.vertical, RailSpacing.s8)
            if enabled {
                if !ready { ProgressView() }
                else {
                    Text(localization.text(expansion?.partial == true ? "ios.detail.partialPasses" : expanded.count > train.stops.count
                        ? "ios.detail.inferredPasses" : "ios.detail.noExtraPasses"))
                        .railText(.tertiary)
                        .padding(.bottom, RailSpacing.s8)
                }
            }
            ForEach(visits.indices, id: \.self) { index in
                let visit = visits[index]
                let lines = intervals.indices.contains(index) ? intervals[index] : nil
                let previous = intervals.indices.contains(index - 1) ? intervals[index - 1] : nil
                let identity = stationIdentity(visit.stop, arrive: previous?.last?.name, depart: lines?.first?.name)
                timelineRow(visit, index: index, isLast: index == visits.count - 1,
                            overnight: overnight != nil && visit.recordedIndex == overnight, detail: detail,
                            lines: lines ?? previous ?? [], identity: identity, expanded: enabled && ready,
                            showsLineNames: lines != nil && lines?.map(\.name) != previous?.map(\.name))
            }
            localTimeNote
        }
        .padding(RailSpacing.cardPadding)
        .background(
            surface,
            in: RoundedRectangle(
                cornerRadius: RailStyle.cardCornerRadius,
                style: .continuous))
        .accessibilityLabel(localization.countryText("table.stopsLabel", fallback: "Stops table"))
        .accessibilityIdentifier("rideDetailStops")
    }

    /// Which clock the times above are on — said once, under the list.
    ///
    /// The app converts nothing: `25:10` is 25:10 in the timetable the reader
    /// copied it from, and rewriting a printed time into the device's zone
    /// would be this app editing somebody else's schedule. So this is a note
    /// about what the record already holds, and it is the answer to the
    /// question a list of bare times raises for a reader who is not in the
    /// region — which, with four networks in one store, is most of the time.
    ///
    /// One note describes the journey's printed clock; any offset comparison
    /// uses the journey date rather than the day the record is viewed.
    private var localTimeNote: some View {
        Text(clockNote(train.journeyClock))
            .railText(.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, RailSpacing.s12)
    }

    /// The sentence under the stop list, for one clock or for two.
    ///
    /// The offset is read on the journey's own day.
    private func clockNote(_ clock: JourneyClock) -> String {
        guard clock.crossesTimeZones, train.stops.count > 1 else {
            let home = clock.home
            // Read historical offsets on the recorded day.
            let instant = home.startOfDay(train.date) ?? Date()
            return localization.journeyText(
                "ios.clock.localTimes",
                [
                    "zone": .string(localization.journeyText(home.name)),
                    "offset": .string(home.utcOffsetText(at: instant)),
                ])
        }
        // Zone names only, no offsets. The crossing sentence already carries
        // two of everything, and the offset that matters to a reader
        // comparing two printed times is the DIFFERENCE, which the ride
        // duration already accounts for.
        let first = clock.clock(atStopIndex: 0)
        let last = clock.clock(atStopIndex: train.stops.count - 1)
        return localization.journeyText(
            "ios.clock.localTimesCrossing",
            [
                "fromZone": .string(localization.journeyText(first.name)),
                "toZone": .string(localization.journeyText(last.name)),
            ])
    }

    private func timelineRow(_ visit: TripTimelineVisit, index: Int, isLast: Bool, overnight: Bool,
                             detail: JourneyDetailSnapshot, lines: [(name: String, color: Color)],
                             identity: StationLabel.Text, expanded: Bool, showsLineNames: Bool) -> some View {
        let stop = visit.stop
        let captions = lines.enumerated().compactMap { index, line in
            index == 0 || lines[index - 1].name != line.name ? line : nil
        }
        let review = visit.alternatives.isEmpty ? [] : [localization.text("ios.detail.tiedRoutes")] +
            visit.alternatives.map { option in
                let name = JourneyBranding.lineLabel(option.line, region: detailRegion.code, badges: network?.badges)
                let stations = option.stations.map {
                    localization.stationName($0.name, code: $0.code, region: detailRegion)
                }
                return name + "  " + stations.joined(separator: "–")
            }
        let markerColor = lines.first?.color ?? JourneyBranding.color(of: train)
        let evidence: StopCallEvidence = expanded && stop.stopType == "pass_through" ? .recordedPass : stop.callEvidence
        return HStack(alignment: .top, spacing: RailSpacing.s12) {
            TripTimelineRail(evidence: evidence, terminal: index == 0 || isLast, overnight: overnight,
                             markerColor: markerColor, segments: isLast ? [] : (lines.isEmpty ? [markerColor] : lines.map(\.color)),
                             ridden: stop.rideSegment)
                .frame(minHeight: isLast ? 18 : (showsLineNames && !lines.isEmpty ? 62 : 44))
            VStack(alignment: .leading, spacing: RailSpacing.s2) {
                HStack(alignment: .firstTextBaseline, spacing: RailSpacing.s4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(BracketedStationText.title(
                            officialName: stop.name,
                            localizedTitle: localization.stationName(
                                stop.name, code: detail.stationCode(named: stop.name, recorded: stop.n02StationCode),
                                region: detailRegion),
                            regionCode: detailRegion.code, localization: localization))
                            .font(.body.weight(evidence == .stop ? .semibold : .regular))
                            .foregroundStyle(stop.rideSegment ? .primary : .secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                        let stopCaption = BracketedStationText.secondary(
                            officialName: stop.name, regionCode: detailRegion.code,
                            qualifier: identity.qualifier, localization: localization,
                            includeCountryCode: displaySettings?.showStationCountryCode ?? false)
                        if !stopCaption.isEmpty {
                            Text(stopCaption)
                                .railText(.tertiary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if visit.recordedIndex != nil && stop.stationID?.isEmpty != false {
                            Text(localization.text(RegistryStationDisplay.unresolvedKey))
                                .railText(.tertiary)
                        }
                    }
                    if stop.stopType != "passenger_stop" && stop.stopType != "pass_through" {
                        Text(stopTypeName(stop.stopType))
                            .railText(.tertiary)
                            .fixedSize()
                    }
                }
                if evidence == .onRouteUnknown {
                    Text(localization.text("ios.routeGuide.onRouteUnknown"))
                        .railText(.tertiary)
                }
                if !review.isEmpty {
                    Text(review.joined(separator: "\n"))
                        .railText(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if showsLineNames {
                    ForEach(Array(captions.enumerated()), id: \.offset) { lineIndex, line in
                        HStack(spacing: RailSpacing.s4) {
                            Rectangle().fill(line.color).frame(width: 18, height: 3)
                                .accessibilityHidden(true)
                            Text((lineIndex > 0 ? "→ " : "") + line.name).railText(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                // …and `ride_segment == false` is spelled out rather than
                // being carried by opacity alone.
                if !stop.rideSegment {
                    Text(localization.text("ios.detail.notRidden"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            timeColumn(stop)
        }
        .frame(minHeight: RailSize.touch, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([accessibilityLabel(for: stop, stationSpoken: stationSpoken(identity))]
            + (overnight ? [localization.text("ios.detail.overnightStation")] : [])
            + (showsLineNames ? captions.map(\.name) : []) + review).joined(separator: ", "))
        .accessibilityIdentifier("rideDetailStop-\(index)")
        .contextMenu {
            StationCopyShareMenuItems(resolving: {
                stationCopyText(stop: stop, index: visit.recordedIndex ?? -1)
            })
        }
    }

    /// Copy and share use the catalog name and one country-unique line, not the transfer caption.
    private func stationCopyText(stop: Stop?, index: Int) -> String {
        let country = detailRegion.code.uppercased()
        guard let stop else {
            return StationLabel.countryOnly(name: "", countryCode: country).full
        }
        guard let code = stop.n02StationCode, !code.isEmpty,
              let catalog = try? loadCatalog(for: detailRegion),
              let station = catalog.station(StationKey(regionCode: detailRegion.code, sourceCode: code))
        else {
            return StationLabel.countryOnly(name: stop.name, countryCode: country).full
        }
        return StationReferenceResolution.copyLabel(
            for: station, catalog: catalog, contextLineIDs: contextLineIDs(around: index))
    }

    private func contextLineIDs(around index: Int) -> Set<String> {
        let sections = prepared?.sections ?? []
        var ids: Set<String> = []
        for sectionIndex in [index - 1, index] {
            guard sections.indices.contains(sectionIndex) else { continue }
            for id in sections[sectionIndex].lineIDs ?? [] { ids.insert(id) }
        }
        return ids
    }

    private func endpointIdentity(stop: Stop?, isArrival: Bool) -> StationLabel.Text {
        let index = isArrival ? train.stops.count - 1 : 0
        if stop != nil, train.stops.indices.contains(index) {
            return stopIdentity(index: index, sequence: lineSequence)
        }
        return StationLabel.countryOnly(name: stop?.name ?? "", countryCode: detailRegion.code.uppercased())
    }

    /// Arrival line is the last run before this stop. Departure line is the
    /// first run after it. A transfer is named where the sequence joins two
    /// lines at this stop.
    private func stopIdentity(index: Int, sequence: RiddenLineSequence) -> StationLabel.Text {
        let stop = train.stops[index]
        let region = detailRegion.code
        func shown(_ interval: Int) -> [String] {
            guard interval >= 0, interval < train.stops.count - 1 else { return [] }
            return JourneyLineText.folded(sequence.stopInterval(interval)) {
                JourneyBranding.lineLabel($0, region: region, badges: network?.badges)
            }.map(\.name)
        }
        return stationIdentity(stop, arrive: shown(index - 1).last, depart: shown(index).first)
    }

    private func stationIdentity(_ stop: Stop, arrive: String?, depart: String?) -> StationLabel.Text {
        let country = detailRegion.code.uppercased()
        if let arrive, let depart, arrive != depart {
            return StationLabel.transferText(name: stop.name, countryCode: country, from: arrive, to: depart)
        }
        if let line = depart ?? arrive {
            return StationLabel.make(name: stop.name, countryCode: country, detail: line)
        }
        return StationLabel.countryOnly(name: stop.name, countryCode: country)
    }

    private func stationSpoken(_ identity: StationLabel.Text) -> String {
        StationLabel.accessibility(
            name: identity.name, countryCode: identity.countryCode,
            spokenDetail: identity.spokenDetail,
            countryName: StationQualifierCopy.countryName(identity.countryCode, localization: localization))
    }

    /// Keep the same column width for calls, passes and missing times.
    private func timeColumn(_ stop: Stop) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let mark = stop.timelinePassMark {
                Text(verbatim: mark)
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.secondary)
                    .frame(width: timeColumnWidth)
            } else {
                timeRow(stop.arrival,
                        title: localization.countryText("tag.arr", fallback: "Arr"), emphasised: true)
                timeRow(stop.departure,
                        title: localization.countryText("tag.dep", fallback: "Dep"), emphasised: false)
                actualTimeRow(localization.text("ios.editor.actualArrival"),
                              scheduled: stop.arrival, actual: stop.actualArrival)
                actualTimeRow(localization.text("ios.editor.actualDeparture"),
                              scheduled: stop.departure, actual: stop.actualDeparture)
            }
            if let platform = stop.platformNumber, platform >= 0 {
                PlatformBadge(number: platform, compact: true)
            }
        }
        .frame(minWidth: timeColumnWidth, alignment: .trailing)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func actualTimeRow(_ title: String, scheduled: String?, actual: String?) -> some View {
        if let actual, !actual.isEmpty {
            HStack(spacing: RailSpacing.s4) {
                let value = JourneyTimeText(actual)
                Text("\(title) \(value.clock)")
                dayTag(value.dayOffset)
                if let status = StopTimingStatus.localizedLabel(
                    scheduled: scheduled, actual: actual, localization: localization) {
                    Text(status).foregroundStyle(.secondary)
                }
            }
            .font(.caption2.monospacedDigit())
        }
    }

    @ViewBuilder
    private func timeRow(_ time: String?, title: String, emphasised: Bool) -> some View {
        if let time, !time.isEmpty {
            HStack(spacing: RailSpacing.s4) {
                Text(title).font(.caption2).foregroundStyle(.secondary)
                let value = JourneyTimeText(time)
                Text(value.clock)
                    .font(emphasised ? .subheadline : .caption)
                    .monospacedDigit()
                    .foregroundStyle(emphasised ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                dayTag(value.dayOffset)
            }
        }
    }

    @ViewBuilder
    private func dayTag(_ offset: Int) -> some View {
        if offset > 0 {
            Text(offset == 1 ? localization.text("ios.detail.nextDay") : "+\(offset)")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, RailSpacing.s4)
                .padding(.vertical, 1)
                .background(Color.secondary.opacity(0.14), in: Capsule())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    // MARK: - 4a. Not ridden yet (§5.3)

    /// What the record says about whether this journey happened.
    private var confirmation: RideLedger.Confirmation {
        RideLedger.confirmation(of: train)
    }

    private var confirmationKey: String {
        switch confirmation {
        case .ridden: "ios.detail.riddenYes"
        case .partly: "ios.detail.riddenPartly"
        case .notRidden: "ios.detail.riddenNo"
        }
    }

    /// The prominent half of the ride confirmation, shown only while the
    /// journey is not being counted.
    ///
    /// Written the way ``hiddenCard`` is, and placed in the same slot, because
    /// it is the same kind of statement: a record is in a state that changes
    /// what the rest of the app shows, and the action out of that state is the
    /// primary one while it lasts. The copy has to carry the whole rule — that
    /// nothing is wrong, that the mileage is simply not counted, and that a
    /// date will never decide this — because this card is the only place the
    /// reader meets it.
    private var notRiddenCard: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s8) {
            Label(
                localization.text("ios.detail.notRiddenTitle"),
                systemImage: "circle.dashed"
            )
            .railText(.cardTitle)
            Text(localization.text("ios.detail.notRiddenDetail"))
                .railText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let onSetRidden {
                Button(localization.text("ios.detail.confirmRidden")) { onSetRidden(true) }
                    .modifier(DetailActionSizing(prominent: true, visualHeight: actionButtonHeight))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RailSpacing.cardPadding)
        .background(
            surface,
            in: RoundedRectangle(
                cornerRadius: RailStyle.cardCornerRadius,
                style: .continuous))
    }

    // MARK: - 4b. Hidden (§8.5)

    private var hiddenCard: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s8) {
            Label(
                localization.text("ios.detail.hiddenTitle"),
                systemImage: "eye.slash"
            )
            .railText(.cardTitle)
            Text(localization.text("ios.detail.hiddenDetail"))
                .railText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // §8.5: showing it again is the primary action while hidden.
            if let onSetVisible {
                Button(localization.text("ios.detail.showOnMap")) { onSetVisible(true) }
                    .modifier(DetailActionSizing(prominent: true, visualHeight: actionButtonHeight))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RailSpacing.cardPadding)
        .background(
            surface,
            in: RoundedRectangle(
                cornerRadius: RailStyle.cardCornerRadius,
                style: .continuous))
    }

    // MARK: - 4c. Route state (§5.5)

    private var routeStateCard: some View {
        RideRouteStateCard(
            train: train,
            status: routeStatus,
            surface: surface,
            rebuiltSections: rebuiltSections,
            onRebuild: onRebuild.map { rebuildAction in
                {
                    if let sections = rebuildAction() {
                        rebuild = .done(sections: sections)
                    }
                }
            },
            onEditStops: onEditStops,
            regionCode: detailRegion.code)
    }

    private var rebuiltSections: Int? {
        if case .done(let sections) = rebuild { return sections }
        return nil
    }

    // MARK: - 5. Service metadata

    private var serviceCard: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s12) {
            Text(localization.text("ios.detail.service")).railText(.cardTitle)
            if let notes = train.notes, !notes.isEmpty {
                VStack(alignment: .leading, spacing: RailSpacing.s4) {
                    Text(localization.text("ios.ai.notes")).font(.subheadline.weight(.semibold))
                    Text(notes).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let company = train.company, !company.isEmpty {
                LabeledContent(
                    localization.countryText("field.company", fallback: "Operator"),
                    value: JourneyBranding.companyText(company))
            }
            if let type = train.trainType, !type.isEmpty {
                LabeledContent(
                    localization.countryText("field.trainType", fallback: "Train type"), value: type)
            }
            if let vehicleType = train.vehicleType, !vehicleType.isEmpty {
                LabeledContent(localization.text("ios.editor.vehicleType"), value: vehicleType)
            }
            if let direction = train.direction, !direction.isEmpty {
                LabeledContent(
                    localization.countryText("field.direction", fallback: "Direction"),
                    value: direction)
            }
            LabeledContent(
                localization.text("ios.recordedStops", fallback: "Recorded stops"),
                value: train.stops.count.formatted()
            )
            LabeledContent(
                localization.text("ios.detail.riddenState"),
                value: localization.text(confirmationKey)
            )
            // Offered only while the journey IS counted — while it is not, the
            // opposite action is the prominent one on the card above, and two
            // copies of one control on one screen is two answers to one
            // question. The same rule ``onSetVisible`` follows two rows down.
            if let onSetRidden, confirmation != .notRidden {
                Button(
                    localization.text("ios.detail.markNotRidden"),
                    systemImage: "circle.dashed"
                ) {
                    onSetRidden(false)
                }
                .modifier(DetailActionSizing(visualHeight: actionButtonHeight))
            }
            LabeledContent(
                localization.text("ios.visibility", fallback: "Visibility"),
                value: train.visible == false
                    ? localization.countryText("state.hidden", fallback: "Hidden")
                    : localization.countryText("state.shown", fallback: "Shown")
            )
            // §5.4 wording: a specific verb, not "toggle display". Offered
            // only while the journey is shown — while it is hidden the same
            // action is the prominent one on the card above, and two copies of
            // one control on one screen is two answers to one question.
            if let onSetVisible, train.visible != false {
                Button(localization.text("ios.detail.hideFromMap"), systemImage: "eye.slash") {
                    onSetVisible(false)
                }
                .accessibilityIdentifier("rideDetailHide")
                .modifier(DetailActionSizing(visualHeight: actionButtonHeight))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RailSpacing.cardPadding)
        .background(
            surface,
            in: RoundedRectangle(
                cornerRadius: RailStyle.cardCornerRadius,
                style: .continuous))
    }

    // MARK: - 6. Advanced record details

    private func advancedCard(_ detail: JourneyDetailSnapshot) -> some View {
        DisclosureGroup {
            LazyVStack(alignment: .leading, spacing: RailSpacing.s12) {
                LabeledContent(
                    localization.countryText("field.id", fallback: "Identifier"), value: train.id)
                LabeledContent(
                    localization.text("ios.routePolicy", fallback: "Route policy"),
                    value: routePolicySummary)
                Divider()
                Text(
                    localization.text(
                        "ios.detail.routeSections", params: ["count": .number(Double(train.routeSections?.count ?? 0))])
                )
                .font(.subheadline.weight(.semibold))
                if let sections = train.routeSections, !sections.isEmpty {
                    ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                        Text(sectionLabel(section, index: index, detail: detail))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("rideDetailSection-\(index)")
                    }
                } else {
                    Text(localization.text("ios.detail.noRouteSections"))
                        .railText(.tertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, RailSpacing.s8)
        } label: {
            Text(localization.text("ios.detail.advanced")).railText(.cardTitle)
        }
        .accessibilityIdentifier("rideDetailAdvancedToggle")
        .padding(RailSpacing.cardPadding)
        .background(
            surface,
            in: RoundedRectangle(
                cornerRadius: RailStyle.cardCornerRadius,
                style: .continuous))
    }

    private var routePolicySummary: String {
        guard let policy = train.routePolicy else {
            return localization.text("ios.editor.automatic")
        }
        switch policy.institutionFilterMode {
        case "hard": return localization.text("ios.editor.hardConstraint")
        case "soft": return localization.text("ios.editor.softPreference")
        default: return localization.text("ios.editor.automatic")
        }
    }

    private func sectionLabel(_ section: RouteSection, index: Int, detail: JourneyDetailSnapshot) -> String {
        localization.text(
            "ios.route.affectedSection", params: [
                "index": .number(Double(index + 1)),
                "from": .string(localization.sectionEndpoint(name: section.from, code: section.fromN02StationCode,
                    in: train, stopIndex: index, resolveCode: detail.stationCode(named:recorded:))),
                "to": .string(localization.sectionEndpoint(name: section.to, code: section.toN02StationCode,
                    in: train, stopIndex: index + 1, resolveCode: detail.stationCode(named:recorded:))),
            ])
    }

    // MARK: - Values

    private var crossesMidnight: Bool {
        Dates.hasCrossDayTimes(train)
    }

    private func stopTypeName(_ type: String) -> String {
        localization.countryText("stoptype.\(type)", fallback: type)
    }

    /// §7.4's reading order: 站名，类型，到达时间，出发时间，是否乘坐.
    private func accessibilityLabel(for stop: Stop, stationSpoken: String) -> String {
        let evidence = stop.callEvidence
        // A station the planner put on the route is not announced as a pass.
        var values = [stationSpoken, evidence == .onRouteUnknown
            ? localization.text("ios.routeGuide.onRouteUnknown") : stopTypeName(stop.stopType)]
        if stop.timelinePassMark == nil {
            if let arrival = stop.arrival, !arrival.isEmpty {
                values.append(
                    [
                        localization.countryText("popup.arrival", fallback: "arrival"),
                        StopTimingStatus.spokenClock(arrival, localization: localization),
                    ].compactMap { $0 }.joined(separator: " "))
            }
            if let departure = stop.departure, !departure.isEmpty {
                values.append(
                    [
                        localization.countryText("popup.departure", fallback: "departure"),
                        StopTimingStatus.spokenClock(departure, localization: localization),
                    ].compactMap { $0 }.joined(separator: " "))
            }
            if let actual = stop.actualArrival, !actual.isEmpty {
                values.append([
                    localization.text("ios.editor.actualArrival"), StopTimingStatus.spokenClock(actual, localization: localization),
                    StopTimingStatus.localizedLabel(
                        scheduled: stop.arrival, actual: actual, localization: localization),
                ].compactMap { $0 }.joined(separator: " "))
            }
            if let actual = stop.actualDeparture, !actual.isEmpty {
                values.append([
                    localization.text("ios.editor.actualDeparture"), StopTimingStatus.spokenClock(actual, localization: localization),
                    StopTimingStatus.localizedLabel(
                        scheduled: stop.departure, actual: actual, localization: localization),
                ].compactMap { $0 }.joined(separator: " "))
            }
        }
        values.append(
            "\(localization.countryText("popup.rideSegment", fallback: "ridden")): "
                + localization.countryText(
                    stop.rideSegment ? "popup.yes" : "popup.no",
                    fallback: stop.rideSegment ? "yes" : "no")
        )
        return values.joined(separator: ", ")
    }
}

// MARK: - Route state (§5.5, §8.4, §13.3)

/// The card that answers "路线是否可信，用户是否需要参与？".
///
/// Every failing state is written in §13.3's four parts, in this order:
///
///   title      发生了什么      "Route needs review"
///   detail     影响了什么      which sections did not draw, by name
///   kept       保留了什么      the record is unchanged, no straight line
///   actions    下一步          edit the stops first, rebuild second
///
/// The affected-section list is the part that could not exist before this
/// slice. `RiddenRouteStore` answered "did this journey draw?" with one bit,
/// so a six-section journey that drew four looked exactly like one that drew
/// six; `RouteOutcome.partial` now carries the stretches that did not, and
/// they are named here rather than summarised as "something failed".
private struct RideRouteStateCard: View {
    let train: Train
    let status: RideRouteStatus
    let surface: AnyShapeStyle
    /// Set once a rebuild has written sections back, so §8.4's "在原位置显示
    /// 完成状态" is an in-place line rather than an alert.
    let rebuiltSections: Int?
    let onRebuild: (() -> Void)?
    let onEditStops: (() -> Void)?
    let regionCode: String

    @Environment(AppLocalization.self) private var localization
    @Environment(DisplaySettings.self) private var displaySettings: DisplaySettings?

    var body: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s12) {
            header
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !gaps.isEmpty { affectedSections }
            // §13.3 line three, and §1.1's promise: nothing was deleted and no
            // straight line stood in for railway.
            if status.isNoteworthy, status != .unknown, status != .resolving {
                Text(localization.text("ios.route.recordKept"))
                    .railText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RailSpacing.cardPadding)
        .background(
            surface,
            in: RoundedRectangle(
                cornerRadius: RailStyle.cardCornerRadius,
                style: .continuous))
    }

    private var header: some View {
        HStack(spacing: RailSpacing.s8) {
            if isBusy {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
            }
            Text(title)
                .railText(.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        // §10.2: the state changes under the reader while a solve runs.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isBusy ? .updatesFrequently : [])
    }

    private var affectedSections: some View {
        VStack(alignment: .leading, spacing: RailSpacing.s4) {
            Text(localization.text("ios.route.affected"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(gaps, id: \.segmentIndex) { gap in
                Text(gap.isBoundary
                    ? localization.text("ios.route.connectionUnverified", params: [
                        "station": .string(name(gap.from, stopIndex: gap.segmentIndex)),
                    ])
                    : gap.isUnproven
                    ? localization.text("ios.route.unprovenSection", params: [
                        "from": .string(name(gap.from, stopIndex: gap.segmentIndex)),
                        "to": .string(name(gap.to, stopIndex: gap.segmentIndex + 1)),
                    ])
                    : localization.text(
                        "ios.route.affectedSection", params: [
                            "index": .number(Double(gap.segmentIndex + 1)),
                            "from": .string(name(gap.from, stopIndex: gap.segmentIndex)),
                            "to": .string(name(gap.to, stopIndex: gap.segmentIndex + 1)),
                        ])
                )
                .font(.footnote) // ui-token-ok: compact tinted gap notice inside the route card
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(RailSpacing.s8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            tint.opacity(0.12),
            in: RoundedRectangle(
                cornerRadius: RailStyle.controlCornerRadius,
                style: .continuous))
    }

    @ViewBuilder
    private var actions: some View {
        // §8.4: the explanation comes *before* the button, so a rebuild is
        // never a verb with no stated consequence.
        if onRebuild != nil {
            Text(localization.text("ios.route.rebuildExplain"))
                .railText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        VStack(alignment: .leading, spacing: RailSpacing.s8) {
            // §8.4 / §5.5: for a route that needs a human decision, editing the
            // stops leads. Offering "retry" as the prominent action against a
            // solver that already failed on the same input is the dead loop the
            // spec names.
            if needsHumanFix, let onEditStops {
                Button(localization.text("ios.route.editStops"), systemImage: "list.bullet") {
                    onEditStops()
                }
                .buttonStyle(.railPrimary(fillsWidth: true))
            }
            if let onRebuild {
                let button = Button(
                    localization.countryText("btn.rebuildRoute", fallback: "Rebuild route"),
                    systemImage: "arrow.trianglehead.2.clockwise.rotate.90",
                    action: onRebuild
                )
                .disabled(isBusy)
                // §3.1: exactly one filled button on a surface. When the stops
                // need a human decision, "Edit stops" above holds that slot.
                if prefersProminentRebuild {
                    button.buttonStyle(.railPrimary(fillsWidth: true))
                } else {
                    button.buttonStyle(.railSecondary(fillsWidth: true))
                }
            }
            if needsHumanFix, onEditStops == nil, onRebuild == nil {
                Text(localization.text("ios.route.viewConstraints"))
                    .railText(.secondary)
            }
        }

        if let rebuiltSections {
            // §8.4: "普通成功无需弹窗；在原位置显示完成状态".
            Text(
                localization.countryText(
                    "status.routeSectionsRebuilt",
                    params: ["count": .number(Double(rebuiltSections))],
                    fallback: "Rebuilt \(rebuiltSections) route sections.")
            )
            .railText(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.updatesFrequently)
        }
    }

    // MARK: - What the state says

    private var isBusy: Bool { status == .resolving || status == .unknown }

    private var needsHumanFix: Bool {
        switch status {
        case .pendingConfirmation, .needsReview, .unavailable, .noRoute: true
        default: false
        }
    }

    /// The rebuild is the prominent action only when nothing better is offered
    /// — §3.1 allows exactly one filled button on a surface.
    private var prefersProminentRebuild: Bool {
        !needsHumanFix || onEditStops == nil
    }

    private var title: String {
        switch status {
        case .pendingConfirmation: localization.text("ios.routeGuide.pending")
        case .unknown: localization.text("ios.route.preparing")
        case .resolving: localization.text("ios.route.resolving")
        case .resolved: localization.text("ios.route.resolved")
        case .needsReview: localization.text("ios.route.needsReview")
        case .unavailable: localization.text("ios.route.unavailable")
        case .noRoute: localization.text("ios.route.noSections")
        }
    }

    private var detail: String? {
        switch status {
        case .pendingConfirmation:
            localization.text("ios.routeGuide.pendingNote")
        case .unknown:
            localization.text("ios.route.preparingDetail")
        case .resolving:
            localization.text("ios.route.resolvingDetail")
        case .resolved(let sections):
            localization.text(
                "ios.route.resolvedDetail", params: ["count": .number(Double(sections))])
        case .needsReview(let solved, let expected, _):
            localization.text(
                "ios.route.needsReviewDetail", params: ["solved": .number(Double(solved)), "expected": .number(Double(expected))])
        case .unavailable(let expected, let reason):
            // §13.3 line two — what it affected. A load failure carries its own
            // message; the ordinary "no path fits the constraints" case is said
            // in the catalog's words, which both apps already share.
            reason
                ?? (localization.text(
                    "ios.route.unavailableDetail", params: ["expected": .number(Double(expected))])
                    + "\n"
                    + localization.countryText("status.routeNoPath", fallback: ""))
        case .noRoute:
            localization.text("ios.route.noSectionsDetail")
        }
    }

    /// The stretches with no drawn railway.
    ///
    /// `partial` carries them; `unavailable` does not, because nothing solved
    /// and the store has no per-section answer to report — so the journey's own
    /// section list is what is affected, and it is read off the record here.
    private var gaps: [RiddenRouteStore.SectionGap] {
        switch status {
        case .needsReview(_, _, let gaps):
            return gaps
        case .unavailable:
            return (train.routeSections ?? []).enumerated().map { index, section in
                RiddenRouteStore.SectionGap(
                    segmentIndex: index, from: section.from, to: section.to)
            }
        default:
            return []
        }
    }

    private func name(_ value: String?, stopIndex: Int) -> String {
        let stop = train.stops.indices.contains(stopIndex) ? train.stops[stopIndex] : nil
        if let value, !value.isEmpty {
            return BracketedStationText.title(
                officialName: value,
                localizedTitle: localization.stationName(value, in: train, code: stop?.n02StationCode),
                regionCode: regionCode, localization: localization)
        }
        if let stop, !stop.name.isEmpty {
            return BracketedStationText.title(
                officialName: stop.name,
                localizedTitle: localization.stationName(stop.name, in: train, code: stop.n02StationCode),
                regionCode: regionCode, localization: localization)
        }
        return localization.text("ios.route.unnamedStation")
    }

    private var symbol: String {
        switch status {
        case .pendingConfirmation: "questionmark.circle"
        case .resolved: "checkmark.circle"
        case .needsReview: "exclamationmark.triangle"
        case .unavailable: "xmark.octagon"
        case .noRoute: "point.topleft.down.to.point.bottomright.curvepath"
        case .unknown, .resolving: "clock"
        }
    }

    /// §10.5: colour is the second encoding, never the only one — the title
    /// beside it already says the state in words.
    private var tint: Color {
        switch status {
        case .needsReview: RailStatusKind.warning.tint
        case .unavailable: RailStatusKind.error.tint
        default: .primary
        }
    }
}

/// The journey detail and its exported image use the same marker and rail.
struct TripTimelineRail: View {
    let evidence: StopCallEvidence
    let terminal: Bool
    let overnight: Bool
    let markerColor: Color
    let segments: [Color]
    let ridden: Bool

    var body: some View {
        Color.clear
            .frame(width: 18)
            .overlay {
                if !segments.isEmpty {
                    connection(segments)
                        .opacity(ridden ? 1 : 0.2)
                }
            }
            .overlay(alignment: .top) {
                visitSymbol(evidence, terminal: terminal, overnight: overnight, color: markerColor)
                    .opacity(ridden ? 1 : 0.4)
                    .frame(width: 18, height: 18)
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func visitSymbol(_ evidence: StopCallEvidence, terminal: Bool, overnight: Bool, color: Color) -> some View {
        if overnight {
            Image(systemName: "moon.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.yellow)
                .frame(width: 17, height: 17)
                .background(Color(red: 0.11, green: 0.15, blue: 0.36), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white, lineWidth: 1))
        } else if evidence == .onRouteUnknown {
            Circle().fill(color).frame(width: 6, height: 6)
        } else if evidence == .recordedPass {
            Rectangle().fill(Color(white: 0.12))
                .overlay(Rectangle().strokeBorder(.white, lineWidth: 1))
                .frame(width: 8, height: 8)
                .rotationEffect(.degrees(45))
        } else {
            Circle().fill(.white)
                .overlay(Circle().strokeBorder(Color(white: 0.12), lineWidth: 1.6))
                .overlay {
                    if terminal { Circle().fill(Color(white: 0.12)).frame(width: 5, height: 5) }
                }
                .frame(width: terminal ? 15 : 12, height: terminal ? 15 : 12)
        }
    }

    /// Equal portions between marker centres. A visible junction is
    /// already an interval boundary, so its colour changes at the marker.
    private func connection(_ segments: [Color]) -> some View {
        let colors = segments.reduce(into: [Color]()) { result, color in
            if result.last != color { result.append(color) }
        }
        return VStack(spacing: 0) {
            ForEach(colors.indices, id: \.self) { index in
                Rectangle().fill(colors[index]).frame(maxHeight: .infinity)
            }
        }
        .frame(width: 3)
        .offset(y: 9)
        .accessibilityHidden(true)
    }
}

struct TripTimelineStyle: Sendable {
    typealias Line = (name: String, color: Color)
    let train: Train
    let region: String
    let badges: RouteBadgeIndex?
    let dark: Bool

    func intervals(_ sequence: RiddenLineSequence, visits: [TripTimelineVisit]) -> [[Line]] {
        let solvedIDs = Set(sequence.resolvedLineIDs).union(visits.compactMap { $0.outgoing?.lineID })
        // Expansion can add hundreds of consecutive visits on one line.
        // Resolve each unique line once for this language, palette and render.
        var styles: [RiddenLineSequence.Line: [(name: String, color: Color)]] = [:]
        return visits.dropLast().map { visit in
            if let line = visit.outgoing {
                if let cached = styles[line] { return cached }
                let resolved = timelineLines(([line], []), solvedIDs: solvedIDs)
                styles[line] = resolved
                return resolved
            }
            return timelineLines(sequence.stopInterval(visit.recordedIndex ?? -1), solvedIDs: solvedIDs)
        }
    }

    /// Each connecting straight line follows its run's railway palette, so a
    /// through service changes colour at its changeover station. A stop
    /// interval that runs through several lines (東横線 → みなとみらい線)
    /// displays each colour in travel order on a single stroke.
    private func timelineLines(
        _ runs: (runs: [RiddenLineSequence.Line], boundaries: [RiddenLineSequence.Boundary]),
        solvedIDs: Set<String>
    ) -> [(name: String, color: Color)] {
        return JourneyLineText.folded(runs, preserveOperatorChanges: true) {
            JourneyBranding.lineLabel($0, region: region, badges: badges)
        }.map { shown in
            let line = shown.line
            // A line id from a solved route is trusted; a recorded run's id
            // only when the package names it the same as the run.
            let trustedID = line.lineID.flatMap {
                solvedIDs.contains($0) || badges?.lineName(lineID: $0) == line.name ? $0 : nil
            }
            let colorHex = trustedID.flatMap { badges?.color(lineID: $0, dark: dark) }
                ?? line.operatorName.flatMap {
                    badges?.color(region: region, operatorName: $0, lineName: line.name, dark: dark)
                }
                ?? badges?.color(region: region, operatorName: nil, lineName: line.name, dark: dark)
            return (shown.name, colorHex.flatMap { Color(hex: $0) } ?? JourneyBranding.color(of: train))
        }
    }
}
