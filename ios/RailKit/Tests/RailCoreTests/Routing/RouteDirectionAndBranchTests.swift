import Foundation
import Testing
@testable import RailCore

struct RouteDirectionAndBranchTests {
    @Test("Recorded direction uniquely selects the up or down alignment", arguments: [false, true])
    func directedRoute(reverse: Bool) throws {
        let package = try fixture([
            line("a", ["A", "B"], direction: "up"),
            line("c", ["A", "C", "B"], direction: "down"),
        ])
        let original = RailwayRouteEditing.preparing(train(reverse ? ["B", "A"] : ["A", "B"]))
        let result = RecordedRouteAdmission.search(in: original, package: package)
        #expect(result.choices.count == 1)
        #expect(result.isTruncated == false)
        #expect(result.topologyIsComplete == false)
        #expect(result.directionIsKnown)
        #expect(result.isUniqueWithinPackage)
        let choice = try #require(RecordedRouteAdmission.uniqueChoice(for: result))
        #expect(choice.lineIDs == [reverse ? "c" : "a"])
        #expect(choice.stations.map(\.code) == (reverse ? ["B", "C", "A"] : ["A", "B"]))
        let plan = try #require(RailwayRouteEditing.plan(train: original, choice: choice))
        #expect(plan.requiresConfirmation == false)
        #expect(plan.insertedStops.count == (reverse ? 1 : 0))
        if reverse {
            let passing = try #require(plan.insertedStops.first)
            #expect(passing.n02StationCode == "C")
            #expect(passing.stopType == "pass_through")
            #expect(passing.arrival == nil && passing.departure == nil)
            #expect(passing.actualArrival == nil && passing.actualDeparture == nil)
            #expect(RailwayRouteEditing.isUntouchedGenerated(passing))
        }
        #expect(plan.undo.restore(in: plan.updatedTrain) == original)
    }

    @Test("Every bidirectional branch remains a user choice", arguments: [2, 3], [false, true])
    func branches(count: Int, reverse: Bool) throws {
        let rows = [line("a", ["A", "B"]), line("b", ["A", "D", "B"]),
                    line("third", ["A", "E", "B"])]
        let result = RecordedRouteAdmission.search(in: train(reverse ? ["B", "A"] : ["A", "B"]),
            package: try fixture(Array(rows.prefix(count))))
        #expect(result.choices.count == count)
        #expect(Set(result.choices.flatMap(\.lineIDs)) == Set(rows.prefix(count).compactMap { $0["id"] as? String }))
        #expect(result.isTruncated == false)
        #expect(result.hasAmbiguity)
        #expect(RecordedRouteAdmission.uniqueChoice(for: result) == nil)
    }

    @Test("Unknown train direction and truncated searches cannot auto-complete")
    func incompleteEvidence() throws {
        let package = try fixture([line("a", ["A", "B"]), line("b", ["A", "D", "B"])])
        let limited = RecordedRouteAdmission.search(in: train(["A", "B"]), package: package, maximumChoices: 1)
        #expect(limited.choices.count == 1)
        #expect(limited.isTruncated)
        #expect(RecordedRouteAdmission.uniqueChoice(for: limited) == nil)
        let unknown = LocalJourneySearch.search(package: try fixture([line("a", ["A", "B"])]),
            originCode: "A", destinationCode: "B")
        #expect(unknown.isUniqueWithinPackage)
        #expect(unknown.directionIsKnown == false)
        #expect(RecordedRouteAdmission.uniqueChoice(for: unknown) == nil)
        #expect(RecordedRouteAdmission.uniqueChoice(for: RecordedRouteAdmission.search(in: train(["A", "missing"]), package: package)) == nil)
    }

    @Test("Hakodate to Mori admission does not switch onto the Fujishiro row without a reviewed junction; reverse cannot either")
    func hakodateDirection() throws {
        let source = try PortFixtures.package(country: "jp")
        let mainID = "jp-北海道旅客鉄道-函館線"
        let fujishiroID = mainID + "-p1"
        let package = CompactPackage(format: source.format, version: source.version, country: source.country,
            lines: source.lines.filter { $0.id == mainID || $0.id == mainID + "-2" || $0.id == fujishiroID })
        let fujishiro = try #require(package.lines.first { $0.id == fujishiroID })
        #expect(fujishiro.stations.map(\.name) == ["七飯", "大沼"])
        #expect(RailwayDirection.allowedDirections(for: fujishiro, intervalIndex: 0) == [1])
        let down = RecordedRouteAdmission.search(in: train(["000455", "000420"]), package: package)
        let up = RecordedRouteAdmission.search(in: train(["000420", "000455"]), package: package)
        // 8c332340b removed LocalJourneySearch's transferAllowed fallback, so admission can no
        // longer switch 函館線 -> 函館線-p1 at 七飯/大沼 without a reviewed junction (accepted).
        #expect(down.choices.allSatisfy { $0.lineIDs.contains(fujishiroID) == false })
        #expect(up.choices.isEmpty == false)
        #expect(up.choices.allSatisfy { $0.lineIDs.contains(fujishiroID) == false })
        // The source leaves the main pairing unassigned and omits 仁山.
        // Do not manufacture a one-way main alignment or the missing station.
    }

    private func train(_ codes: [String]) -> Train {
        Train(id: "direction-test", number: "Test", origin: codes.first!, destination: codes.last!,
              stops: codes.map { Stop(name: $0, n02StationCode: $0) })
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
