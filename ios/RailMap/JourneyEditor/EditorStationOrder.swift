import RailCore
import RailPresentation
import SwiftUI

extension TripDraftModel {
    struct Insertion: Hashable {
        var after: Int
        var recorded: Bool
        // A disclosure preview becomes editable only if the user actually
        // inserts a station. Going back leaves the current plan untouched.
        var preview: Train? = nil
        private let id = UUID()
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    var orderedWaypoints: [String] {
        [origin?.key.sourceCode].compactMap { $0 } + vias.map(\.station.key.sourceCode)
            + [destination?.key.sourceCode].compactMap { $0 }
    }

    // A shared pair of stations can be served by several tracks. Keep
    // whichever side of this visit the matching routes agree on.
    func routeVia(_ station: CatalogStation, stationID: String?, passengerCall: Bool,
                  candidates: [TripRoutePlanner.Corridor], line: CatalogLine? = nil, at index: Int) -> ViaStop {
        let code = station.key.sourceCode
        var via = ViaStop(station: station, stationID: stationID, passengerCall: passengerCall)
        var incoming = Set<String?>(), outgoing = Set<String?>()
        for corridor in candidates {
            let choice = corridor.choice
            for i in choice.stations.indices.dropFirst().dropLast() where choice.stations[i].code == code {
                let sections = choice.routeSections
                let single = choice.lineIDs.count == 1 ? choice.lineIDs.first : nil
                let before = sections.indices.contains(i - 1) && sections[i - 1].toN02StationCode == code
                    ? sections[i - 1].lineIDs?.last : single
                let after = sections.indices.contains(i) && sections[i].fromN02StationCode == code
                    ? sections[i].lineIDs?.first : single
                if let line, before != line.id && after != line.id { continue }
                incoming.insert(before)
                outgoing.insert(after)
            }
        }
        if incoming.count == 1 { via.incomingLineID = incoming.first ?? nil }
        if outgoing.count == 1 { via.outgoingLineID = outgoing.first ?? nil }
        if incoming.isEmpty, let line, let row = orderLines[line.id] {
            let codes = Set(row.stations.map { $0.id })
            let stops = orderedWaypoints
            if stops.indices.contains(index + 1), codes.contains(stops[index]), codes.contains(stops[index + 1]) {
                via.incomingLineID = line.id
                via.outgoingLineID = line.id
            }
        }
        return via
    }

    func orderAllowed(_ input: [String], paths: [[String]] = []) -> Bool {
        guard input.count > 1 else { return true }
        let codes = input.map { sectionAliases[$0] ?? $0 }
        if zip(codes, codes.dropFirst()).contains(where: { $0 == $1 }) { return false }
        var witnesses = paths
        if let exact = serviceGuidance.exact, serviceGuidance.key == guidanceKey {
            witnesses.append(exact.stops.map(\.sourceCode))
        }
        if let timetableTrain { witnesses.append(timetableTrain.stops.compactMap(\.n02StationCode)) }
        if let corridor = selectedCorridor { witnesses.append(corridor.choice.stations.map(\.code)) }
        if let stationOrderEvidence, showsRecordRoute { witnesses.append(stationOrderEvidence) }
        let unique = Set(input)
        let relevant = witnesses.filter { unique.isSubset(of: Set($0)) }
        if !relevant.isEmpty { return relevant.contains { StationTraversal.contains(input, in: $0) } }
        guard let catalog, package != nil else { return Set(codes).count == codes.count }
        let ids = Set(catalog.memberships(stationKey: StationKey(regionCode: region.code, sourceCode: input[0])).map(\.lineID))
        let lines = ids.compactMap { orderLines[$0] }.filter { line in
            unique.isSubset(of: Set(line.stations.map(\.id)))
        }
        if !lines.isEmpty { return lines.contains { StationTraversal.permits(input, on: $0) } }
        // A branch has no single station order. The dated section join checks
        // physical connections; do not infer a reversal from station numbers.
        return Set(codes).count == codes.count
    }

    func moveVias(_ indices: IndexSet, to target: Int) {
        var changed = vias
        changed.move(fromOffsets: indices, toOffset: target)
        let codes = [origin?.key.sourceCode] + changed.map { Optional($0.station.key.sourceCode) }
            + [destination?.key.sourceCode]
        guard orderAllowed(codes.compactMap { $0 }) else { stationFillMessage = "invalidOrder"; return }
        stationFillMessage = nil
        vias = changed
    }

    func moveCalls(_ indices: IndexSet, to target: Int) {
        var changed = draft.stops
        guard changed.count > 2, indices.allSatisfy(changed.indices.contains) else { return }
        changed.move(fromOffsets: indices, toOffset: target)
        let codes = changed.compactMap(\.n02StationCode)
        guard changed.first?.n02StationCode == draft.stops.first?.n02StationCode,
              changed.last?.n02StationCode == draft.stops.last?.n02StationCode,
              codes.count == changed.count, orderAllowed(codes) else {
            stationFillMessage = "invalidOrder"
            return
        }
        replaceVisits(changed)
    }

    func replaceVisits(_ stops: [Stop]) {
        guard stops.count >= 2 else { return }
        var changed = stops
        for i in changed.indices {
            if i == 0 { changed[i].stopType = "origin" }
            else if i == changed.count - 1 { changed[i].stopType = "destination" }
            else if ["origin", "destination"].contains(changed[i].stopType) { changed[i].stopType = "passenger_stop" }
        }
        draft.stops = changed
        draft.origin = changed[0].name
        draft.destination = changed[changed.count - 1].name
        draft.routeSections = nil
        draft.routeConfirmation = nil
        stationFillMessage = nil
    }

    var invalidNewOrder: Bool {
        guard isNewTrip, origin != nil, destination != nil, timetableTrain == nil else { return false }
        let codes = showsRecordRoute ? draft.stops.compactMap(\.n02StationCode) : orderedWaypoints
        guard codes.count > 2 else { return codes.count == 2 && codes.first == codes.last }
        if showsRecordRoute && codes == stationOrderEvidence { return false }
        return !orderAllowed(codes)
    }
}

struct InsertStationButton: View {
    @Environment(AppLocalization.self) private var localization
    let model: TripDraftModel
    let after: Int
    let recorded: Bool

    var body: some View {
        Button {
            RailTrace.mark("Button")
            model.insertion = .init(after: after, recorded: recorded)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "plus.circle").font(.body.weight(.medium))
                Text(localization.text("ios.newTrip.insertStation")).font(.subheadline)
            }
            .frame(maxWidth: .infinity, minHeight: RailSize.touch, alignment: .leading)
            .contentShape(.rect)
        }
        .jtmBorderlessAction()
        .accessibilityIdentifier(recorded ? "newTripInsertCall-\(after)"
                                  : (after == model.vias.count ? "newTripAddVia" : "newTripInsertVia-\(after)"))
    }
}
