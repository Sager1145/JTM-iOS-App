import Foundation
import Testing
@testable import RailCore

struct StationTraversalTests {
    @Test("Insert and drag preserve directed station occurrences")
    func editorStationTraversal() throws {
        let codes = ["1", "2", "3", "4"]
        let data = try fixture([line("up", codes, direction: "up"), line("down", codes, direction: "down"),
                                line("branch", ["1", "2", "5", "4"])])
        #expect(StationTraversal.permits(["1", "3", "4"], on: data.lines[0]))
        #expect(!StationTraversal.permits(["1", "2", "1", "2", "3", "1", "4"], on: data.lines[0]))
        #expect(!StationTraversal.permits(["1", "3", "2", "4"], on: data.lines[0]))
        #expect(!StationTraversal.permits(["4", "2", "1"], on: data.lines[0]))
        #expect(StationTraversal.permits(["4", "2", "1"], on: data.lines[1]))
        #expect(!StationTraversal.permits(["1", "5", "4"], on: data.lines[0]))
        #expect(StationTraversal.permits(["1", "5", "4"], on: data.lines[2]))
        let reversal = ["1", "2", "3", "2", "4"]
        #expect(StationTraversal.contains(["1", "2", "2", "4"], in: reversal))
        #expect(!StationTraversal.contains(["1", "2", "3", "2", "3", "4"], in: reversal))
        #expect(StationTraversal.contains(["3", "4", "1", "2"], in: ["3", "4", "1", "2", "3"]))
    }

    @Test("Keep only the selected portion and resolve repeated stations by ordered vias")
    func rideSpan() {
        let calls = ["P", "A", "B", "C", "B", "D", "E"]
        #expect(StationTraversal.rideRanges(in: calls, from: "A", to: "D") == [1...5])
        #expect(StationTraversal.rideRanges(in: calls, from: "B", to: "D") == [2...5, 4...5])
        #expect(StationTraversal.rideRanges(in: calls, from: "B", to: "D", via: ["C"]) == [2...5])
        #expect(StationTraversal.rideRanges(in: calls, from: nil, to: "C") == [0...3])
        #expect(StationTraversal.rideRanges(in: calls, from: "C", to: nil) == [3...6])
        #expect(StationTraversal.rideRanges(in: calls, from: "D", to: "A").isEmpty)
    }

    @Test("The picker observes actual junctions, direction, date and high-speed eligibility")
    func scopedPicker() throws {
        var first = line("one", ["A", "B", "C"], direction: "up")
        var other = line("two", ["C", "D"], direction: "up")
        var detached = line("three", ["C", "X"])
        first["kind"] = "shinkansen"
        other["kind"] = "shinkansen"
        detached["kind"] = "shinkansen"
        let data = try fixture([first, other, detached, line("slow", ["C", "Y"])])
        let joins = TripConnectivity.Junctions([
            .init(id: "pair", stationCode: "C", lineIDs: ["one", "two"], validFrom: "2023-01-01"),
            .init(id: "slow", stationCode: "C", lineIDs: ["one", "slow"])])
        func available(_ backwards: Bool, day: String = "2026-01-01") -> [String: Set<String>] {
            LocalJourneySearch.connectedStations(package: data, anchor: "B", lineID: "one", backwards: backwards,
                trainType: "highSpeed", service: "", day: day, admission: nil, junctions: joins)
        }
        #expect(available(false) == ["one": ["C"], "two": ["D"]])
        #expect(available(true) == ["one": ["A"]])
        #expect(available(false, day: "2020-01-01") == ["one": ["C"]])
        let request = TripRoutePlanner.Request(originCode: "B", destinationCode: "X", trainType: "highSpeed",
                                               allowUnverifiedConnections: true)
        let outcome = TripRoutePlanner.plan(package: data, request: request,
            rideDate: "2026-01-01", patterns: [], connectors: [], junctions: joins)
        if case .corridors = outcome { Issue.record("Detached high-speed line proposed") }
    }

    @Test("A service can reverse at a reviewed junction and revisit a station on a different row")
    func reviewedReversal() throws {
        let package = try fixture([line("main", ["A", "B", "C"]), line("branch", ["C", "B", "D"])])
        func leg(_ start: String, _ end: String, _ line: String) throws -> TripRoutePlanner.Corridor {
            let request = TripRoutePlanner.Request(originCode: start, destinationCode: end,
                                                   originLineID: line, destinationLineID: line)
            let outcome = TripRoutePlanner.plan(package: package, request: request, rideDate: nil, patterns: [], connectors: [])
            guard case .corridors(let paths) = outcome else { throw CocoaError(.fileReadCorruptFile) }
            return try #require(paths.first)
        }
        let visits = try [leg("A", "C", "main"), leg("C", "D", "branch")]
        func joined(_ registry: TripConnectivity.Junctions) -> TripRoutePlanner.Outcome {
            TripRoutePlanner.joining(visits, allowUnverifiedConnections: false, rideDate: nil,
                patterns: [], connectors: [], requirePhysicalJoin: true, junctions: registry, lineName: { $0 })
        }
        #expect(joined(.empty) == .noRoute)
        let registry = TripConnectivity.Junctions([.init(id: "junction", stationCode: "C", lineIDs: ["main", "branch"])])
        guard case .corridors(let paths) = joined(registry) else { Issue.record("Reversal blocked"); return }
        #expect(paths.first?.choice.stations.map(\.code) == ["A", "B", "C", "B", "D"])
    }

    @Test("Branch decisions group later permutations, then focus on the next fork")
    func successiveForks() {
        let ab = ["S", "J", "A", "K", "B", "T"]
        let ac = ["S", "J", "A", "K", "C", "T"]
        let dc = ["S", "J", "D", "K", "C", "T"]
        let first = TripRoutePlanner.firstFork([ab, ac, dc])
        #expect(first?.junction == "J")
        #expect(first?.branches == ["A", "D"])
        let second = TripRoutePlanner.firstFork([Array(ab.dropFirst(2)), Array(ac.dropFirst(2))])
        #expect(second?.junction == "K")
        #expect(second?.branches == ["B", "C"])
        #expect(TripRoutePlanner.firstFork([ab, ab]) == nil)
        #expect(TripRoutePlanner.firstFork([["S", "J", "K", "T"], ["S", "K", "T"]])?.branches == ["J"])
        #expect(TripRoutePlanner.firstFork([["S", "T"], ["X", "T"]]) == nil)
    }

    @Test("A search limit only implies connectivity when the directed junction is open on the travel date")
    func connectedLimitProof() throws {
        var second = line("out", ["J", "B"], direction: "up")
        second["segments"] = [[300, 0, [[0, 0], [1, 0]]] as [Any]]
        let package = try fixture([line("in", ["A", "J"], direction: "up"), second])
        let joins = TripConnectivity.Junctions([
            .init(id: "pair", stationCode: "J", lineIDs: ["in", "out"], validFrom: "2023-01-01")])
        func result(_ from: String, _ to: String, on date: String) -> TripRoutePlanner.Outcome {
            TripRoutePlanner.plan(package: package,
                request: .init(originCode: from, destinationCode: to, localSearch: true),
                rideDate: date, patterns: [], connectors: [], junctions: joins)
        }
        #expect(result("A", "B", on: "2026-01-01") == .connectedUnresolved(limitReached: true))
        if case .connectedUnresolved = result("A", "B", on: "2020-01-01") { Issue.record("Closed junction") }
        if case .connectedUnresolved = result("B", "A", on: "2026-01-01") { Issue.record("Wrong direction") }
    }

    @Test("A local route search has its own distance bound for each adjacent pair")
    func localArea() throws {
        var row = line("main", ["A", "B"])
        row["segments"] = [[300, 0, [[0, 0], [1, 0]]] as [Any]]
        let local = try fixture([row])
        let request = TripRoutePlanner.Request(originCode: "A", destinationCode: "B", localSearch: true)
        #expect(TripRoutePlanner.plan(package: local, request: request, rideDate: nil,
            patterns: [], connectors: []) == .connectedUnresolved(limitReached: true))
        let disconnected = try fixture([line("one", ["A", "X"]), line("two", ["X", "B"])])
        let outcome = TripRoutePlanner.plan(package: disconnected, request: request, rideDate: nil,
            patterns: [], connectors: [])
        if case .connectedUnresolved = outcome { Issue.record("A shared name is not a verified junction") }
        let requests = TripRoutePlanner.sectionRequests(request, viaCodes: ["M"])
        #expect(requests.allSatisfy { $0.localSearch })
    }

    private func line(_ id: String, _ codes: [String], direction: String? = nil) -> [String: Any] {
        var row: [String: Any] = [
            "id": id, "name": id, "operator": "Operator", "rank": 3, "kind": "jr_conventional",
            "stations": codes.enumerated().map { [$0.element, $0.element, Double($0.offset), 0] as [Any] },
            "segments": (0..<(codes.count - 1)).map {
                [1, 0, [[Double($0), 0], [Double($0 + 1), 0]]] as [Any]
            },
        ]
        if let direction {
            row["stationOrderDirection"] = "up"
            row["alignmentDirection"] = direction
        }
        return row
    }

    private func fixture(_ lines: [[String: Any]]) throws -> CompactPackage {
        try JSONDecoder().decode(CompactPackage.self, from: JSONSerialization.data(withJSONObject: [
            "format": "compact-v1", "version": "test", "country": "jp", "lines": lines]))
    }
}
