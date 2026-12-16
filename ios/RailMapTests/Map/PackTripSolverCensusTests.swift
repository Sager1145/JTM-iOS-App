import Foundation
import RailCore
import Testing
import TransitCore

@testable import RailMap

@MainActor
@Suite(.serialized)
struct PackTripSolverCensusTests {
    @Test("Pack solver census over bundled system trips",
          .enabled(if: ProcessInfo.processInfo.environment["PACK_TRIP_SOLVER_CENSUS"] == "1"))
    func census() async throws {
        let fixture = SystemTripsMetalCompileTests()
        let trains = try fixture.sampleTrains()
        try #require(Set(trains.map(\.id)).count == trains.count)
        var total = 0
        var sampleCount = 0
        for (country, name) in [("jp", "japan"), ("tw", "taiwan"), ("hk", "hk"), ("mo", "mo")] {
            let rows = trains.filter { $0.region == country }
            try #require(!rows.isEmpty)
            sampleCount += rows.count
            let tables = try fixture.tripPack(named: name)
            func run(hints: Bool) -> (trips: [String: CompiledTrip], legs: [String: PackTripLegOutcome]) {
                let solver = PackTripSolver(tables: tables, region: country, hintsEnabled: hints)
                var trips: [String: CompiledTrip] = [:]
                var legs: [String: PackTripLegOutcome] = [:]
                var diagnostics: [String: Int] = [:]
                let began = Date()
                for train in rows {
                    let (outcome, results) = solver.compile(train: train)
                    switch outcome {
                    case .trip(let trip): trips[train.id] = trip
                    case .diagnostic(let diagnostic): diagnostics[diagnostic.reason, default: 0] += 1
                    }
                    for leg in results { legs["\(train.id)/\(leg.legIndex)"] = leg }
                }
                let ms = Date().timeIntervalSince(began) * 1000 / Double(rows.count)
                let stats = solver.snapshotCounters()
                print("[PackCensus] \(country) hints=\(hints) emitted=\(trips.count)/\(rows.count) ms/trip=\(ms) edges=\(stats.graphEdges) graphMs=\(stats.graphBuildMs) failures=\(stats.legsByFailure) diagnostics=\(diagnostics)")
                return (trips, legs)
            }
            let on = run(hints: true)
            let off = run(hints: false)
            var changed = 0
            for key in Set(on.legs.keys).union(off.legs.keys).sorted() {
                let before = off.legs[key]
                let after = on.legs[key]
                guard before?.codes != after?.codes || before?.reason != after?.reason else { continue }
                changed += 1
                print("[PackCensus] hint \(country) \(key) \(before?.method ?? "missing")->\(after?.method ?? "missing") \(after?.notes ?? []) \(after?.reason ?? "")")
            }
            let lost = Set(off.trips.keys).subtracting(on.trips.keys)
            #expect(lost.isEmpty)
            if country == "jp" {
                #expect(on.trips.count == 256)
                #expect(on.trips.values.allSatisfy { !$0.refs.isEmpty && $0.gaps.isEmpty })
            }
            print("[PackCensus] \(country) changedLegs=\(changed)")
            total += on.trips.count
        }
        #expect(sampleCount == trains.count)
        #expect(total >= 250)
    }
}

