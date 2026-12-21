import RailApplication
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

    /// Indices include both endpoints, for planned waypoints and saved visits.
    enum StationEdit: Hashable {
        case insert(Int)
        case replace(Int)

        func applying<T>(_ value: T, to values: [T]) -> [T]? {
            var result = values
            switch self {
            case .insert(let i):
                guard (0...values.count).contains(i) else { return nil }
                result.insert(value, at: i)
            case .replace(let i):
                guard values.indices.contains(i) else { return nil }
                result[i] = value
            }
            return result
        }
    }

    func allows(_ edit: StationEdit, station: CatalogStation) -> Bool {
        let codes = showsRecordRoute ? draft.stops.map { $0.n02StationCode } : orderedWaypoints.map(Optional.some)
        guard let changed = edit.applying(Optional(station.key.sourceCode), to: codes) else { return false }
        // Imported stops can lack codes. They are not the same station.
        if changed.contains(nil) {
            return !zip(changed, changed.dropFirst()).contains { $0 != nil && $0 == $1 }
        }
        return orderAllowed(changed.compactMap { $0 })
    }

    func selectStation(_ station: CatalogStation, id: String?, for edit: StationEdit) {
        guard allows(edit, station: station) else { return }
        if showsRecordRoute {
            switch edit {
            case .replace(let i):
                var stop = draft.stops[i]
                RegistryStationSelection.fill(&stop, regionCode: region.code, sourceCode: station.key.sourceCode,
                                              catalogName: station.name, stationID: id)
                stop.routeEditing?.generatedBy = nil
                updateVisit(stop, at: i)
            case .insert(let i):
                let stop = endpointStop(station, stationID: id, stopType: "passenger_stop",
                                        ridden: draft.stops[max(0, i - 1)].rideSegment)
                changeVisits(at: i, inserting: stop)
            }
        } else {
            guard origin != nil, destination != nil else { return }
            switch edit {
            case .replace(let i):
                guard vias.indices.contains(i - 1) else { return }
                vias[i - 1] = ViaStop(station: station, stationID: id, passengerCall: vias[i - 1].passengerCall)
            case .insert(let i):
                guard (0...vias.count).contains(i - 1) else { return }
                vias.insert(ViaStop(station: station, stationID: id, passengerCall: true), at: i - 1)
            }
        }
        stationEdit = nil
    }

    func updateVisit(_ stop: Stop, at index: Int) {
        guard showsRecordRoute, draft.stops.indices.contains(index) else { return }
        var stops = draft.stops
        stops[index] = stop
        replaceVisits(stops)
        stationOrderEvidence = nil
        if index == 0 || index == stops.count - 1 {
            if index == 0 { originLine = nil; markStationTouched(.origin) }
            if index == stops.count - 1 { destinationLine = nil; markStationTouched(.destination) }
            if let catalog { seedStations(from: catalog) }
        }
    }

    func removeStation(at index: Int) {
        if showsRecordRoute {
            changeVisits(at: index, inserting: nil)
        } else if vias.indices.contains(index - 1) {
            clearTimetable()
            vias.remove(at: index - 1)
        }
    }

    private func changeVisits(at index: Int, inserting stop: Stop?) {
        let count = draft.stops.count
        guard count >= 2, (0...count).contains(index),
              stop != nil || (count > 2 && index < count) else { return }
        let first = index == 0
        let last = index == (stop == nil ? count - 1 : count)
        var record = draft
        // Commit pending clocks to their original visits before moving an endpoint.
        if first || last {
            applyHeader(to: &record)
            applyActualTimes(to: &record)
        }
        if let stop { record.stops.insert(stop, at: index) }
        else { record.stops.remove(at: index) }
        if first || last { draft = record }
        replaceVisits(record.stops)
        stationOrderEvidence = nil
        guard first || last else { return }
        if first { originLine = nil; markStationTouched(.origin) }
        if last { destinationLine = nil; markStationTouched(.destination) }
        let clock: Field = first ? .departure : .arrival
        touched.remove(clock)
        filledBy[clock] = nil
        installStops(draft)
        stationOrderEvidence = nil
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

struct StationEditMenu: View {
    @Environment(AppLocalization.self) private var localization
    let model: TripDraftModel
    let index: Int

    var body: some View {
        Menu {
            Button(localization.text("ios.editor.chooseStation"), systemImage: "arrow.triangle.2.circlepath") {
                model.stationEdit = .replace(index)
            }
            Button(localization.text("ios.newTrip.beforeStation"), systemImage: "arrow.up") {
                model.stationEdit = .insert(index)
            }
            Button(localization.text("ios.newTrip.afterStation"), systemImage: "arrow.down") {
                model.stationEdit = .insert(index + 1)
            }
            if model.showsRecordRoute {
                Button(localization.text("ios.newTrip.removeStation"), systemImage: "trash", role: .destructive) {
                    model.removeStation(at: index)
                }
                .disabled(model.draft.stops.count <= 2)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(width: RailSize.touch, height: RailSize.touch)
                .contentShape(.rect)
        }
        .jtmBorderlessAction()
        .accessibilityLabel(localization.text("ios.newTrip.stationActions"))
        .accessibilityIdentifier("stationActions-\(index)")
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

enum EditorMapSelection {
    case station(StationCard)
    case pin(UUID, String)

    var name: String {
        switch self {
        case .station(let card): card.displayName
        case .pin(_, let name): name
        }
    }
}

/// Resolve taps against the current draft, never by localized station name.
struct EditorMapActions: ViewModifier {
    @Environment(AppLocalization.self) private var localization
    @Binding var selection: EditorMapSelection?
    let model: TripDraftModel
    let blocked: Bool
    let returnToRoute: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            selection?.name ?? "",
            isPresented: Binding(get: { selection != nil && !blocked }, set: { if !$0 { selection = nil } }),
            titleVisibility: .visible, presenting: selection
        ) { target in
            switch target {
            case .station(let card):
                if card.region == model.region, let code = card.stationCode,
                   let station = model.catalog?.station(StationKey(regionCode: model.region.code, sourceCode: code)) {
                    role(station, .origin, "from", "newTripMapFrom")
                    role(station, .via, "mapVia", "newTripMapAddVia")
                    role(station, .destination, "to", "newTripMapTo")
                }
            case .pin(let id, _):
                Button(localization.text("ios.newTrip.mapRemove"), role: .destructive) {
                    returnToRoute()
                    model.removeDraftPin(id)
                }
                .accessibilityIdentifier("newTripMapRemove")
            }
            Button(localization.text("ios.cancel", fallback: "Cancel"), role: .cancel) {}
        }
    }

    private func role(_ station: CatalogStation, _ field: TripDraftModel.StationField,
                      _ key: String, _ identifier: String) -> some View {
        Button(localization.text("ios.newTrip." + key)) {
            returnToRoute()
            model.pick(station, line: nil, stationID: nil, for: field, generation: model.draftGeneration)
        }
        .accessibilityIdentifier(identifier)
    }
}

extension TripDraftModel {
    func removeDraftPin(_ id: UUID) {
        guard isNewTrip else { return }
        if id == originPinID || id == destinationPinID {
            clearTimetable()
            if id == originPinID {
                markStationTouched(.origin)
                origin = nil
                originLine = nil
                originStationID = nil
            } else {
                markStationTouched(.destination)
                destination = nil
                destinationLine = nil
                destinationStationID = nil
            }
        } else if let index = vias.firstIndex(where: { $0.id == id }) {
            removeStation(at: index + 1)
        }
    }
}
