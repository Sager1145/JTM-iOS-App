import Foundation
import Testing
@testable import RailCore

struct LocalJourneySearchTests {
    @Test("The interactive distance ceiling can be resolved by adding a via")
    func interactiveDistance() throws {
        let package = try fixture([line("long", ["A", "M", "B"], distance: 601)])
        let request = TripRoutePlanner.Request(originCode: "A", destinationCode: "B")
        func solve(_ leg: TripRoutePlanner.Request) -> TripRoutePlanner.Outcome {
            TripRoutePlanner.plan(package: package, request: leg, rideDate: nil, patterns: [], connectors: [])
        }
        #expect(solve(request) == .truncated)
        let sections = TripRoutePlanner.sectionRequests(request, viaCodes: ["M"])
        #expect(sections.count == 2)
        for section in sections {
            guard case .corridors(let rows) = solve(section) else {
                Issue.record("An individual section is within budget")
                return
            }
            #expect(rows.map(\.distanceKm) == [601])
        }
        // A stored trip is independent of the interactive search ceiling.
        #expect(LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "B").choices.count == 1)
        let exact = LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "B",
                                               interactiveDistanceKm: 1202)
        #expect(exact.choices.count == 1)
        #expect(!exact.hitDistanceLimit)
    }

    @Test("Keep short loop alternatives, prune a large detour, and cap the number of proposals")
    func interactiveAlternatives() throws {
        let rows = [line("short", ["A", "X", "B"], distance: 2),
                    line("loop", ["A", "Y", "B"], distance: 10),
                    line("detour", ["A", "Z", "B"], distance: 100)]
        let package = try fixture(rows)
        let request = TripRoutePlanner.Request(originCode: "A", destinationCode: "B")
        let routes = LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "B",
                                              interactiveDistanceKm: TripRoutePlanner.maximumDistanceKm)
        #expect(routes.hitDistanceLimit)
        #expect(routes.choices.map(\.lineIDs) == [["short"], ["loop"]])
        let busy = try fixture((1...6).map { line("line\($0)", ["A", "via\($0)", "B"], distance: Double($0)) })
        guard case .corridors(let offered) = TripRoutePlanner.plan(package: busy, request: request,
            rideDate: nil, patterns: [], connectors: []) else {
            Issue.record("Expected a bounded list of corridors")
            return
        }
        #expect(offered.map(\.distanceKm) == [2, 4, 6])
        #expect(offered.allSatisfy { $0.searchLimited })
        let tiny = LocalJourneySearch.search(package: busy, originCode: "A", destinationCode: "B", maximumExpansions: 1)
        #expect(tiny.expansions == 1)
        #expect(tiny.isTruncated && tiny.choices.isEmpty)
    }

    @Test("Shared station groups cannot supply physical continuation")
    func transfer() throws {
        let package = try fixture([
            line("first", ["A", "B"], operatorName: "One"),
            line("second", ["B", "C"], operatorName: "Two"),
            line("nearby", ["B-other", "D"]),
        ])
        let result = LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "C")
        #expect(result.choices.isEmpty)
        let reviewed = LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "C", continuation: { from, to, code in from.id == "first" && to.id == "second" && code == "B" })
        #expect(reviewed.choices.first?.lineIDs == ["first", "second"])
        #expect(!result.topologyIsComplete)
        #expect(RecordedRouteAdmission.uniqueChoice(for: result) == nil)
        #expect(LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "D").choices.isEmpty)
    }

    @Test("Directed row continuations preserve repeated physical station occurrences", arguments: [false, true])
    func repeated(reverse: Bool) throws {
        var row = line("repeat", ["A", "B", "C", "B", "D"])
        row["permittedTraversal"] = reverse ? "reverse" : "forward"
        let package = try fixture([row])
        let from = reverse ? "D" : "A", to = reverse ? "A" : "D"
        let choices = LocalJourneySearch.search(package: package, originCode: from, destinationCode: to).choices
        let choice = try #require(choices.first)
        let codes = ["A", "B", "C", "B", "D"]
        #expect(choices.count == 1)
        #expect(choice.stations.map(\.code) == (reverse ? Array(codes.reversed()) : codes))
        #expect(Set(choice.sectionCodes).count == 4)
        #expect(choice.routeSections.count == 4)
        #expect(LocalJourneySearch.search(package: package, originCode: to, destinationCode: from).choices.isEmpty)
    }

    @Test("A loop retains both directions and the physical closing interval")
    func loop() throws {
        var row = line("loop", ["A", "B", "C"])
        row["isLoop"] = true
        row["segments"] = (0..<3).map { [1, 0, [[Double($0), 0], [Double(($0 + 1) % 3), 0]]] as [Any] }
        let choices = LocalJourneySearch.search(package: try fixture([row]), originCode: "A", destinationCode: "C").choices
        #expect(choices.map { $0.stations.map(\.code) } == [["A", "C"], ["A", "B", "C"]])
        #expect(choices.first?.sectionCodes == ["loop@A:C"])
    }

    @Test("Distance precedes transfers and stable ordering survives package row reordering")
    func ranking() throws {
        let rows = [line("direct", ["A", "D"], distance: 5),
                    line("first", ["A", "B"], distance: 1),
                    line("second", ["B", "D"], distance: 1),
                    line("equal", ["A", "C", "D"], distance: 1)]
        let first = LocalJourneySearch.search(package: try fixture(rows), originCode: "A", destinationCode: "D").choices
        let reordered = LocalJourneySearch.search(package: try fixture(Array(rows.reversed())), originCode: "A", destinationCode: "D").choices
        #expect(first == reordered)
        #expect(first.count == 2)
        #expect(first[0].lineIDs == ["equal"])
        #expect(first[1].lineIDs == ["direct"])
    }

    @Test("High speed policy and physical geometry restrict offline search")
    func physicalPolicy() throws {
        var fast = line("fast", ["A", "D"])
        fast["kind"] = "high_speed"
        var broken = line("broken", ["A", "Z"])
        broken["segments"] = [[1, 0, [[0, 0]]] as [Any]]
        let package = try fixture([line("ordinary", ["A", "B", "D"]), fast, broken])
        #expect(LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "D").choices
            .first?.lineIDs == ["ordinary"])
        #expect(LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "D", trainType: "highSpeed").choices
            .first?.lineIDs == ["fast"])
        #expect(LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "Z").choices.isEmpty)
    }

    @Test("Choice and expansion limits expose incomplete searches")
    func boundedGraph() throws {
        let package = try fixture([
            line("first", ["A", "B", "D"]),
            line("second", ["A", "C", "D"]),
        ])
        let complete = LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "D")
        #expect(complete.choices.count == 2)
        #expect(complete.hasAmbiguity)
        #expect(!complete.isTruncated)
        let limited = LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "D",
                                               maximumChoices: 1)
        #expect(limited.choices.count == 1)
        #expect(limited.isTruncated)
        #expect(RecordedRouteAdmission.uniqueChoice(for: limited) == nil)
        let unfinished = LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "D",
                                                  maximumExpansions: 1)
        #expect(unfinished.choices.isEmpty)
        #expect(unfinished.isTruncated)
        #expect(RecordedRouteAdmission.uniqueChoice(for: unfinished) == nil)
    }

    @Test("An exhausted single-row search is still incomplete network coverage")
    func coverage() throws {
        let result = LocalJourneySearch.search(package: try fixture([line("one", ["A", "B", "D"])]),
                                               originCode: "A", destinationCode: "D")
        #expect(result.choices.count == 1)
        #expect(!result.isTruncated)
        #expect(!result.hasAmbiguity)
        #expect(!result.topologyIsComplete)
        #expect(RecordedRouteAdmission.uniqueChoice(for: result) == nil)
    }

    @Test("Ordered authored anchors cannot be bypassed by the shorter row")
    func anchors() throws {
        let package = try fixture([line("short", ["A", "D"]), line("long", ["A", "B", "C", "D"])])
        let result = LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "D",
                                               requiredStationCodes: ["A", "C", "D"])
        #expect(result.choices.map { $0.stations.map(\.code) } == [["A", "B", "C", "D"]])
        #expect(LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "D",
                requiredStationCodes: ["A", "C", "B", "D"]).choices.isEmpty)
    }

    @Test("Through-service labels cannot create physical search edges")
    func japaneseThroughNetwork() throws {
        let source = try PortFixtures.package(country: "jp")
        let corridorIDs = ["jp-京成電鉄-押上線", "jp-東京都-1号線浅草線",
                           "jp-京浜急行電鉄-本線", "jp-京浜急行電鉄-空港線"]
        let package = CompactPackage(format: source.format, version: source.version,
                                     country: source.country,
                                     lines: source.lines.filter { corridorIDs.contains($0.id) })
        let result = LocalJourneySearch.search(package: package, originCode: "003280", destinationCode: "004368")
        #expect(result.choices.isEmpty)
        #expect(!result.topologyIsComplete)
        #expect(RecordedRouteAdmission.uniqueChoice(for: result) == nil)
    }

    @Test("Incompatible tram transfers are blocked")
    func incompatibleTransfer() throws {
        var tram = line("tram", ["A", "B"])
        tram["kind"] = "tram"
        let package = try fixture([tram, line("jr", ["B", "C"])])
        #expect(LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "C").choices.isEmpty)
    }

    @Test("Aliases restore authored visits and both adjoining section endpoints")
    func aliasRoundTrip() throws {
        let package = try fixture([line("row", ["A", "B", "C", "D"])])
        let groups = ["a": "A", "b": "B", "d": "D", "A": "wrong"]
        let aliases = LocalJourneySearch.stationAliases(for: ["a", "b", "d", "A"], package: package) { groups[$0] }
        #expect(aliases == ["a": "A", "b": "B", "d": "D"])
        let choice = try #require(LocalJourneySearch.search(package: package, originCode: "a", destinationCode: "d",
            requiredStationCodes: ["a", "b", "d"], stationAliases: aliases).choices.first)
        #expect(choice.stations.map(\.code) == ["a", "b", "C", "d"])
        #expect(choice.routeSections.map(\.fromN02StationCode) == ["a", "b", "C"])
        #expect(choice.routeSections.map(\.toN02StationCode) == ["b", "C", "d"])
        #expect(choice.id == "row@A:B>row@B:C>row@C:D")
        #expect(LocalJourneySearch.search(package: package, originCode: "a", destinationCode: "d",
            excludingStationCodes: ["b"], stationAliases: aliases).choices.isEmpty)
    }

    @Test("Alias fallback requires a unique package member of the official group")
    func aliasFallback() throws {
        let package = try fixture([line("row", ["A", "B", "C"])])
        let groups = ["a": "group", "A": "group", "b": "ambiguous", "B": "ambiguous", "C": "ambiguous"]
        #expect(LocalJourneySearch.stationAliases(for: ["a", "b", "missing"], package: package) { groups[$0] }
            == ["a": "A"])
    }

    @Test("Settled labels retain separate required-anchor progress")
    func settledAnchorProgress() throws {
        let package = try fixture([
            line("r1", ["O", "M"]), line("r2", ["O", "M"]), line("r3", ["O", "M"]),
            line("r4", ["O", "B", "M"], distance: 5), line("r5", ["M", "D"]),
        ])
        // These synthetic rows independently declare surveyed continuations
        // at M; the assertion below tests anchor-state retention, not identity.
        let result = LocalJourneySearch.search(package: package, originCode: "O", destinationCode: "D",
            requiredStationCodes: ["O", "B", "D"], continuation: { from, to, code in
                code == "M" && ["r1", "r2", "r3", "r4"].contains(from.id) && to.id == "r5"
            })
        #expect(result.choices.first?.stations.map(\.code) == ["O", "B", "M", "D"])
    }

    @Test("Unknown kinds do not permit cross-row transfers")
    func unknownKinds() throws {
        var first = line("first", ["A", "B"])
        var second = line("second", ["B", "C"])
        first.removeValue(forKey: "kind")
        second.removeValue(forKey: "kind")
        let package = try fixture([first, second])
        #expect(LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "C").choices.isEmpty)
        #expect(LocalJourneySearch.search(package: package, originCode: "A", destinationCode: "B").choices.count == 1)
    }

    @Test("Canonical required stops and endpoints take precedence over exclusions")
    func aliasedExclusionCollision() throws {
        let package = try fixture([line("row", ["A", "B", "C"])])
        let aliases = ["a": "A", "b": "B", "c": "C"]
        let result = LocalJourneySearch.search(package: package, originCode: "a", destinationCode: "c",
            excludingStationCodes: ["A", "B", "C"], requiredStationCodes: ["a", "b", "c"],
            stationAliases: aliases)
        #expect(result.choices.first?.stations.map(\.code) == ["a", "b", "c"])
        #expect(LocalJourneySearch.search(package: package, originCode: "a", destinationCode: "c",
            excludingStationCodes: ["A", "C"], stationAliases: aliases).choices.count == 1)
    }

    @Test("Same operator identity and shared station IDs cannot establish a tram railway junction")
    func sameOperatorDifferentKinds() throws {
        var tram = line("tram", ["A", "B"], operatorName: "広島電鉄")
        tram["kind"] = "tram"
        var railway = line("railway", ["B", "C"], operatorName: "広電")
        railway["kind"] = "private"
        #expect(LocalJourneySearch.search(package: try fixture([tram, railway]), originCode: "A", destinationCode: "C").choices.isEmpty)
        railway["operator"] = "西日本鉄道"
        #expect(LocalJourneySearch.search(package: try fixture([tram, railway]), originCode: "A", destinationCode: "C").choices.isEmpty)
        railway = line("railway", ["B-other", "C"], operatorName: "広電")
        railway["kind"] = "private"
        #expect(LocalJourneySearch.search(package: try fixture([tram, railway]), originCode: "A", destinationCode: "C").choices.isEmpty)
    }

    private func line(_ id: String, _ codes: [String], distance: Double = 1,
                      operatorName: String = "Operator") -> [String: Any] {
        ["id": id, "name": id, "operator": operatorName, "rank": 3, "kind": "jr_conventional",
         "stations": codes.enumerated().map { [$0.element, $0.element, Double($0.offset), 0] as [Any] },
         "segments": (0..<(codes.count - 1)).map {
             [distance, 0, [[Double($0), 0], [Double($0 + 1), 0]]] as [Any]
         }]
    }

    private func fixture(_ lines: [[String: Any]]) throws -> CompactPackage {
        let data = try JSONSerialization.data(withJSONObject: [
            "format": "compact-v1", "version": "test", "country": "jp", "lines": lines])
        return try JSONDecoder().decode(CompactPackage.self, from: data)
    }
}


extension LocalJourneySearchTests {
    @Test("Endpoint hints constrain first and last edges within the bounded search")
    func endpointHints() throws {
        let package = try fixture([
            line("start", ["O", "J"]), line("wrong-start", ["O", "K"]),
            line("wrong-end", ["J", "D"]), line("finish", ["K", "D"], distance: 5),
            line("beyond", ["D", "K"])])
        // Explicit fixture continuations keep this test about endpoint hints,
        // independently of shared-code/operator physical permission.
        let surveyed = ["start>wrong-end@J", "wrong-start>finish@K",
                        "wrong-end>beyond@D", "beyond>finish@K"]
        func reviewed(_ from: CompactPackage.Line, _ to: CompactPackage.Line, _ code: String) -> Bool {
            surveyed.contains(from.id + ">" + to.id + "@" + code)
        }
        let baseline = LocalJourneySearch.search(package: package, originCode: "O", destinationCode: "D", continuation: reviewed)
        let explicitNil = LocalJourneySearch.search(package: package, originCode: "O", destinationCode: "D",
            continuation: reviewed, originLineIDs: nil, destinationLineIDs: nil)
        #expect(explicitNil.choices == baseline.choices)
        #expect(explicitNil.isTruncated == baseline.isTruncated)
        let hinted = LocalJourneySearch.search(package: package, originCode: "O", destinationCode: "D",
            maximumChoices: 1, continuation: reviewed, originLineIDs: ["start"], destinationLineIDs: ["finish"])
        #expect(hinted.choices.first?.lineIDs == ["start", "wrong-end", "beyond", "finish"])
        #expect(hinted.choices.first?.stations.map(\.code) == ["O", "J", "D", "K", "D"])
        #expect(LocalJourneySearch.search(package: package, originCode: "O", destinationCode: "D",
            maximumChoices: 1, continuation: reviewed, originLineIDs: ["start"], destinationLineIDs: ["finish"]).choices == hinted.choices)
        #expect(LocalJourneySearch.search(package: package, originCode: "O", destinationCode: "D",
            continuation: reviewed, originLineIDs: []).choices.isEmpty)
        #expect(LocalJourneySearch.search(package: package, originCode: "O", destinationCode: "D",
            continuation: reviewed, destinationLineIDs: []).choices.isEmpty)
    }
}
