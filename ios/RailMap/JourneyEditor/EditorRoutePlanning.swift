import RailApplication
import RailCore
import RailPresentation
import SwiftUI

extension JourneyEditorView {
    enum HistoricalNotice { case info, warning }

    static func historicalNotice(for section: PlannedSection, choice: String?) -> HistoricalNotice? {
        if let id = choice, section.historical.contains(id) { return .info }
        if section.historicalProbe == .historicalOnly { return .info }
        switch section.outcome {
        case .noRoute, .disconnected:
            return section.historicalProbe == PlannedSection.HistoricalProbe.none ? .warning : nil
        default: return nil
        }
    }

    /// The first failed section sets the trip's outcome (`rejoin`). When that
    /// section shows a historical notice, the red noRoute/disconnected error
    /// would contradict it ("closed line") or repeat it ("no line on this
    /// date"), so only the notice is shown.
    static func routeErrorCoveredByNotice(
        _ sections: [PlannedSection], choice: (PlannedSection) -> String?
    ) -> Bool {
        guard let failed = sections.first(where: {
            if case .corridors = $0.outcome { return false }
            return true
        }) else { return false }
        switch failed.outcome {
        case .noRoute, .disconnected: return historicalNotice(for: failed, choice: choice(failed)) != nil
        default: return false
        }
    }

    // MARK: - sections

    /// One station-to-station stretch of the trip, planned on its own.
    struct PlannedSection: Equatable {
        var key: String
        var fromName: String
        var toName: String
        var outcome: TripRoutePlanner.Outcome
        /// Corridors the dated network proved, by id.
        var proven: Set<String>
        var proofFailure: String?
        var removedByDate: Bool
        /// Corridors that resolve only on the ride date (a line closed since).
        var historical: Set<String> = []
        /// For a section the planner could not connect: what the dated network says.
        var historicalProbe: HistoricalProbe?

        enum HistoricalProbe: Equatable {
            case historicalOnly
            case current
            case none

            static func classify(dated: Bool, current: Bool) -> Self {
                guard dated else { return .none }
                return current ? .current : .historicalOnly
            }
        }

        var candidates: [TripRoutePlanner.Corridor] {
            if case .corridors(let corridors) = outcome { return corridors }
            return []
        }
    }
}

/// Planning the trip section by section, checking it against the dated
/// network, and joining the reader's choices into one route.
extension TripDraftModel {
    /// A section's cache key: everything its plan depends on, nothing else.
    func sectionKey(_ request: TripRoutePlanner.Request, rideDate: String) -> String {
        [request.originCode, request.destinationCode, request.originLineID ?? "", request.destinationLineID ?? "",
         request.trainType ?? "", request.serviceName, request.operatorName ?? "", rideDate,
         request.allowUnverifiedConnections ? "1" : "0"].joined(separator: "\u{1f}")
    }

    /// Sections the reader still has to choose.
    var pendingSections: [Int] {
        sections.indices.filter { sections[$0].candidates.count > 1 && choice(for: sections[$0]) == nil }
    }

    /// A choice is kept by the section's shape (its ends and lines), so a new
    /// date, company or "Continue anyway" keeps it while it is still offered.
    func choiceKey(_ section: PlannedSection) -> String {
        section.key.split(separator: "\u{1f}", omittingEmptySubsequences: false).prefix(4).joined(separator: "\u{1f}")
    }

    func choice(for section: PlannedSection) -> String? {
        if let id = sectionChoices[choiceKey(section)] {
            return section.candidates.contains(where: { $0.id == id }) ? id : nil
        }
        let proven = section.candidates.filter { section.proven.contains($0.id) }
        let matching = proven.filter { matchesService($0) }
        if matching.count == 1 { return matching[0].id }
        if isNewTrip, section.candidates.count > 1 {
            // Avoid inventing a full itinerary by choosing the first option
            // independently at each junction. A sole proven direct line is
            // the default unless several service patterns disagree.
            let direct = proven.filter { Set($0.choice.lineIDs).count == 1 }
            if matching.isEmpty, direct.count == 1 { return direct[0].id }
            return nil
        }
        if region == .jp, proven.count > 1, typeChosen {
            let appropriate = proven.filter { candidate in
                let lines = candidate.choice.lineIDs.map { databaseLineName(for: $0) ?? $0 }
                return lines.contains { $0.contains("新幹線") } == (serviceClass == "highSpeed")
            }
            if appropriate.count == 1 { return appropriate[0].id }
        }
        if region == .jp, proven.count > 1 {
            let classes = Set(proven.map { $0.choice.lineIDs.contains { $0.contains("新幹線") } })
            if classes.count > 1 { return nil }
        }
        // Planner order already accounts for the requested endpoints, line
        // constraints and service. Never infer an unproven alternative.
        return section.candidates.first { section.proven.contains($0.id) }?.id
            ?? (section.candidates.count == 1 ? section.candidates.first?.id : nil)
    }

    func planRoute() async {
        // Typing a number or nudging a time changes the identity on every
        // keystroke. Wait for the input to settle before solving; a newer
        // identity cancels this task during the wait.
        if routeEdited, origin != nil, destination != nil {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
        }
        let generation = draftGeneration
        let identity = routeIdentity
        plannedIdentity = ""
        autofillFailed = false
        guard routeEdited, let origin, let destination, let package else {
            searching = false
            sections = []
            outcome = nil
            selectedCorridorID = nil
            return
        }
        let rideDate = dayString(departure)
        let viaCodes = vias.map(\.station.key.sourceCode)
        let operatorName = companyName.isEmpty || !companyOptions.contains(companyName)
            ? nil : (packageOperatorByDisplayName[companyName] ?? companyName)
        let base = TripRoutePlanner.Request(
            originCode: origin.key.sourceCode, destinationCode: destination.key.sourceCode,
            trainType: trainType, serviceName: resolvedTrainNumber, operatorName: operatorName,
            originLineID: originLine?.id, destinationLineID: destinationLine?.id,
            allowUnverifiedConnections: allowUnverifiedConnections, localSearch: isNewTrip)
        var requests = TripRoutePlanner.sectionRequests(base, viaCodes: viaCodes)
        if requests.count == vias.count + 1 {
            for (index, via) in vias.enumerated() {
                requests[index].destinationLineID = via.incomingLineID
                requests[index + 1].originLineID = via.outgoingLineID
            }
        }
        let keys = requests.map { sectionKey($0, rideDate: rideDate) }
        let wholeKey = viaCodes.isEmpty ? nil : "whole\u{1e}" + sectionKey(base, rideDate: rideDate)
            + "\u{1e}" + viaCodes.joined(separator: ",")
        let missing = zip(requests, keys).filter { sectionCache[$0.1] == nil }
        // Adding a via should narrow work, never restart an over-budget search.
        // Reuse the original endpoint proof when it was already planned.
        if let wholeKey, let original = sectionCache[sectionKey(base, rideDate: rideDate)] {
            wholeTripCache[wholeKey] = original.candidates
        }
        let needsWhole = !isNewTrip && (wholeKey.map { wholeTripCache[$0] == nil } ?? false)
        let canProbeWhole = viaCodes.count <= 2 && keys.allSatisfy { key in
            guard let known = sectionCache[key] else { return true }
            return !known.candidates.isEmpty && !known.candidates.contains(where: \.searchLimited)
        }
        let names = Dictionary(
            ([origin, destination] + vias.map(\.station)).map { ($0.key.sourceCode, $0.name) },
            uniquingKeysWith: { first, _ in first })
        searching = !missing.isEmpty || needsWhole
        if !missing.isEmpty || needsWhole {
            let codes = [base.originCode, base.destinationCode] + viaCodes
            let worker = Task.detached(priority: .userInitiated) { () throws -> ([(String, TripRoutePlanner.Outcome)], [TripRoutePlanner.Corridor]?, [String: String]) in
                let aliases = try loadJourneyStationAliases(for: codes, package: package)
                let context = try loadJourneyAdmissionContext(rideDate: rideDate, package: package)
                var solved: [(String, TripRoutePlanner.Outcome)] = []
                for (request, key) in missing {
                    try Task.checkCancellation()
                    var request = request
                    request.stationAliases = aliases
                    let outcome = try TripRoutePlanner.plan(
                        package: package, request: request, rideDate: rideDate, admissionContext: context)
                    solved.append((key, outcome))
                }
                var whole: [TripRoutePlanner.Corridor]?
                try Task.checkCancellation()
                let complete = solved.allSatisfy { _, outcome in
                    guard case .corridors(let rows) = outcome else { return false }
                    return !rows.isEmpty && !rows.contains(where: \.searchLimited)
                }
                if needsWhole { whole = [] }
                if needsWhole && canProbeWhole && complete {
                    var request = base
                    request.stationAliases = aliases
                    if case .corridors(let corridors) = try TripRoutePlanner.plan(
                        package: package, request: request, rideDate: rideDate, admissionContext: context) {
                        whole = corridors
                    } else {
                        whole = []
                    }
                }
                return (solved, whole, aliases)
            }
            let result: ([(String, TripRoutePlanner.Outcome)], [TripRoutePlanner.Corridor]?, [String: String])
            do {
                result = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, identity == routeIdentity, generation == draftGeneration else { return }
                searching = false
                routeProofFailure = error.localizedDescription
                // The previous route is not this trip's any more.
                sections = []
                outcome = nil
                selectedCorridorID = nil
                return
            }
            guard !Task.isCancelled, generation == draftGeneration else { return }
            for (key, outcome) in result.0 {
                let request = zip(requests, keys).first { $0.1 == key }?.0
                var section = PlannedSection(
                    key: key,
                    fromName: request.flatMap { names[$0.originCode] } ?? "",
                    toName: request.flatMap { names[$0.destinationCode] } ?? "",
                    outcome: outcome, proven: [], proofFailure: nil, removedByDate: false)
                await validateDates(
                    &section, rideDate: rideDate,
                    endpoints: request.map { ($0.originCode, $0.destinationCode) })
                guard !Task.isCancelled, generation == draftGeneration else { return }
                sectionCache[key] = section
            }
            if let wholeKey, let whole = result.1 { wholeTripCache[wholeKey] = whole }
            sectionAliases.merge(result.2) { current, _ in current }
            // Each section result is kept for this session; the cache only
            // grows with the stations the reader actually tried.
            if sectionCache.count > 64 { sectionCache = sectionCache.filter { keys.contains($0.key) } }
        }
        guard !Task.isCancelled, identity == routeIdentity, generation == draftGeneration else { return }
        // A path through another of the trip's stops is not a real choice.
        let waypoints = [base.originCode] + viaCodes + [base.destinationCode]
        sections = keys.compactMap { key -> PlannedSection? in
            guard var section = sectionCache[key] else { return nil }
            if case .corridors(let corridors) = section.outcome {
                let plausible = TripRoutePlanner.plausible(
                    corridors, waypoints: waypoints, stationAliases: sectionAliases)
                if isNewTrip, plausible.isEmpty, !section.proven.isEmpty {
                    section.outcome = .connectedUnresolved(limitReached: false)
                    return section
                }
                section.outcome = .corridors(plausible.map { candidate in
                        var resolved = candidate
                        // Station picker qualifiers may include operator text. Route
                        // constraints need the database name for this exact line ID.
                        let ids = candidate.choice.lineIDs
                        let names = ids.enumerated().compactMap { index, id -> String? in
                            if let name = databaseLineName(for: id), !name.isEmpty { return name }
                            guard candidate.lineNames.count == ids.count else { return nil }
                            return candidate.lineNames[index]
                        }
                        if !names.isEmpty, names.count == ids.count {
                            resolved.lineNames = names
                            resolved.choice.lineNames = names
                        }
                        return resolved
                    })
            }
            return section
        }
        wholeTrip = wholeKey.flatMap { wholeTripCache[$0] } ?? []
        // Stay on the section the reader is looking at while it still exists.
        if let key = activeSectionKey, let kept = sections.firstIndex(where: { choiceKey($0) == key }),
           !isNewTrip || pendingSections.contains(kept) || sections[kept].outcome.needsMoreStops {
            activeSection = kept
        } else {
            activeSection = sections.firstIndex(where: { $0.outcome.needsMoreStops })
                ?? pendingSections.first ?? sections.firstIndex(where: { $0.candidates.isEmpty }) ?? 0
        }
        activeSectionKey = sections.indices.contains(activeSection) ? choiceKey(sections[activeSection]) : nil
        searching = false
        plannedIdentity = identity
        rejoin()
        // Frame the route once per set of stations; a time or train edit
        // replans without moving a camera the reader may have panned.
        if routeFitIdentity != endpointIdentity {
            routeFitIdentity = endpointIdentity
            mapFitRevision += 1
        }
    }

    /// Validates candidate corridors directly against the bundled `TRPK v2.2`
    /// pack via `PackTripSolver` (~5 ms per candidate), completely replacing
    /// the legacy JSON `RouteGraph` / `EdgeIndexCache` validation path.
    func validateDates(
        _ section: inout PlannedSection, rideDate: String, endpoints: (from: String, to: String)?
    ) async {
        let country = region.code
        guard RailPackStore.shared.entry(for: country) != nil else { return }
        var corridors: [TripRoutePlanner.Corridor] = []
        var unconnected = false
        switch section.outcome {
        case .noRoute, .disconnected:
            unconnected = true
        case .corridors(let found) where !found.isEmpty:
            corridors = found
        default:
            return
        }
        if unconnected {
            if region == .jp && serviceClass == "highSpeed" { return }
            guard RailPackStore.shared.hasHistoricalEras(country: country) else { return }
            await probeHistorical(&section, rideDate: rideDate, endpoints: endpoints)
            return
        }
        let candidates = corridors.compactMap { corridor in
            candidateTrain(for: corridor).map { TripRouteValidation.Candidate(id: corridor.id, train: $0) }
        }
        let strict = region == .jp && serviceClass == "highSpeed"
        guard !candidates.isEmpty else {
            if strict { section.outcome = .connectedUnresolved(limitReached: false) }
            return
        }
        do {
            let validation = try await TripRouteValidation.validate(candidates: candidates) { trains in
                await Task.detached(priority: .userInitiated) {
                    RailPackStore.shared.routeAvailabilities(trains, country: country).map {
                        TripRouteValidation.Availability(
                            datedResolved: $0.datedResolved, undatedResolved: $0.undatedResolved)
                    }
                }.value
            }
            section.proven = validation.unprovenReason == nil ? validation.physicallyResolvedIDs : []
            section.historical = validation.historicalOnlyIDs
            section.proofFailure = validation.unprovenReason
            let kept = corridors.filter { validation.retainedIDs.contains($0.id) }
            section.removedByDate = kept.count < corridors.count
            // Offer connected alternatives by default. An explicit unverified
            // connection request still permits pending records.
            let offered = !strict && (section.proven.isEmpty || allowUnverifiedConnections)
                ? kept : kept.filter { section.proven.contains($0.id) }
            section.outcome = strict && offered.isEmpty && !kept.isEmpty
                ? .connectedUnresolved(limitReached: false) : .corridors(offered)
        } catch {
            section.proven = []
            if strict { section.outcome = .connectedUnresolved(limitReached: false) }
            section.historical = []
            section.proofFailure = strict ? nil : "Route proof is unavailable, so these records stay savable and unproven."
        }
    }

    /// Asks the pack's `PackTripSolver` whether an unconnected station pair was
    /// joined by a since-closed historical era line on `rideDate`.
    func probeHistorical(
        _ section: inout PlannedSection, rideDate: String, endpoints: (from: String, to: String)?
    ) async {
        guard let endpoints, !section.fromName.isEmpty, !section.toName.isEmpty else { return }
        // An unrestricted endpoint search can find an alternate path even
        // before a selected junction opened. Keep the dated warning in that
        // case, independently of what the current endpoint graph resolves.
        if case .disconnected(let changes) = section.outcome {
            let registry = TripConnectivity.Junctions.bundled(region: region.code)
            if changes.contains(where: { change in
                registry.join(change.fromLineID, change.toLineID, at: change.stationCode, on: nil) != nil &&
                registry.join(change.fromLineID, change.toLineID, at: change.stationCode, on: rideDate) == nil
            }) {
                section.historicalProbe = PlannedSection.HistoricalProbe.none
                return
            }
        }
        let probeKey = [endpoints.from, endpoints.to, rideDate, trainNumber, trainType].joined(separator: "\u{1e}")
        if let cached = historicalProbeCache[probeKey] {
            section.historicalProbe = cached
            return
        }
        var scaffold = Train(id: draft.id, number: resolvedTrainNumber, origin: section.fromName, destination: section.toName, stops: [
            Stop(name: section.fromName, n02StationCode: endpoints.from, stopType: "origin", rideSegment: true),
            Stop(name: section.toName, n02StationCode: endpoints.to, stopType: "destination", rideSegment: true),
        ])
        scaffold.region = region.code
        scaffold.trainType = trainType
        scaffold.date = rideDate
        scaffold.routeConfirmation = .confirmed
        let country = region.code
        // A path through the current graph may use other lines entirely.
        // It cannot override the selected lines' transfer requirement.
        let availability = await Task.detached(priority: .userInitiated) {
            RailPackStore.shared.routeAvailabilities([scaffold], country: country).first
        }.value
        guard !Task.isCancelled, let availability else { return }
        let probe = PlannedSection.HistoricalProbe.classify(
            dated: availability.datedResolved, current: availability.undatedResolved)
        historicalProbeCache[probeKey] = probe
        section.historicalProbe = probe
    }

    /// A two-stop trip along one section's corridor, for date validation.
    func candidateTrain(for corridor: TripRoutePlanner.Corridor) -> Train? {
        guard let first = corridor.choice.stations.first, let last = corridor.choice.stations.last else { return nil }
        var scaffold = Train(id: draft.id, number: resolvedTrainNumber, origin: first.name, destination: last.name, stops: [
            Stop(name: first.name, n02StationCode: first.code, stopType: "origin", rideSegment: true),
            Stop(name: last.name, n02StationCode: last.code, stopType: "destination", rideSegment: true),
        ])
        scaffold.region = region.code
        scaffold.trainType = trainType
        scaffold.date = dayString(departure)
        guard let proposed = LocalJourneyAutofill.proposal(train: scaffold, choice: corridor.choice)?.train else {
            return nil
        }
        return RailPackStore.shared.sanitizedForPack(proposed, country: region.code)
    }

    /// Joins the chosen corridor of every section into the trip's route.
    /// Cheap: changing one section's choice never re-plans the others.
    func rejoin() {
        corridorsRemovedByDate = sections.contains(where: \.removedByDate)
        routeProofFailure = sections.compactMap(\.proofFailure).first
        if let failed = sections.first(where: { if case .corridors = $0.outcome { return false }; return true }) {
            outcome = failed.outcome
            selectedCorridorID = nil
            return
        }
        if sections.contains(where: \.candidates.isEmpty) {
            outcome = .corridors([])
            selectedCorridorID = nil
            return
        }
        let chosen = sections.compactMap { section in
            section.candidates.first { $0.id == choice(for: section) }
        }
        guard chosen.count == sections.count else {
            outcome = nil
            selectedCorridorID = nil
            return
        }
        let selected = zip(sections, chosen).map { section, corridor in
            var result = corridor
            let automatic = sectionChoices[choiceKey(section)] != corridor.id
            for i in result.choice.routeSections.indices {
                result.choice.routeSections[i].sectionCodesOrigin = automatic ? .packageInference : nil
            }
            return result
        }
        let joined = TripRoutePlanner.joining(
            selected, wholeTrip: wholeTrip, allowUnverifiedConnections: allowUnverifiedConnections,
            stationAliases: sectionAliases, region: package?.country, rideDate: dayString(departure)) { self.databaseLineName(for: $0) }
        outcome = joined
        if case .corridors(let route) = joined, let corridor = route.first {
            physicallyResolvedCorridorIDs = zip(sections, chosen).allSatisfy({ $0.proven.contains($1.id) })
                ? [corridor.id] : []
            selectedCorridorID = corridor.id
        } else {
            selectedCorridorID = nil
        }
    }

    func resetChoice(inSection index: Int) {
        guard sections.indices.contains(index) else { return }
        sectionChoices.removeValue(forKey: choiceKey(sections[index]))
        rejoin()
    }

    func choose(_ corridorID: String, inSection index: Int) {
        guard sections.indices.contains(index) else { return }
        sectionChoices[choiceKey(sections[index])] = corridorID
        // Move on to the next section that still needs a choice.
        activeSection = pendingSections.first ?? sections.firstIndex(where: { $0.candidates.isEmpty }) ?? index
        activeSectionKey = choiceKey(sections[activeSection])
        rejoin()
    }
}
