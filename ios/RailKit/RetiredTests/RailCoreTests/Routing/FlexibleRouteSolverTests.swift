import Foundation
import Testing
import RailCore

/// Standalone tests for the additive flexible solver. Fixtures mirror
/// `RideRouteResolutionTests` (compact-package rows decoded into a
/// `RouteNetwork`), generalised to three lines: two parallel A…D chains with
/// different surveyed bends (line-1 shorter) and one disconnected line.
struct FlexibleRouteSolverTests {
    private let a = Coordinate(lon: 139, lat: 35)
    private let b = Coordinate(lon: 139.02, lat: 35)
    private let c = Coordinate(lon: 139.03, lat: 35)
    private let d = Coordinate(lon: 139.04, lat: 35)
    private let x = Coordinate(lon: 140, lat: 35)
    private let y = Coordinate(lon: 140.01, lat: 35)

    private let line1 = "line-1"
    private let line2 = "line-2"

    // MARK: - 1. insertVia splits one section into two proven sub-solutions

    @Test("insertVia splits a section into two proven sub-solutions with continuous anchors")
    func insertViaSplitsSection() throws {
        let context = try makeContext()
        let trip = TripProblem(sections: [problem("A", "C")])
        let (split, affected) = trip.insertVia(section: 0, viaStation: ref("B"))

        #expect(affected == 0..<2)
        #expect(split.sections.count == 2)
        #expect(split.sections.map { [$0.fromRef.code, $0.toRef.code] } == [["A", "B"], ["B", "C"]])
        #expect(split.validateAnchors().isEmpty)

        let solutions = FlexibleRouteSolver.resolve(split, context: context)
        #expect(solutions.count == 2)
        #expect(solutions.allSatisfy { $0.status == .proven })
        #expect(solutions[0].toRef.matches(solutions[1].fromRef))
        #expect(solutions.flatMap(\.intervals).map(\.lineID) == [line1, line1])
        #expect(solutions.allSatisfy { $0.lengthCm > 0 })
    }

    @Test("A problem-level via is honoured by the search itself")
    func problemViaIsHonoured() throws {
        let context = try makeContext()
        var section = problem("A", "C")
        section.via = [ref("B")]
        let solutions = FlexibleRouteSolver.resolve(
            TripProblem(sections: [section]), context: context)

        #expect(solutions.first?.status == .proven)
        #expect(solutions.first?.intervals.map(\.code) == ["\(line1)@A:B", "\(line1)@B:C"])
    }

    // MARK: - 2. removeSection splices and re-solves the merged problem

    @Test("removeSection splices neighbours into one proven merged problem")
    func removeSectionSplices() throws {
        let context = try makeContext()
        var first = problem("A", "B")
        first.hardLineIDs = [line1]
        var last = problem("C", "D")
        last.hardLineIDs = [line1, line2]
        let trip = TripProblem(sections: [first, problem("B", "C"), last])

        let (spliced, affected) = trip.removeSection(at: 1)
        #expect(affected == 0..<1)
        #expect(spliced.sections.count == 1)
        #expect(spliced.validateAnchors().isEmpty)
        let merged = try #require(spliced.sections.first)
        #expect(merged.fromRef.code == "A")
        #expect(merged.toRef.code == "D")
        // Documented merge rule: hard whitelists intersect when both present.
        #expect(merged.hardLineIDs == [line1])
        // Original must-pass anchors are preserved.
        #expect(merged.via.map(\.code) == ["B", "C"])

        let solutions = FlexibleRouteSolver.resolve(spliced, context: context)
        #expect(solutions.count == 1)
        #expect(solutions.first?.status == .proven)
        #expect(solutions.first?.intervals.map(\.code)
            == ["\(line1)@A:B", "\(line1)@B:C", "\(line1)@C:D"])
    }

    // MARK: - 3. Hard line constraint

    @Test("setHardLines excluding the default line uses the other line, never a wrong-line proof")
    func hardLinesExcludeDefault() throws {
        let context = try makeContext()
        let trip = TripProblem(sections: [problem("A", "C")])
        let baseline = FlexibleRouteSolver.resolve(trip, context: context)
        #expect(baseline.first?.status == .proven)
        #expect(baseline.first?.intervals.allSatisfy { $0.lineID == line1 } == true)

        let (constrained, affected) = trip.setHardLines(section: 0, lineIDs: [line2])
        #expect(affected == 0..<1)
        let solutions = FlexibleRouteSolver.resolve(constrained, context: context)
        #expect(solutions.first?.status == .proven)
        #expect(solutions.first?.intervals.map(\.lineID) == [line2, line2])

        let (impossible, _) = trip.setHardLines(section: 0, lineIDs: ["no-such-line"])
        let gap = FlexibleRouteSolver.resolve(impossible, context: context)
        #expect(gap.first?.status == .gap)
        #expect(gap.first?.intervals.isEmpty == true)
    }

    // MARK: - 4. Forced

    @Test("setForced(true) is an immediate gap; forced=false restores the proof")
    func forcedIsGap() throws {
        let context = try makeContext()
        let trip = TripProblem(sections: [problem("A", "C")])

        let (forced, affected) = trip.setForced(section: 0, forced: true)
        #expect(affected == 0..<1)
        let gap = FlexibleRouteSolver.resolve(forced, context: context)
        #expect(gap.first?.status == .gap)
        #expect(gap.first?.intervals.isEmpty == true)
        #expect(gap.first?.lengthCm == 0)

        let (restored, _) = forced.setForced(section: 0, forced: false)
        let proven = FlexibleRouteSolver.resolve(restored, context: context)
        #expect(proven.first?.status == .proven)
        #expect((proven.first?.lengthCm ?? 0) > 0)
    }

    // MARK: - 5. Alternatives

    @Test("Divergent parallel chains yield deduped alternatives sorted by length, first is the choice")
    func alternativesDedupedSorted() throws {
        let context = try makeContext()
        let solutions = FlexibleRouteSolver.resolve(
            TripProblem(sections: [problem("A", "C")]), context: context)
        let solution = try #require(solutions.first)

        #expect(solution.status == .proven)
        #expect(solution.alternatives.count >= 2)
        let sequences = solution.alternatives.map { $0.intervals.map(\.code) }
        #expect(Set(sequences).count == sequences.count)
        let lengths = solution.alternatives.map(\.lengthCm)
        #expect(lengths == lengths.sorted())
        let first = try #require(solution.alternatives.first)
        #expect(first.intervals == solution.intervals)
        #expect(first.lengthCm == solution.lengthCm)
        #expect(first.status == .proven)
        // The shorter parallel chain is the chosen one.
        #expect(solution.intervals.allSatisfy { $0.lineID == line1 })
        #expect(solution.alternatives.contains { $0.intervals.allSatisfy { $0.lineID == line2 } })
    }

    @Test("Authored codes are authoritative when they certify")
    func authoredCodesCertify() throws {
        let context = try makeContext()
        var section = problem("A", "C")
        section.authoredIntervalCodes = ["\(line2)@A:B", "\(line2)@B:C"]
        let solutions = FlexibleRouteSolver.resolve(
            TripProblem(sections: [section]), context: context)

        #expect(solutions.first?.status == .proven)
        #expect(solutions.first?.intervals.map(\.lineID) == [line2, line2])
        #expect(solutions.first?.alternatives.count == 2)
    }

    @Test("Uncertifiable authored codes gap the section with no resolver/search fallback")
    func uncertifiedAuthoredIsGapNoFallback() throws {
        let context = try makeContext()
        // Each case would otherwise prove A→C (line-1 chain exists); authored
        // codes are ground truth, so a broken authored chain must gap instead
        // of falling through (mirrors PackTripSolver authoredPathBroken).
        let cases: [[String]] = [
            ["\(line1)@A:Z"],                                  // unknown code / endpoint
            ["\(line1)@A:B", "\(line1)@A:C"],                  // non-contiguous (A≠B join)
            ["\(line1)@A:B"],                                  // ends at B, section ends at C
        ]
        for codes in cases {
            var section = problem("A", "C")
            section.authoredIntervalCodes = codes
            let solutions = FlexibleRouteSolver.resolve(
                TripProblem(sections: [section]), context: context)
            #expect(solutions.first?.status == .gap)
            #expect(solutions.first?.intervals.isEmpty == true)
            #expect(solutions.first?.lengthCm == 0)
        }

        // Authored chain certifies geometrically but conflicts with a hard
        // line filter: verification fails, so gap — never a line-1 substitute.
        var conflict = problem("A", "C")
        conflict.authoredIntervalCodes = ["\(line2)@A:B", "\(line2)@B:C"]
        conflict.hardLineIDs = [line1]
        let conflictSolutions = FlexibleRouteSolver.resolve(
            TripProblem(sections: [conflict]), context: context)
        #expect(conflictSolutions.first?.status == .gap)
        #expect(conflictSolutions.first?.intervals.isEmpty == true)
    }

    // MARK: - 6. Incremental reuse

    @Test("Incremental resolve reuses untouched sections and re-solves the changed one")
    func incrementalReuse() throws {
        let context = try makeContext()
        let trip = TripProblem(sections: [problem("A", "B"), problem("B", "C"), problem("C", "D")])
        let before = FlexibleRouteSolver.resolve(trip, context: context)
        #expect(before.allSatisfy { $0.status == .proven })

        let (changed, affected) = trip.setHardLines(section: 1, lineIDs: [line2])
        #expect(affected == 1..<2)
        let after = FlexibleRouteSolver.resolve(
            changed, previous: before, affected: affected, context: context)

        #expect(after.count == 3)
        #expect(after[0] == before[0])
        #expect(after[2] == before[2])
        #expect(after[1] != before[1])
        #expect(after[1].intervals.map(\.lineID) == [line2])

        // Identity mismatch alone (empty affected range) also forces a re-solve.
        let sneaky = FlexibleRouteSolver.resolve(
            changed, previous: before, affected: 0..<0, context: context)
        #expect(sneaky[0] == before[0])
        #expect(sneaky[1].intervals.map(\.lineID) == [line2])
        #expect(sneaky[2] == before[2])
    }

    @Test("replaceSection and insertSection report their affected ranges")
    func replaceAndInsertRanges() throws {
        let trip = TripProblem(sections: [problem("A", "B"), problem("B", "C")])
        let (replaced, replaceRange) = trip.replaceSection(at: 1, with: problem("B", "D"))
        #expect(replaceRange == 1..<2)
        #expect(replaced.sections.map { [$0.fromRef.code, $0.toRef.code] } == [["A", "B"], ["B", "D"]])

        let (inserted, insertRange) = trip.insertSection(at: 1, problem: problem("B", "B2"))
        #expect(insertRange == 1..<2)
        #expect(inserted.sections.count == 3)
    }

    // MARK: - 7. Fail-closed behaviour

    @Test("Unconnected stations are a gap: no proven path, no invented interval")
    func unconnectedIsGap() throws {
        let context = try makeContext()
        let solutions = FlexibleRouteSolver.resolve(
            TripProblem(sections: [problem("A", "X")]), context: context)

        #expect(solutions.first?.status == .gap)
        #expect(solutions.first?.intervals.isEmpty == true)
        #expect(solutions.first?.lengthCm == 0)
    }

    @Test("Hard institution filters are never softened into a through-proof")
    func institutionExclusionFailsClosed() throws {
        let context = try makeContext()

        var excluded = problem("A", "C")
        excluded.excludedInstitutions = [1, 2]
        let excludedSolutions = FlexibleRouteSolver.resolve(
            TripProblem(sections: [excluded]), context: context)
        #expect(excludedSolutions.first?.status == .gap)
        #expect(excludedSolutions.first?.intervals.isEmpty == true)

        // Institution 2 only, but pinned to the institution-1 line: conflict is a gap.
        var conflict = problem("A", "C")
        conflict.hardInstitutions = [2]
        conflict.hardLineIDs = [line1]
        let conflictSolutions = FlexibleRouteSolver.resolve(
            TripProblem(sections: [conflict]), context: context)
        #expect(conflictSolutions.first?.status == .gap)

        // Institution 2 only, unpinned: the institution-2 line proves it.
        var pinned = problem("A", "C")
        pinned.hardInstitutions = [2]
        let pinnedSolutions = FlexibleRouteSolver.resolve(
            TripProblem(sections: [pinned]), context: context)
        #expect(pinnedSolutions.first?.status == .proven)
        #expect(pinnedSolutions.first?.intervals.allSatisfy { $0.lineID == line2 } == true)
    }

    @Test("A soft preference that cannot be honoured yields unproven, hard filters intact")
    func unhonouredSoftPreferenceIsUnproven() throws {
        let context = try makeContext()
        var section = problem("A", "C")
        section.hardLineIDs = [line1]
        section.preferredLineIDs = [line2]
        let solutions = FlexibleRouteSolver.resolve(
            TripProblem(sections: [section]), context: context)

        #expect(solutions.first?.status == .unproven)
        #expect(solutions.first?.intervals.allSatisfy { $0.lineID == line1 } == true)
    }

    // MARK: - 8. Anchor validation

    @Test("validateAnchors reports the break index and stays silent when continuous")
    func anchorValidation() {
        let broken = TripProblem(sections: [problem("A", "B"), problem("C", "D")])
        let diagnostics = broken.validateAnchors()
        #expect(diagnostics.count == 1)
        #expect(diagnostics.first?.contains("section 1") == true)

        let continuous = TripProblem(sections: [
            problem("A", "B"), problem("B", "C"), problem("C", "D"),
        ])
        #expect(continuous.validateAnchors().isEmpty)
    }

    // MARK: - Fixtures (mirroring RideRouteResolutionTests.network)

    private func ref(_ code: String) -> StationRef { StationRef(code: code) }

    private func problem(_ from: String, _ to: String) -> SectionProblem {
        SectionProblem(fromRef: ref(from), toRef: ref(to), date: "2026-07-01")
    }

    private func makeContext() throws -> FlexibleRouteSolver.Context {
        let network = try makeNetwork()
        let institutions: [String: UInt16] = [line1: 1, line2: 2, "line-3": 3]
        return FlexibleRouteSolver.Context(
            network: network,
            institutionForLineID: { institutions[$0] })
    }

    private func makeNetwork() throws -> RouteNetwork {
        let bend1AB = Coordinate(lon: 139.01, lat: 35.0008)
        let bend1BC = Coordinate(lon: 139.025, lat: 35.0008)
        let bend1CD = Coordinate(lon: 139.035, lat: 35.0008)
        let bend2AB = Coordinate(lon: 139.01, lat: 34.998)
        let bend2BC = Coordinate(lon: 139.025, lat: 34.998)
        return RouteNetwork(lines: [
            try line(id: line1, name: "Rail One", operatorName: "Operator One",
                     stations: [("A", a), ("B", b), ("C", c), ("D", d)],
                     segments: [[a, bend1AB, b], [b, bend1BC, c], [c, bend1CD, d]]),
            try line(id: line2, name: "Rail Two", operatorName: "Operator Two",
                     stations: [("A", a), ("B", b), ("C", c)],
                     segments: [[a, bend2AB, b], [b, bend2BC, c]]),
            try line(id: "line-3", name: "Rail Three", operatorName: "Operator Three",
                     stations: [("X", x), ("Y", y)],
                     segments: [[x, y]]),
        ])
    }

    private func line(
        id: String, name: String, operatorName: String,
        stations: [(code: String, coordinate: Coordinate)],
        segments: [[Coordinate]]
    ) throws -> RouteNetwork.Line {
        let row: [String: Any] = [
            "id": id, "name": name, "operator": operatorName, "rank": 3,
            "stations": stations.map { [$0.code, $0.code, $0.coordinate.lon, $0.coordinate.lat] as [Any] },
            "segments": segments.map { [1, 0, $0.map { [$0.lon, $0.lat] }] as [Any] },
        ]
        let compact = try JSONDecoder().decode(
            CompactPackage.Line.self,
            from: JSONSerialization.data(withJSONObject: row))
        let intervals = RailIntervalCodes.intervals(for: compact)
        return RouteNetwork.Line(
            lineId: id, name: name, operator: operatorName, isLoop: false,
            alignmentDirection: nil, parts: segments, intervals: intervals,
            compactLine: compact)
    }
}
