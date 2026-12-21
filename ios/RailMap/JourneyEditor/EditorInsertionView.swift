import RailApplication
import RailCore
import RailPresentation
import SwiftUI

/// One insertion point for the journey header and the editable stop list.
/// A section proposal is pinned to these two station occurrences.
struct EditorInsertionView: View, JourneyEditorLabelling {
    @Environment(AppLocalization.self) var localization
    let model: TripDraftModel
    let insertion: TripDraftModel.Insertion
    let compareRoutes: ((EditorRouteComparison?) -> Void)?
    @State private var query = ""
    @State private var routes: [TripRoutePlanner.Corridor] = []
    @State private var available: Set<String> = []
    @State private var loaded = false
    @State private var searchLimited = false
    @State private var connectionMessage: String?
    @State private var suggestedStations: Set<String> = []
    @State private var allowOtherStations = false
    @State private var conflict = false
    @State private var includeChanges = false
    @State private var filteredIDs: Set<String> = []
    @State private var filteredQuery: String?

    private var codes: [String] {
        insertion.recorded ? (insertion.preview ?? model.draft).stops.map { $0.n02StationCode ?? "" } : model.orderedWaypoints
    }
    private var index: Int { insertion.after }
    private var ready: Bool { codes.indices.contains(index) && codes.indices.contains(index + 1) }

    private var candidateLineIDs: Set<String> {
        Set(routes.filter { available.contains($0.id) }.flatMap { $0.choice.lineIDs })
    }

    private var preferredLineIDs: Set<String> {
        let lines = candidateLineIDs
        let selected = lines.intersection(model.routeLineIDs)
        return selected.isEmpty ? lines : selected
    }

    var body: some View {
        RailMenuList {
            if ready {
                Section {
                    NavigationLink {
                        StationPickerView(
                            regionCode: model.region.code,
                            rideDate: model.dateChosen ? model.dayString(model.departure) : nil,
                            onSelectWithLine: { station, line, stationID in insert(station, id: stationID, line: line) },
                            focusesSearchOnAppear: true,
                            stationAllowed: { allowedStation($0) },
                            preferredLineIDs: preferredLineIDs,
                            allowedLineIDs: allowOtherStations || candidateLineIDs.isEmpty ? nil : candidateLineIDs)
                    } label: {
                        Label(localization.text("ios.newTrip.searchStation"), systemImage: "magnifyingglass")
                    }.railTraceTap("NavigationLink")
                    .accessibilityIdentifier("newTripSearchInsert")
                    .disabled(!loaded)
                    if !suggestedStations.isEmpty || !candidateLineIDs.isEmpty {
                        Toggle(localization.text("ios.newTrip.allowOutside"), isOn: ($allowOtherStations).railTraced("Toggle"))
                            .accessibilityIdentifier("newTripAllowOutside")
                    }
                    if conflict { Text(localization.text("ios.newTrip.fillConflict")).foregroundStyle(.secondary) }
                } header: {
                    Text(title(codes[index]) + " → " + title(codes[index + 1]))
                } footer: {
                    Text(localization.text("ios.newTrip.insertHint"))
                }
                Section(localization.text("ios.newTrip.insertSection")) {
                    if !insertion.recorded && model.awaitingRouteRequest {
                        Button(localization.text("ios.newTrip.findRoutes")) { RailTrace.mark("Button"); model.requestRoutes() }
                            .disabled(model.requiredInput != nil || model.invalidNewOrder)
                            .accessibilityIdentifier("newTripFindSectionRoutes")
                    } else if !loaded || (!query.isEmpty && filteredQuery != query) { ProgressView() }
                    else {
                        if let connectionMessage {
                            Text(localization.text(connectionMessage)).font(.subheadline).foregroundStyle(.secondary)
                        } else if searchLimited {
                            Text(localization.text(available.isEmpty ? "ios.newTrip.truncated" : "ios.newTrip.limitedRoutes"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        let matching = routes.filter { query.isEmpty || filteredIDs.contains($0.id) }
                        let direct = matching.filter { available.contains($0.id) && Set($0.choice.lineIDs).count == 1 }
                        let includesService = matching.contains { Set($0.choice.lineIDs).count > 1 && model.matchesService($0) }
                        let narrow = !includesService && !direct.isEmpty && matching.contains { Set($0.choice.lineIDs).count > 1 }
                        let visible = narrow && !includeChanges ? direct : matching
                        if narrow {
                            Toggle(localization.text("ios.newTrip.otherPaths"), isOn: ($includeChanges).railTraced("Toggle"))
                                .accessibilityIdentifier("newTripInsertOtherPaths")
                        }
                        if visible.contains(where: { available.contains($0.id) }), let compareRoutes {
                            Button {
                                RailTrace.mark("Button")
                                let usable = visible.filter { available.contains($0.id) }
                                let original = codes
                                compareRoutes(EditorRouteComparison(model: model, candidates: usable,
                                    labels: usable.map(label)) { choice in
                                    guard codes == original, usable.indices.contains(choice) else { return }
                                    apply(usable[choice])
                                })
                            } label: {
                                Label(localization.text("ios.newTrip.chooseOnMap"), systemImage: "map")
                            }
                            .accessibilityIdentifier("newTripInsertCompare")
                            .disabled(model.requiredInput != nil)
                        }
                        if available.isEmpty && !searchLimited { Text(localization.text("ios.newTrip.fillConflict")) }
                        ForEach(visible) { route in
                            let permitted = available.contains(route.id) && (!model.isNewTrip || model.requiredInput == nil)
                            Button { RailTrace.mark("Button"); apply(route) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    if permitted && visible.first(where: { available.contains($0.id) })?.id == route.id {
                                        Label(localization.text("ios.newTrip.recommended"), systemImage: "checkmark.circle")
                                            .font(.caption.weight(.medium))
                                    }
                                    Text(label(route)).font(.headline)
                                    Text(stations(route).joined(separator: " → ")).font(.subheadline)
                                    if !available.contains(route.id) { Text(localization.text("ios.newTrip.invalidOrder")).font(.caption) }
                                    else if let blocker = model.requiredInput { Text(localization.text(blocker.key)).font(.caption) }
                                }
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                            }
                            .disabled(!permitted)
                            .accessibilityIdentifier("newTripInterval-" + String(routes.firstIndex(of: route) ?? 0))
                        }
                    }
                }
            }
        }
        .navigationTitle(localization.text("ios.newTrip.insertStation"))
        .railInlineNavigation()
        .railPageSearch(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(localization.text("ios.editor.timetableSearchPrompt")))
        .task(id: codes + [model.plannedIdentity, model.routeIdentity, model.requestedRouteIdentity ?? ""]) { await load() }
        .onDisappear { compareRoutes?(nil) }
        .task(id: [query, String(loaded)]) { await search() }
    }

    private func title(_ code: String) -> String {
        let station = model.catalog?.station(StationKey(regionCode: model.region.code, sourceCode: code))
        return localization.stationName(station?.name ?? code, code: code, region: model.region)
    }

    private func stations(_ route: TripRoutePlanner.Corridor) -> [String] {
        route.choice.stations.map { localization.stationName($0.name, code: $0.code, region: model.region) }
    }

    private func label(_ route: TripRoutePlanner.Corridor) -> String {
        route.choice.lineIDs.map { id in
            let name = model.databaseLineName(for: id) ?? id
            if model.region == .jp, localization.language == .en {
                return JapaneseRailNames.shared?.line(id: id, name: name) ?? name
            }
            return model.lineName(for: id) ?? name
        }.joined(separator: " → ")
    }

    private func search() async {
        let input = query
        guard !input.isEmpty, loaded else { return }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let rows = routes.map { route in
            (route.id, [label(route)] + route.lineNames + route.operatorNames,
             zip(stations(route), route.choice.stations).map { $0 + " " + $1.name })
        }
        let ids = await Task.detached(priority: .userInitiated) {
            let search = TimetableSearch(input)
            return Set(rows.filter { search.matches(fields: $0.1, stops: $0.2) }.map(\.0))
        }.value
        guard !Task.isCancelled else { return }
        filteredIDs = ids
        filteredQuery = input
    }

    private func load() async {
        guard ready, let package = model.package else { loaded = true; return }
        loaded = false
        searchLimited = false
        connectionMessage = nil
        routes = []
        available = []
        suggestedStations = []
        filteredQuery = nil
        let input = codes
        let from = input[index], to = input[index + 1]
        let day = model.dayString(model.departure)
        let hints = Set(model.routeLineIDs + [model.originLine?.id, model.destinationLine?.id].compactMap { $0 })
        var checked: JourneyEditorView.PlannedSection
        if !insertion.recorded, model.routeEdited {
            // The editor already applied endpoint hints, physical and date checks.
            // Wait for the matching draft instead of starting a competing solver.
            guard model.plannedIdentity == model.routeIdentity else {
                loaded = model.awaitingRouteRequest || model.routeProofFailure != nil
                return
            }
            guard model.sections.indices.contains(index) else { loaded = true; return }
            checked = model.sections[index]
        } else {
            let base = TripRoutePlanner.Request(originCode: from, destinationCode: to,
                trainType: model.trainType, serviceName: model.resolvedTrainNumber, localSearch: model.isNewTrip)
            let worker = Task.detached(priority: .userInitiated) { () throws -> TripRoutePlanner.Outcome in
                var request = base
                request.stationAliases = try loadJourneyStationAliases(for: input, package: package)
                let context = try loadJourneyAdmissionContext(rideDate: day, package: package)
                try Task.checkCancellation()
                return try TripRoutePlanner.plan(package: package, request: request, rideDate: day, admissionContext: context)
            }
            let outcome = await withTaskCancellationHandler {
                (try? await worker.value) ?? .noRoute
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, codes == input else { return }
            checked = JourneyEditorView.PlannedSection(
                key: from + "→" + to, fromName: title(from), toName: title(to), outcome: outcome,
                proven: [], proofFailure: nil, removedByDate: false)
            await model.validateDates(&checked, rideDate: day, endpoints: (from, to))
        }
        guard !Task.isCancelled, codes == input else { return }
        let found = checked.candidates.sorted { lhs, rhs in
            let first = model.matchesService(lhs)
            if first != model.matchesService(rhs) { return first }
            let left = hints.intersection(lhs.choice.lineIDs).count
            let right = hints.intersection(rhs.choice.lineIDs).count
            return left == right ? lhs.distanceKm < rhs.distanceKm : left > right
        }
        if case .connectedUnresolved(let limited) = checked.outcome {
            connectionMessage = limited ? "ios.newTrip.connectedLimit" : "ios.newTrip.connectedUnresolved"
        }
        searchLimited = checked.outcome.needsMoreStops || found.contains(where: \.searchLimited)
        if searchLimited { allowOtherStations = true }
        routes = found
        available = Set(found.filter { route in
            guard route.choice.stations.first?.code == from, route.choice.stations.last?.code == to else { return false }
            let middle = route.choice.stations.dropFirst().dropLast().map(\.code)
            return accepts(middle)
        }.map(\.id))
        suggestedStations = Set(found.filter { available.contains($0.id) }.flatMap {
            $0.choice.stations.dropFirst().dropLast().map(\.code)
        })
        loaded = true
    }

    private func accepts(_ middle: [String]) -> Bool {
        guard ready else { return false }
        var proposed = codes
        proposed.insert(contentsOf: middle, at: index + 1)
        return model.orderAllowed(proposed, paths: routes.map { $0.choice.stations.map(\.code) })
    }

    private func allowedStation(_ station: CatalogStation) -> Bool {
        let code = station.key.sourceCode
        guard allowOtherStations || suggestedStations.isEmpty || suggestedStations.contains(code) else { return false }
        return accepts([code])
    }

    private func insert(_ station: CatalogStation, id: String?, line: CatalogLine?) {
        guard allowedStation(station) else { conflict = true; return }
        let outside = !suggestedStations.contains(station.key.sourceCode)
            || line.map { !candidateLineIDs.isEmpty && !candidateLineIDs.contains($0.id) } == true
        if insertion.recorded {
            if let preview = insertion.preview { model.installStops(preview) }
            var stops = model.draft.stops
            stops.insert(model.endpointStop(station, stationID: id, stopType: "passenger_stop",
                                            ridden: stops[index].rideSegment), at: index + 1)
            model.replaceVisits(stops)
        } else {
            let via = model.routeVia(station, stationID: id, passengerCall: true,
                                     candidates: routes, line: line, at: index)
            model.vias.insert(via, at: index)
        }
        if allowOtherStations && !suggestedStations.isEmpty && outside {
            model.stationFillMessage = "outsideRoute"
        }
        model.insertion = nil
    }

    private func apply(_ route: TripRoutePlanner.Corridor) {
        guard model.requiredInput == nil, available.contains(route.id), ready else { conflict = true; return }
        if insertion.recorded {
            guard let proposal = LocalJourneyAutofill.proposal(train: insertion.preview ?? model.draft,
                    choice: route.choice, span: index...(index + 1)) else { conflict = true; return }
            if insertion.preview != nil { model.installStops(proposal.train) }
            else { model.draft = proposal.train }
            model.draft.routeConfirmation = nil
            model.stationOrderEvidence = model.draft.stops.compactMap(\.n02StationCode)
        } else {
            guard model.sections.indices.contains(index),
                  model.sections[index].candidates.contains(where: { $0.id == route.id }) else {
                conflict = true
                return
            }
            model.choose(route.id, inSection: index)
            if let corridor = model.selectedCorridor, let result = model.corridorDraft(for: corridor) {
                guard model.corridorConflicts(corridor).isEmpty else { conflict = true; return }
                if model.vias.isEmpty {
                    model.installStops(result)
                } else {
                    // Only expand the requested interval. Keep the other
                    // waypoints, endpoints and the joined physical route.
                    var boundaries = [0]
                    for section in model.sections {
                        guard let choice = section.candidates.first(where: { $0.id == model.choice(for: section) }),
                              let last = boundaries.last else { conflict = true; return }
                        boundaries.append(last + choice.choice.stations.count - 1)
                    }
                    guard boundaries.indices.contains(index + 1), boundaries.last == result.stops.count - 1
                    else { conflict = true; return }
                    let portion = boundaries[index]...boundaries[index + 1]
                    let kept = Set(boundaries)
                    var scoped = result
                    scoped.stops = result.stops.enumerated().compactMap { position, stop in
                        if portion.contains(position) || kept.contains(position) { return stop }
                        return RailwayRouteEditing.isUntouchedGenerated(stop) ? nil : stop
                    }
                    if scoped.stops.count != result.stops.count {
                        scoped.routeSections = nil
                        scoped.routeConfirmation = nil
                    }
                    model.installStops(scoped)
                }
            } else if model.pendingSections.isEmpty { conflict = true; return }
        }
        compareRoutes?(nil)
        model.insertion = nil
    }
}
