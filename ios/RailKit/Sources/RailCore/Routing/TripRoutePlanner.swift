public enum TripRoutePlanner {
    // One interactive section, including direct-line and transfer diagnostics.
    static let maximumCandidates = 3
    static let maximumExpansions = 12_000
    static let maximumDistanceKm = 1_200.0

    static func alternativeRadius(shortestKm: Double) -> Double {
        // Leave room for the opposite side of short loops.
        shortestKm + min(65, max(20, shortestKm * 0.5))
    }

    public struct Request: Sendable, Equatable {
        public var originCode: String
        public var destinationCode: String
        public var trainType: String?
        public var serviceName: String
        public var operatorName: String?
        public var stationAliases: [String: String]
        public var originLineID: String?
        public var destinationLineID: String?
        public var allowUnverifiedConnections: Bool
        public var localSearch: Bool

        public init(originCode: String, destinationCode: String, trainType: String? = nil,
                    serviceName: String = "", operatorName: String? = nil, stationAliases: [String: String] = [:],
                    originLineID: String? = nil, destinationLineID: String? = nil,
                    allowUnverifiedConnections: Bool = false, localSearch: Bool = false) {
            self.originCode = originCode
            self.destinationCode = destinationCode
            self.trainType = trainType
            self.serviceName = serviceName
            self.operatorName = operatorName
            self.stationAliases = stationAliases
            self.originLineID = originLineID
            self.destinationLineID = destinationLineID
            self.allowUnverifiedConnections = allowUnverifiedConnections
            self.localSearch = localSearch
        }
    }

    public struct Junction: Sendable, Equatable, Hashable {
        public var stationCode: String
        public var stationName: String
        public var fromLineID: String
        public var fromLineName: String
        public var toLineID: String
        public var toLineName: String
        public var link: TripConnectivity.Link
    }

    public struct Corridor: Identifiable, Sendable, Equatable {
        public var id: String
        public var choice: RailwayRouteChoices.Choice
        public var lineNames: [String]
        public var operatorNames: [String]
        public var junctions: [Junction]
        public var distanceKm: Double
        public var passStationCount: Int
        public internal(set) var searchLimited = false

        init(
            id: String, choice: RailwayRouteChoices.Choice, lineNames: [String], operatorNames: [String],
            junctions: [Junction], distanceKm: Double, passStationCount: Int
        ) {
            self.id = id
            self.choice = choice
            self.lineNames = lineNames
            self.operatorNames = operatorNames
            self.junctions = junctions
            self.distanceKm = distanceKm
            self.passStationCount = passStationCount
        }

        /// A candidate from another source, such as a route-repair span, so
        /// every section choice is presented the same way.
        public init(choice: RailwayRouteChoices.Choice, distanceKm: Double = 0) {
            self.init(
                id: choice.id, choice: choice, lineNames: choice.lineNames, operatorNames: choice.operatorNames,
                junctions: [], distanceKm: distanceKm, passStationCount: max(0, choice.stations.count - 2))
        }
    }

    public enum Outcome: Sendable, Equatable {
        case corridors([Corridor])
        case disconnected([Junction])
        case noRoute
        case noCompanyRoute(String)
        case sameStation
        case truncated
        /// Directed rail connectivity is established, but there is no
        /// selectable itinerary. This never authorizes saving a guessed path.
        case connectedUnresolved(limitReached: Bool)

        public var needsMoreStops: Bool {
            if case .connectedUnresolved = self { return true }
            return self == .truncated
        }
    }

    public static func plan(package: CompactPackage, request: Request, rideDate: String? = nil,
                            admissionContext: RailwayRouteChoices.AdmissionContext? = nil) throws -> Outcome {
        let junctions = TripConnectivity.Junctions.bundled(region: package.country)
        guard package.country.lowercased() == "jp" else {
            return plan(package: package, request: request, rideDate: rideDate, patterns: [], connectors: [],
                        junctions: junctions, admissionContext: admissionContext)
        }
        let catalog = try JapanThroughServices.loadBundled()
        return plan(package: package, request: request, rideDate: rideDate,
                    patterns: catalog.patterns, connectors: catalog.connectors,
                    junctions: junctions, admissionContext: admissionContext)
    }

    /// Row changes follow ``TripConnectivity`` only: the same row, a dated
    /// reviewed physical junction or a dated through service.
    static func plan(package: CompactPackage, request: Request, rideDate: String?,
                     patterns: [JapanThroughServices.Pattern],
                     connectors: [JapanThroughServices.Connector],
                     junctions physicalJunctions: TripConnectivity.Junctions = .empty,
                     admissionContext: RailwayRouteChoices.AdmissionContext? = nil) -> Outcome {
        let outcome = solve(package: package, request: request, rideDate: rideDate,
                            patterns: patterns, connectors: connectors, junctions: physicalJunctions,
                            admissionContext: admissionContext)
        guard request.localSearch, !Task.isCancelled, admissionContext?.matches(rideDate) != false else {
            return outcome
        }
        switch outcome {
        case .truncated, .noRoute, .disconnected: break
        default: return outcome
        }
        // A station code shared by two rows is not proof. Use the picker's
        // directed, dated occurrence graph, without any manual overrides.
        let codes = Set(package.lines.flatMap { $0.stations.map(\.id) })
        func key(_ code: String) -> String {
            codes.contains(code) ? code : request.stationAliases[code] ?? code
        }
        let destination = key(request.destinationCode)
        let connected = LocalJourneySearch.connectedStations(
            package: package, anchor: key(request.originCode), lineID: request.originLineID, backwards: false,
            trainType: request.trainType, service: request.serviceName, day: rideDate,
            admission: admissionContext, junctions: physicalJunctions, strictFirstEdge: true)
        let confirmed = connected.contains { line, stations in
            (request.destinationLineID == nil || line == request.destinationLineID) && stations.contains(destination)
        }
        return confirmed ? .connectedUnresolved(limitReached: outcome == .truncated) : outcome
    }

    private static func solve(package: CompactPackage, request: Request, rideDate: String?,
                     patterns: [JapanThroughServices.Pattern],
                     connectors: [JapanThroughServices.Connector],
                     junctions physicalJunctions: TripConnectivity.Junctions = .empty,
                     admissionContext: RailwayRouteChoices.AdmissionContext? = nil) -> Outcome {
        guard admissionContext?.matches(rideDate) != false else { return .noRoute }
        let policy = package.country.lowercased() == "jp"
            ? JapanRoutePolicy(type: request.trainType, service: request.serviceName, date: rideDate) : nil
        // Saved mini-Shinkansen services retain their dated admission rules.
        // Interactive high-speed suggestions stay on the high-speed network.
        let package: CompactPackage = policy?.network == .highSpeed
            ? CompactPackage(format: package.format, version: package.version, country: package.country,
                             lines: package.lines.filter(JapanRoutePolicy.isHighSpeed))
            : package
        let packageCodes = Set(package.lines.flatMap { $0.stations.map(\.id) })
        // Match LocalJourneySearch: package IDs take precedence over aliases.
        func stationKey(_ code: String) -> String {
            packageCodes.contains(code) ? code : request.stationAliases[code] ?? code
        }
        let originKey = stationKey(request.originCode)
        let destinationKey = stationKey(request.destinationCode)
        guard originKey != destinationKey else { return .sameStation }
        var linesByStation: [String: [CompactPackage.Line]] = [:]
        for line in package.lines {
            for key in Set(line.stations.map { stationKey($0.id) }) {
                linesByStation[key, default: []].append(line)
            }
        }
        // A short hop cannot exhaust the national search budget by exploring
        // distant branches. Coordinates bound work only, never connectivity.
        var distanceLimit = maximumDistanceKm
        if request.localSearch,
           let start = linesByStation[originKey]?.first?.stations.first(where: { stationKey($0.id) == originKey }),
           let end = linesByStation[destinationKey]?.first?.stations.first(where: { stationKey($0.id) == destinationKey }) {
            let separation = Geometry.distanceMeters(start.coordinate, end.coordinate) / 1_000
            if separation.isFinite {
                guard separation <= maximumDistanceKm else { return .truncated }
                distanceLimit = min(maximumDistanceKm, 2 * separation + 25)
            }
        }
        // Share the connectivity memo between component discovery and route search.
        var memo: [String: TripConnectivity.Link] = [:]
        let through = JapanThroughServices.ContinuationIndex(
            patterns: patterns, connectors: connectors, on: rideDate)
        func link(_ from: CompactPackage.Line, _ to: CompactPackage.Line,
                  _ code: String) -> TripConnectivity.Link {
            let key = from.id + "\u{1F}" + to.id + "\u{1F}" + code + "\u{1F}" + (rideDate ?? "")
            if let known = memo[key] { return known }
            let value = TripConnectivity.link(fromLineID: from.id, toLineID: to.id, atStationCode: code,
                                              on: rideDate, through: through,
                                              junctions: physicalJunctions)
            memo[key] = value
            return value
        }
        // "Continue anyway" may change rows at a bare shared station code only
        // inside the region around the two chosen stations. Shared codes never
        // widen the search across the whole network.
        let overrideRegion = request.allowUnverifiedConnections
            ? OverrideRegion(package: package, originKey: originKey, destinationKey: destinationKey,
                             stationKey: stationKey)
            : nil
        func allows(_ from: CompactPackage.Line, _ to: CompactPackage.Line, _ code: String) -> Bool {
            if policy != nil {
                if from.id == to.id { return true }
                if physicalJunctions.join(from.id, to.id, at: code, on: rideDate) == nil { return false }
                if policy?.network == .unknown,
                   JapanRoutePolicy.isHighSpeed(from) != JapanRoutePolicy.isHighSpeed(to) { return false }
                return true
            }
            if link(from, to, code).continues { return true }
            return overrideRegion?.contains(stationKey(code)) ?? false
        }
        let seeds: [CompactPackage.Line]
        if let id = request.originLineID, let line = package.lines.first(where: { $0.id == id }) {
            seeds = [line]
        } else {
            seeds = linesByStation[originKey] ?? []
        }
        var reachable = Set(seeds.map(\.id))
        var pending = seeds
        var cursor = 0
        while cursor < pending.count {
            if Task.isCancelled { return .truncated }
            let from = pending[cursor]
            cursor += 1
            for key in Set(from.stations.map { stationKey($0.id) }) {
                for to in linesByStation[key] ?? [] where !reachable.contains(to.id) {
                    if allows(from, to, key) {
                        reachable.insert(to.id)
                        pending.append(to)
                    }
                }
            }
        }
        let destinationIDs = request.destinationLineID.map { Set([$0]) }
            ?? Set((linesByStation[destinationKey] ?? []).map(\.id))
        func narrowed(to lines: [CompactPackage.Line]) -> CompactPackage {
            CompactPackage(format: package.format, version: package.version,
                           country: package.country, lines: lines)
        }
        func matchesHints(_ choice: RailwayRouteChoices.Choice) -> Bool {
            (request.originLineID == nil || choice.routeSections.first?.lineIDs?.first == request.originLineID)
                && (request.destinationLineID == nil
                    || choice.routeSections.last?.lineIDs?.first == request.destinationLineID)
        }
        // A pattern yields a choice only when its legs' rows hold both
        // endpoints, so skip building steps for every other pattern.
        let originRows = Set(package.lines.filter { $0.stations.contains { $0.id == request.originCode } }.map(\.id))
        let destinationRows = Set(package.lines.filter { $0.stations.contains { $0.id == request.destinationCode } }.map(\.id))
        let throughMatches = patterns.lazy.filter { pattern in
            let rows = pattern.legs(on: rideDate).flatMap { [$0.lineID] + ($0.reverseLineID.map { [$0] } ?? []) }
            return rows.contains(where: originRows.contains) && rows.contains(where: destinationRows.contains)
        }.flatMap {
            $0.choices(package: package, originCode: request.originCode,
                       destinationCode: request.destinationCode, on: rideDate,
                       connectors: connectors)
        }.filter(matchesHints).filter { choice in
            if let policy {
                for code in choice.sectionCodes {
                    if let id = RailIntervalCodes.lineID(ofIntervalCode: code),
                       policy.exceptionLines.contains(id), !policy.exceptions.contains(code) { return false }
                }
                guard verifiedChanges(choice.routeSections, connectors: connectors,
                                      junctions: physicalJunctions, on: rideDate) else { return false }
            }
            return choice.lineIDs.allSatisfy { id in
                package.lines.first(where: { $0.id == id }).map {
                    RailwayRouteChoices.permits($0, trainType: request.trainType, admissionContext: admissionContext, policy: policy)
                } ?? false
            }
        }
        let throughChoices = Array(throughMatches.prefix(maximumCandidates))
        var remaining = maximumExpansions
        var limited = throughChoices.count == maximumCandidates
        if Task.isCancelled { return .truncated }
        let originLineIDs = request.originLineID.map { Set([$0]) }
        let destinationLineIDs = request.destinationLineID.map { Set([$0]) }
        var constrainedTruncated = false
        if !reachable.isDisjoint(with: destinationIDs) || !throughChoices.isEmpty {
            let lines = package.lines.filter { reachable.contains($0.id) }
            let constrained = LocalJourneySearch.search(
                package: narrowed(to: lines), originCode: request.originCode,
                destinationCode: request.destinationCode, trainType: request.trainType,
                stationAliases: request.stationAliases, maximumChoices: maximumCandidates,
                maximumExpansions: remaining, interactiveDistanceKm: distanceLimit,
                continuation: allows,
                originLineIDs: originLineIDs, destinationLineIDs: destinationLineIDs,
                serviceName: request.serviceName, serviceDate: rideDate, admissionContext: admissionContext)
            if Task.isCancelled { return .truncated }
            remaining -= constrained.expansions
            limited = limited || remaining <= 0 || constrained.choices.count == maximumCandidates
            constrainedTruncated = constrained.isTruncated
            if constrained.choices.isEmpty && throughChoices.isEmpty &&
                (remaining <= 0 || constrained.hitDistanceLimit) { return .truncated }
            var choices = constrained.choices + throughChoices
            let names: Set<String>
            if request.originLineID != nil || request.destinationLineID != nil {
                let hintedIDs = Set([request.originLineID, request.destinationLineID].compactMap { $0 })
                names = Set(package.lines.filter { hintedIDs.contains($0.id) }.map(\.name))
            } else {
                names = Set(lines.filter { line in
                    let keys = Set(line.stations.map { stationKey($0.id) })
                    return keys.contains(originKey) && keys.contains(destinationKey)
                }.map(\.name))
            }
            let namedLines = lines.filter { names.contains($0.name) }
            var directIDs: Set<String> = []
            let namedIDs = Set(namedLines.map(\.id))
            if let direct = constrained.choices.first(where: { namedIDs.isSuperset(of: $0.lineIDs) }) {
                directIDs.insert(direct.id)
            } else if !namedLines.isEmpty, remaining > 0, namedLines.count < lines.count {
                let direct = LocalJourneySearch.search(
                    package: narrowed(to: namedLines), originCode: request.originCode,
                    destinationCode: request.destinationCode, trainType: request.trainType,
                    stationAliases: request.stationAliases, maximumChoices: 1,
                    maximumExpansions: remaining, interactiveDistanceKm: distanceLimit,
                    continuation: allows,
                    originLineIDs: originLineIDs, destinationLineIDs: destinationLineIDs,
                serviceName: request.serviceName, serviceDate: rideDate, admissionContext: admissionContext)
                remaining -= direct.expansions
                limited = limited || remaining <= 0
                choices += direct.choices
                directIDs.formUnion(direct.choices.map(\.id))
            }
            choices = choices.filter(matchesHints)
            if let operatorName = request.operatorName, !choices.isEmpty {
                choices = choices.filter { $0.operatorNames.contains(operatorName) }
                if choices.isEmpty { return .noCompanyRoute(operatorName) }
            }
            var byKey: [String: Corridor] = [:]
            for choice in choices {
                if Task.isCancelled { return .truncated }
                let distanceKm = distance(for: choice, package: package)
                guard distanceKm <= distanceLimit else { limited = true; continue }
                let corridor = Corridor(
                    id: choice.id, choice: choice, lineNames: choice.lineNames,
                    operatorNames: choice.operatorNames,
                    junctions: junctions(for: choice, package: package, rideDate: rideDate,
                                         through: through, physicalJunctions: physicalJunctions),
                    distanceKm: distanceKm,
                    passStationCount: max(0, choice.stations.count - 2))
                let key = choice.lineIDs.joined(separator: "→") + "|"
                    + (choice.stations.dropFirst().first?.code ?? "")
                if let previous = byKey[key], previous.distanceKm <= corridor.distanceKm { continue }
                byKey[key] = corridor
            }
            func isDirect(_ corridor: Corridor) -> Bool {
                directIDs.contains(corridor.id)
            }
            let ordered = byKey.values.sorted {
                let left = Set($0.choice.lineIDs).count == 1
                let right = Set($1.choice.lineIDs).count == 1
                if left != right { return left }
                if isDirect($0) != isDirect($1) { return isDirect($0) }
                if $0.distanceKm != $1.distanceKm { return $0.distanceKm < $1.distanceKm }
                if $0.junctions.count != $1.junctions.count { return $0.junctions.count < $1.junctions.count }
                return $0.id < $1.id
            }
            let shortest = byKey.values.map(\.distanceKm).min() ?? maximumDistanceKm
            let radius = alternativeRadius(shortestKm: shortest)
            var corridors: [Corridor] = []
            var keptKeys: [Set<String>] = []
            for corridor in ordered {
                if corridors.count == maximumCandidates { limited = true; break }
                guard corridor.distanceKm <= radius else { limited = true; continue }
                let keys = Set(corridor.choice.stations.map { stationKey($0.code) })
                guard !keptKeys.contains(where: { keys.intersection($0).count * 5 >= keys.count * 4 }) else {
                    continue
                }
                corridors.append(corridor)
                keptKeys.append(keys)
            }
            if !corridors.isEmpty {
                for index in corridors.indices { corridors[index].searchLimited = limited }
                return .corridors(corridors)
            }
            if limited || Task.isCancelled { return .truncated }
        }
        // When both endpoint lines are known and meet somewhere, the useful
        // explanation is the single change between them, not whichever
        // multi-change path happens to be shortest in kilometres.
        if let originLine = package.lines.first(where: { $0.id == request.originLineID }),
           let destinationLine = package.lines.first(where: { $0.id == request.destinationLineID }),
           originLine.id != destinationLine.id {
            let originIndex = originLine.stations.firstIndex { stationKey($0.id) == originKey }
            let destinationIndex = destinationLine.stations.firstIndex { stationKey($0.id) == destinationKey }
            var best: (cost: Int, station: CompactPackage.Station)?
            for (index, station) in originLine.stations.enumerated() {
                let key = stationKey(station.id)
                guard let other = destinationLine.stations.firstIndex(where: { stationKey($0.id) == key })
                else { continue }
                let cost = abs(index - (originIndex ?? index)) + abs(other - (destinationIndex ?? other))
                if best == nil || cost < best!.cost { best = (cost, station) }
            }
            if let best {
                return .disconnected([Junction(
                    stationCode: best.station.id, stationName: best.station.name,
                    fromLineID: originLine.id, fromLineName: originLine.name,
                    toLineID: destinationLine.id, toLineName: destinationLine.name,
                    link: link(originLine, destinationLine, best.station.id))])
            }
            if let connector = connectors.first(where: {
                ($0.fromLineID == originLine.id && $0.toLineID == destinationLine.id)
                    || ($0.toLineID == originLine.id && $0.fromLineID == destinationLine.id)
            }) {
                let originCode = connector.fromLineID == originLine.id
                    ? connector.fromStationCode : connector.toStationCode
                let destinationCode = connector.toLineID == destinationLine.id
                    ? connector.toStationCode : connector.fromStationCode
                let originStation = originLine.stations.first { $0.id == originCode }
                let destinationStation = destinationLine.stations.first { $0.id == destinationCode }
                if let originStation, let destinationStation {
                    return .disconnected([Junction(
                        stationCode: originStation.id,
                        stationName: "\(originStation.name)–\(destinationStation.name)",
                        fromLineID: originLine.id, fromLineName: originLine.name,
                        toLineID: destinationLine.id, toLineName: destinationLine.name,
                        link: link(originLine, destinationLine, originStation.id))])
                }
            }
        }
        let unconstrained = LocalJourneySearch.search(
            package: package, originCode: request.originCode, destinationCode: request.destinationCode,
            trainType: request.trainType, stationAliases: request.stationAliases, maximumChoices: 1,
            maximumExpansions: remaining, interactiveDistanceKm: distanceLimit,
            // Any shared station counts here: this pass only explains where a
            // passenger would have to change trains.
            continuation: { _, _, _ in true },
            originLineIDs: originLineIDs, destinationLineIDs: destinationLineIDs,
                serviceName: request.serviceName, serviceDate: rideDate, admissionContext: admissionContext)
        if let choice = unconstrained.choices.first(where: matchesHints) ?? unconstrained.choices.first {
            let all = junctions(for: choice, package: package, rideDate: rideDate,
                                through: through, physicalJunctions: physicalJunctions)
            let disconnected = all.filter { $0.link == .none }
            return .disconnected(disconnected.isEmpty ? all : disconnected)
        }
        if unconstrained.hitDistanceLimit || unconstrained.expansions >= remaining { return .truncated }
        return constrainedTruncated ? .truncated : .noRoute
    }

    /// The area "Continue anyway" may change rows in: the box around the two
    /// chosen stations, widened by a quarter of its span and at least
    /// `minimumMarginDegrees` (about 30 km) on every side.
    struct OverrideRegion {
        static let minimumMarginDegrees = 0.3
        private var coordinates: [String: Coordinate] = [:]
        private let minLon: Double, maxLon: Double, minLat: Double, maxLat: Double

        init?(package: CompactPackage, originKey: String, destinationKey: String,
              stationKey: (String) -> String) {
            for line in package.lines {
                for station in line.stations where coordinates[stationKey(station.id)] == nil {
                    coordinates[stationKey(station.id)] = station.coordinate
                }
            }
            guard let origin = coordinates[originKey], let destination = coordinates[destinationKey] else {
                return nil
            }
            let lonMargin = max(abs(origin.lon - destination.lon) / 4, Self.minimumMarginDegrees)
            let latMargin = max(abs(origin.lat - destination.lat) / 4, Self.minimumMarginDegrees)
            minLon = min(origin.lon, destination.lon) - lonMargin
            maxLon = max(origin.lon, destination.lon) + lonMargin
            minLat = min(origin.lat, destination.lat) - latMargin
            maxLat = max(origin.lat, destination.lat) + latMargin
        }

        func contains(_ key: String) -> Bool {
            guard let point = coordinates[key] else { return false }
            return (minLon...maxLon).contains(point.lon) && (minLat...maxLat).contains(point.lat)
        }
    }

    /// Connector sections intentionally carry no line IDs. Validate the
    /// two adjacent rail sections against both dated connector endpoints,
    /// then require a surveyed junction at one of those exact endpoints.
    private static func verifiedChanges(
        _ sections: [RouteSection], connectors: [JapanThroughServices.Connector],
        junctions: TripConnectivity.Junctions, on date: String?
    ) -> Bool {
        for index in sections.indices {
            let section = sections[index]
            if let code = section.sectionCodes?.first, code.hasPrefix("connector:") {
                guard index > 0, index + 1 < sections.count,
                      let left = sections[index - 1].lineIDs?.last,
                      let right = sections[index + 1].lineIDs?.first,
                      let from = section.fromN02StationCode, let to = section.toN02StationCode,
                      sections[index - 1].toN02StationCode == from,
                      sections[index + 1].fromN02StationCode == to,
                      connectors.contains(where: {
                          code == "connector:\($0.id)" && $0.joins([left], at: from, to: [right], at: to, on: date)
                      }),
                      junctions.join(left, right, at: from, on: date) != nil
                        || junctions.join(left, right, at: to, on: date) != nil else { return false }
            } else if index > 0 {
                let previous = sections[index - 1]
                if previous.sectionCodes?.first?.hasPrefix("connector:") == true { continue }
                guard let left = previous.lineIDs?.last, let right = section.lineIDs?.first,
                      let at = previous.toN02StationCode, section.fromN02StationCode == at,
                      left == right || junctions.join(left, right, at: at, on: date) != nil else { return false }
            }
        }
        return true
    }

    private static func junctions(for choice: RailwayRouteChoices.Choice,
                                  package: CompactPackage, rideDate: String?,
                                  through: JapanThroughServices.ContinuationIndex,
                                  physicalJunctions: TripConnectivity.Junctions) -> [Junction] {
        var result: [Junction] = []
        for index in choice.routeSections.indices {
            let section = choice.routeSections[index]
            guard section.sectionCodes?.first?.hasPrefix("connector:") == true,
                  index > 0, index + 1 < choice.routeSections.count,
                  let fromID = choice.routeSections[index - 1].lineIDs?.first,
                  let toID = choice.routeSections[index + 1].lineIDs?.first,
                  let from = package.lines.first(where: { $0.id == fromID }),
                  let to = package.lines.first(where: { $0.id == toID }),
                  let code = section.fromN02StationCode else { continue }
            result.append(Junction(
                stationCode: code,
                stationName: "\(section.from ?? code)–\(section.to ?? code)",
                fromLineID: from.id, fromLineName: from.name,
                toLineID: to.id, toLineName: to.name,
                link: TripConnectivity.link(fromLineID: from.id, toLineID: to.id, atStationCode: code,
                    on: rideDate, through: through, junctions: physicalJunctions)))
        }
        for (index, pair) in zip(choice.routeSections, choice.routeSections.dropFirst()).enumerated() {
            let (section, next) = pair
            if section.sectionCodes?.first?.hasPrefix("connector:") == true
                || next.sectionCodes?.first?.hasPrefix("connector:") == true { continue }
            guard let fromID = section.lineIDs?.first, let toID = next.lineIDs?.first,
                  fromID != toID,
                  let from = package.lines.first(where: { $0.id == fromID }),
                  let to = package.lines.first(where: { $0.id == toID }) else { continue }
            let station = choice.stations[index + 1]
            let code = section.toN02StationCode ?? station.code
            result.append(Junction(stationCode: code, stationName: station.name,
                                   fromLineID: from.id, fromLineName: from.name,
                                   toLineID: to.id, toLineName: to.name,
                                   link: TripConnectivity.link(fromLineID: from.id, toLineID: to.id,
                                       atStationCode: code, on: rideDate, through: through,
                                       junctions: physicalJunctions)))
        }
        return result
    }

    private static func distance(for choice: RailwayRouteChoices.Choice, package: CompactPackage) -> Double {
        var total = 0.0
        for lineID in Set(choice.lineIDs) {
            guard let line = package.lines.first(where: { $0.id == lineID }) else { continue }
            let intervals = RailIntervalCodes.intervals(for: line)
            let codes = choice.routeSections.filter { $0.lineIDs?.first == lineID }
                .flatMap { $0.sectionCodes ?? [] }
            for code in codes {
                guard let index = intervals.firstIndex(where: { $0.code == code }),
                      line.segments.indices.contains(index) else { continue }
                total += line.segments[index].distanceKm
            }
        }
        return total
    }
}
