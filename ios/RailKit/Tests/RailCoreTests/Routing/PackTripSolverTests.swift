import Foundation
import Testing
@testable import RailCore

/// Synthetic-table tests for the pack-native solver: every leg-solve
/// attempt (authored / manual / similarity-restricted / unrestricted),
/// era windows, assembly rules mirrored from the adapter, and the
/// similarity hint layer.
struct PackTripSolverTests {
    // MARK: fixtures

    private func stop(_ name: String, code: String? = nil, type: String = "passenger_stop",
                      ride: Bool = true, arr: String? = nil, dep: String? = nil) -> Stop {
        Stop(name: name, n02StationCode: code ?? name, arrival: arr, departure: dep,
             stopType: type, rideSegment: ride)
    }

    private func section(from: String, to: String, lineNames: [String]? = nil,
                         operatorNames: [String]? = nil, lineIDs: [String]? = nil,
                         codes: [String]? = nil, trackPreference: TrackPreference? = nil) -> RouteSection {
        RouteSection(from: from, to: to, fromN02StationCode: from, toN02StationCode: to,
                     lineNames: lineNames, operatorNames: operatorNames,
                     lineIDs: lineIDs, sectionCodes: codes, trackPreference: trackPreference)
    }

    private func train(id: String = "t1", stops: [Stop], sections: [RouteSection] = [],
                       number: String = "Local", company: String? = nil,
                       date: String? = "2026-07-01", policy: RoutePolicy? = nil) -> Train {
        Train(id: id, date: date, number: number, company: company,
              origin: stops.first?.name ?? "", destination: stops.last?.name ?? "",
              routePolicy: policy,
              routeSections: sections.isEmpty ? nil : sections,
              stops: stops, region: "jp")
    }

    private func requireTrip(_ outcome: CompiledTripOutcome,
                             _ source: SourceLocation = #_sourceLocation) throws -> CompiledTrip {
        switch outcome {
        case .trip(let trip): return trip
        case .diagnostic(let diagnostic):
            Issue.record("expected trip, got diagnostic \(diagnostic.reason)", sourceLocation: source)
            throw TestError.expectedTrip(diagnostic.reason)
        }
    }

    private enum TestError: Error { case expectedTrip(String) }

    /// One interval edge: registers chain, lengths, endpoint platforms.
    private func edge(_ t: StubTables, _ code: String, _ slot: Int32, _ line: Int32,
                      _ start: Int32, _ end: Int32, from: Int32, to: Int32,
                      length: Int32? = nil) {
        t.codes.append(code)
        t.chains[code] = [SectionChainPiece(slot: slot, line: line, startCm: start, endCm: end)]
        t.lengths[slot] = length ?? (max(abs(start), abs(end)) + 5000)
        t.platforms[from, default: []].append((slot: slot, line: line, offCm: start))
        t.platforms[to, default: []].append((slot: slot, line: line, offCm: end))
    }

    /// Multi-piece interval edge (chain pieces in stored A→B direction).
    private func edgePieces(_ t: StubTables, _ code: String,
                            _ pieces: [(slot: Int32, line: Int32, start: Int32, end: Int32)],
                            from: Int32, to: Int32) {
        t.codes.append(code)
        t.chains[code] = pieces.map {
            SectionChainPiece(slot: $0.slot, line: $0.line, startCm: $0.start, endCm: $0.end)
        }
        let maxOff = pieces.map { max($0.start, $0.end) }.max() ?? 0
        for piece in pieces { t.lengths[piece.slot] = maxOff + 5000 }
        t.platforms[from, default: []].append(
            (slot: pieces[0].slot, line: pieces[0].line, offCm: pieces[0].start))
        t.platforms[to, default: []].append(
            (slot: pieces[pieces.count - 1].slot, line: pieces[pieces.count - 1].line,
             offCm: pieces[pieces.count - 1].end))
    }

    /// Real map-point fallback for a lon/lat (straight-line suspect tests).
    private func fallbackMP(_ lon: Double, _ lat: Double) -> (x: Double, y: Double) {
        let point = StrokeProjection.point(Coordinate(lon: lon, lat: lat))
        return (point.x, point.y)
    }

    @Test("Haruka and Kuroshio use one Osaka platform in both directions while local trains stay on the surface")
    func osakaPlatforms() throws {
        let t = StubTables()
        t.ords = ["006911": 1, "007068": 2, "007091": 3]
        let main = "jp-西日本旅客鉄道-東海道線"
        let loop = "jp-西日本旅客鉄道-大阪環状線"
        let freight = main + "-2"
        t.lineInts = [main: 486, freight: 486, loop: 471]
        for (line, slot, length) in [(main, 10, 3000), (freight, 11, 4000)] {
            edge(t, line + "@006911:007068", Int32(slot), 486, 0, Int32(length), from: 1, to: 2)
        }
        edge(t, loop + "@007068:007091", 12, 471, 0, 1200, from: 2, to: 3)
        edge(t, freight + "@007068:007091", 13, 486, 0, 1000, from: 2, to: 3)
        let solver = PackTripSolver(tables: t, region: "jp")
        let calls = [stop("新大阪", code: "006911"), stop("大阪", code: "007068"), stop("福島", code: "007091")]
        for stops in [calls, Array(calls.reversed())] {
            for service in ["はるか38号", "くろしお12号"] {
                let trip = try requireTrip(solver.compile(train: train(stops: stops, number: service)))
                #expect(trip.gaps.isEmpty)
                try #require(trip.refs.map(\.sec) == (stops.first == calls.first ? [11, 13] : [13, 11]))
                #expect(trip.refs[0].endStation == 2)
                #expect(trip.refs[1].startStation == 2)
            }
        }
        let local = try requireTrip(solver.compile(train: train(stops: Array(calls.prefix(2)), number: "新快速")))
        #expect(local.refs.map(\.sec) == [10])
    }

    // MARK: pivot tests

    @Test("Direct interval emits one ref with leg-end station stamps")
    func directInterval() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2]
        edge(t, "jp-Op-Red@A:B", 10, 501, 100, 4000, from: 1, to: 2)
        t.lineInts = ["jp-Op-Red": 501]
        t.fallbacks = [1: (1000, 2000), 2: (3000, 4000)]
        let solver = PackTripSolver(tables: t, region: "jp")
        let trip = try requireTrip(solver.compile(train: train(stops: [
            stop("A", type: "origin"), stop("B", type: "destination"),
        ])))
        #expect(trip.refs == [CompiledRef(sec: 10, startCm: 100, endCm: 4000, n02Line: 501,
                                          startStation: 1, endStation: 2)])
        #expect(trip.stops.map(\.role) == [0, 1])
        #expect(trip.gaps.isEmpty)
        #expect(trip.bounds.minX <= 1000)
    }

    @Test("Reversed travel swaps piece cm and reverses stamp order")
    func reversedTravel() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2]
        edge(t, "jp-Op-Red@A:B", 10, 501, 100, 4000, from: 1, to: 2)
        let solver = PackTripSolver(tables: t, region: "jp")
        let trip = try requireTrip(solver.compile(train: train(stops: [
            stop("B", type: "origin"), stop("A", type: "destination"),
        ])))
        #expect(trip.refs == [CompiledRef(sec: 10, startCm: 4000, endCm: 100, n02Line: 501,
                                          startStation: 2, endStation: 1)])
    }

    @Test func editorCorridorStaysOnLongerSideOfLoop() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2, "C": 3]
        t.lineInts = ["jp-Op-Loop": 501]
        edge(t, "jp-Op-Loop@A:B", 10, 501, 0, 4000, from: 1, to: 2)
        edge(t, "jp-Op-Loop@B:C", 11, 501, 0, 4000, from: 2, to: 3)
        edge(t, "jp-Op-Loop@A:C", 12, 501, 0, 1000, from: 1, to: 3)
        var via = stop("B", type: "pass_through")
        via.routeEditing = .init(generatedBy: "railway-route:true:1:B:B")
        let input = train(stops: [stop("A", type: "origin"), via, stop("C", type: "destination")],
                          sections: [section(from: "A", to: "B"), section(from: "B", to: "C")])
        let trip = try requireTrip(PackTripSolver(tables: t, region: "jp").compile(train: input))
        #expect(trip.refs.map(\.sec) == [10, 11])
        #expect(trip.stops.map(\.role) == [0, 1])
    }

    @Test func shinkansenCannotFallThroughToShorterConventionalTrack() throws {
        let tables = StubTables()
        tables.ords = ["A": 1, "B": 2]
        edge(tables, "jp-Op-在来線@A:B", 20, 502, 0, 1000, from: 1, to: 2)
        edge(tables, "jp-Op-東海道新幹線@A:B", 10, 501, 0, 4000, from: 1, to: 2)
        tables.lineInts = ["jp-Op-在来線": 502, "jp-Op-東海道新幹線": 501]
        let solver = PackTripSolver(tables: tables, region: "jp")
        var ride = train(stops: [stop("A", type: "origin"), stop("B", type: "destination")])
        ride.trainType = "新幹線"
        let trip = try requireTrip(solver.compile(train: ride))
        #expect(trip.refs.map(\.sec) == [10])
    }

    @Test("Manual lineIDs choose the hinted line over a shorter rival")
    func manualLineHint() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2]
        edge(t, "jp-Other-Blue@A:B", 20, 502, 0, 1000, from: 1, to: 2)
        edge(t, "jp-Op-Red@A:B", 10, 501, 0, 4000, from: 1, to: 2)
        t.lineInts = ["jp-Other-Blue": 502, "jp-Op-Red": 501]
        let solver = PackTripSolver(tables: t, region: "jp")
        let (outcome, legs) = solver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("B", type: "destination")],
            sections: [section(from: "A", to: "B", lineIDs: ["jp-Op-Red"])]))
        let trip = try requireTrip(outcome)
        #expect(trip.refs.map(\.sec) == [10])
        #expect(legs.first?.method == "manualLineIDs")
    }

    @Test("Unrestricted transfer: equal cm prefers fewer transfers; cheaper transfer path wins when shorter overall")
    func transferCosts() throws {
        // Equal cm: direct (0 transfers) beats via-C (1 transfer).
        let t1 = StubTables()
        t1.ords = ["A": 1, "B": 2, "C": 3]
        edge(t1, "jp-Op-L1@A:B", 10, 501, 0, 5000, from: 1, to: 2)
        edge(t1, "jp-Op-L1@A:C", 11, 501, 0, 2500, from: 1, to: 3)
        edge(t1, "jp-Op-L2@B:C", 11, 502, 5000, 2500, from: 2, to: 3)
        let s1 = PackTripSolver(tables: t1, region: "jp")
        let (o1, legs1) = s1.compile(train: train(stops: [
            stop("A", type: "origin"), stop("B", type: "destination")]))
        _ = try requireTrip(o1)
        #expect(legs1.first?.transfers == 0)
        #expect(legs1.first?.codes == ["jp-Op-L1@A:B"])

        // Direct cm 16000 vs via C 2500+TRANSFER_CM+2500 = 15000: transfer wins.
        let t2 = StubTables()
        t2.ords = ["A": 1, "B": 2, "C": 3]
        edge(t2, "jp-Op-L1@A:B", 10, 501, 0, 16000, from: 1, to: 2)
        edge(t2, "jp-Op-L1@A:C", 11, 501, 0, 2500, from: 1, to: 3)
        edge(t2, "jp-Op-L2@B:C", 11, 502, 5000, 2500, from: 2, to: 3)
        let s2 = PackTripSolver(tables: t2, region: "jp")
        let (o2, legs2) = s2.compile(train: train(stops: [
            stop("A", type: "origin"), stop("B", type: "destination")]))
        let trip2 = try requireTrip(o2)
        #expect(legs2.first?.transfers == 1)
        #expect(legs2.first?.codes == ["jp-Op-L1@A:C", "jp-Op-L2@B:C"])
        #expect(trip2.refs.count == 2)
    }

    @Test("A shared station ordinal cannot connect disjoint tracks")
    func disjointTracks() {
        let tables = StubTables()
        tables.ords = ["A": 1, "B": 2, "C": 3]
        let codes = ["jp-Op-L1@A:C", "jp-Op-L2@B:C"]
        edge(tables, codes[0], 11, 501, 0, 2500, from: 1, to: 3)
        edge(tables, codes[1], 12, 502, 5000, 2500, from: 2, to: 3)
        let solver = PackTripSolver(tables: tables, region: "jp")
        for authored in [nil, codes] {
            let (outcome, legs) = solver.compile(train: train(
                stops: [stop("A", type: "origin"), stop("B", type: "destination")],
                sections: [section(from: "A", to: "B", codes: authored)]))
            guard case .diagnostic = outcome else {
                Issue.record("Disjoint tracks produced a trip")
                continue
            }
            #expect(legs.first?.reason == (authored == nil ? "noConnection" : "authoredPathBroken"))
        }
    }

    @Test("Authored codes: contiguous path wins over direct; ~n suffix resolves; broken authored path fails closed")
    func authoredCodes() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2, "C": 3]
        edge(t, "jp-Op-L1@A:B", 10, 501, 0, 2000, from: 1, to: 2)
        edge(t, "jp-Op-L1@B:C", 11, 501, 0, 2000, from: 2, to: 3)
        edge(t, "jp-Op-L1@A:C", 12, 501, 0, 9000, from: 1, to: 3)
        let solver = PackTripSolver(tables: t, region: "jp")

        let (okOutcome, okLegs) = solver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("C", type: "destination")],
            sections: [section(from: "A", to: "C",
                               codes: ["jp-Op-L1@A:B", "jp-Op-L1@B:C"])]))
        let trip = try requireTrip(okOutcome)
        #expect(okLegs.first?.method == "authored")
        #expect(trip.refs.map(\.sec) == [10, 11])

        let (badOutcome, badLegs) = solver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("C", type: "destination")],
            sections: [section(from: "A", to: "C",
                               codes: ["jp-Op-L1@A:B", "jp-Op-L1@A:C"])]))
        guard case .diagnostic(let diagnostic) = badOutcome else {
            Issue.record("expected diagnostic for broken authored path"); return
        }
        #expect(diagnostic.reason == "authoredPathBroken")
        #expect(badLegs.first?.reason == "authoredPathBroken")

        // Occurrence-suffixed code: identity kept, stations stripped.
        let t2 = StubTables()
        t2.ords = ["A": 1, "B": 2]
        edge(t2, "jp-Op-L1@A:B", 10, 501, 0, 1000, from: 1, to: 2)
        edge(t2, "jp-Op-L1@A:B~2", 11, 501, 0, 3000, from: 1, to: 2)
        let s2 = PackTripSolver(tables: t2, region: "jp")
        let (o2, legs2) = s2.compile(train: train(
            stops: [stop("A", type: "origin"), stop("B", type: "destination")],
            sections: [section(from: "A", to: "B", codes: ["jp-Op-L1@A:B~2"])]))
        let trip2 = try requireTrip(o2)
        #expect(legs2.first?.method == "authored")
        #expect(trip2.refs.map(\.sec) == [11])
    }

    @Test("Disconnected leg gaps within an emitted trip; all-disconnected is a diagnostic with no refs")
    func disconnected() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2, "C": 3, "D": 4]
        edge(t, "jp-Op-L1@A:B", 10, 501, 0, 1000, from: 1, to: 2)
        edge(t, "jp-Op-L1@C:D", 11, 501, 0, 1000, from: 3, to: 4)
        t.fallbacks = [1: (0, 0), 2: (10, 10), 3: (20, 20), 4: (30, 30)]
        let solver = PackTripSolver(tables: t, region: "jp")

        let (outcome, legs) = solver.compile(train: train(stops: [
            stop("A", type: "origin"), stop("B"), stop("C"), stop("D", type: "destination"),
        ]))
        let trip = try requireTrip(outcome)
        #expect(trip.refs.count == 2)
        #expect(trip.gaps.count == 1)
        #expect(legs[1].reason == "noConnection")

        let (single, _) = solver.compile(train: train(stops: [
            stop("A", type: "origin"), stop("D", type: "destination")]))
        guard case .diagnostic(let diagnostic) = single else {
            Issue.record("expected diagnostic"); return
        }
        #expect(diagnostic.reason == "noConnection")
    }

    @Test("Era edge excluded outside its validity window, included undated and in-window")
    func eraValidityWindow() throws {
        func build() -> StubTables {
            let t = StubTables()
            t.ords = ["A": 1, "B": 2, "C": 3]
            edge(t, "jp-Op-Era@A:B", 1_000_005, 601, 0, 1000, from: 1, to: 2, length: 5000)
            edge(t, "jp-Op-L1@A:C", 10, 501, 0, 2000, from: 1, to: 3)
            edge(t, "jp-Op-L1@B:C", 11, 501, 2000, 0, from: 2, to: 3)
            t.eraWindows[1_000_005] = [(fromInt: 20200101, toInt: 20210101)]
            return t
        }
        let stops = [stop("A", type: "origin"), stop("B", type: "destination")]

        let dated = PackTripSolver(tables: build(), region: "jp")
        let (dOut, dLegs) = dated.compile(train: train(stops: stops, date: "2026-07-01"))
        _ = try requireTrip(dOut)
        #expect(dLegs.first?.codes != ["jp-Op-Era@A:B"])

        let undated = PackTripSolver(tables: build(), region: "jp")
        let (uOut, uLegs) = undated.compile(train: train(stops: stops, date: nil))
        let uTrip = try requireTrip(uOut)
        #expect(uLegs.first?.codes == ["jp-Op-Era@A:B"])
        #expect(uTrip.refs.map(\.sec) == [1_000_005])

        let inWindow = PackTripSolver(tables: build(), region: "jp")
        let (iOut, iLegs) = inWindow.compile(train: train(stops: stops, date: "2020-06-01"))
        _ = try requireTrip(iOut)
        #expect(iLegs.first?.codes == ["jp-Op-Era@A:B"])
    }

    @Test("Passes fill from leg platforms; day-break role and cross-day kind")
    func passesAndDayBreak() throws {
        let t = StubTables()
        t.ords = ["A": 11, "P": 15, "M": 16, "C": 13]
        edge(t, "jp-Op-L1@A:P", 40, 501, 100, 2500, from: 11, to: 15)
        edge(t, "jp-Op-L1@M:P", 40, 501, 4900, 2500, from: 16, to: 15)
        edge(t, "jp-Op-L1@C:M", 41, 501, 4900, 100, from: 13, to: 16)
        t.fallbacks = [11: (1000, 1000), 15: (2500, 2500), 16: (3000, 3000), 13: (5000, 5000)]
        let solver = PackTripSolver(tables: t, region: "jp")
        let trip = try requireTrip(solver.compile(train: train(stops: [
            stop("A", type: "origin", dep: "23:57"),
            stop("P", type: "pass_through", ride: false),
            stop("M", arr: "24:10", dep: "24:12"),
            stop("C", type: "destination", arr: "24:53"),
        ])))
        #expect(trip.kind == 1)
        #expect(trip.stops.map(\.role) == [0, 3, 1])
        #expect(trip.passes == [CompiledPass(station: 15, sec: 40, cm: 2500, n02Line: 501,
                                             fallbackQx: 20000, fallbackQy: 20000)])
        #expect(trip.gaps.isEmpty)
    }

    @Test("Unmapped user stop is a whole-trip diagnostic")
    func unmappedStation() throws {
        let t = StubTables()
        t.ords = ["A": 1]
        let solver = PackTripSolver(tables: t, region: "jp")
        let (outcome, _) = solver.compile(train: train(stops: [
            stop("A", type: "origin"), stop("Nowhere", code: "ZZ", type: "destination"),
        ]))
        guard case .diagnostic(let diagnostic) = outcome else {
            Issue.record("expected diagnostic"); return
        }
        #expect(diagnostic.reason == "unresolvedStation:ZZ")
    }

    // MARK: similarity layer

    @Test("Company hint selects the correct operator's parallel line over a shorter rival")
    func companySelectsOperator() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2]
        edge(t, "jp-RivalOp-Blue@A:B", 20, 502, 0, 8000, from: 1, to: 2)
        edge(t, "jp-TokaiOp-Red@A:B", 10, 501, 0, 10000, from: 1, to: 2)
        let solver = PackTripSolver(tables: t, region: "jp")
        let stops = [stop("A", type: "origin"), stop("B", type: "destination")]

        let (withCompany, legs) = solver.compile(train: train(stops: stops, company: "TokaiOp"))
        let trip = try requireTrip(withCompany)
        #expect(trip.refs.map(\.sec) == [10])
        #expect(legs.first?.method == "penalizedUnrestricted")

        let (without, legs2) = solver.compile(train: train(stops: stops))
        let trip2 = try requireTrip(without)
        #expect(trip2.refs.map(\.sec) == [20])
        #expect(legs2.first?.method == "unrestricted")
        #expect(solver.snapshotCounters().similarityRestrictedAttempts == 0)
        #expect(solver.snapshotCounters().similarityRestrictedFirstHit == 0)
    }

    @Test("Limited-express pattern selects the express line; invalid pattern date falls back to shortest")
    func expressPattern() throws {
        func build(validUntil: String?) -> (StubTables, TrainServicePatterns.Pattern) {
            let t = StubTables()
            t.ords = ["A": 1, "B": 2]
            edge(t, "jp-JROp-Express@A:B", 10, 501, 0, 12000, from: 1, to: 2)
            edge(t, "jp-JROp-Local@A:B", 20, 502, 0, 8000, from: 1, to: 2)
            let revision = TrainServicePatterns.Variants.Revision(
                revision: "1", validFrom: "2020-01-01", validUntil: nil, checkedOn: nil,
                status: .unverified,
                source: .init(type: "operator_timetable", publisher: "JR", title: "t",
                              locator: "l", accessedAt: "2026-01-01"),
                patterns: [.init(id: "v1", from: nil, to: nil, calls: [], trains: [
                    .init(direction: .down, numbers: [23])])])
            let pattern = TrainServicePatterns.Pattern(
                id: "p1", serviceId: "express-svc", name: "ExpressSvc", company: "JROp",
                label: "ExpressSvc", origin: "A", destination: "B",
                stopRefs: [.init(name: "A", sourceCode: "A"), .init(name: "B", sourceCode: "B")],
                optionalStopRefs: [], via: [], confidence: nil, source: nil,
                lines: ["Express線"], validFrom: nil, validUntil: validUntil,
                variants: .init(order: ["A", "B"], revisions: [revision]))
            return (t, pattern)
        }
        let stops = [stop("A", type: "origin"), stop("B", type: "destination")]
        func expressTrain() -> Train {
            train(stops: stops, number: "ExpressSvc 23")
        }

        let (tables, pattern) = build(validUntil: nil)
        let solver = PackTripSolver(tables: tables, region: "jp", injectedPatterns: [pattern])
        let (outcome, legs) = solver.compile(train: expressTrain())
        let trip = try requireTrip(outcome)
        #expect(trip.refs.map(\.sec) == [10])
        #expect(legs.first?.method == "similarityRestricted")
        #expect(solver.snapshotCounters().similarityRestrictedFirstHit == 1)

        let (badTables, badPattern) = build(validUntil: "2020-01-01")
        let badSolver = PackTripSolver(tables: badTables, region: "jp", injectedPatterns: [badPattern])
        let (badOutcome, badLegs) = badSolver.compile(train: expressTrain())
        let badTrip = try requireTrip(badOutcome)
        #expect(badTrip.refs.map(\.sec) == [20])
        #expect(badLegs.first?.method == "unrestricted")
    }

    @Test("Line-name variant suffix similarity-matches; zero-match falls back unrestricted with a note; matched-no-path falls through")
    func lineNameSimilarityTiers() throws {
        // Variant suffix: hint "Express線" matches jp-…-Express-p1 weakly.
        let t = StubTables()
        t.ords = ["A": 1, "B": 2, "C": 3]
        edge(t, "jp-JROp-Express-p1@A:B", 10, 501, 0, 6000, from: 1, to: 2)
        edge(t, "jp-JROp-Local@A:B", 20, 502, 0, 3000, from: 1, to: 2)
        edge(t, "jp-JROp-Local@B:C", 21, 502, 3000, 0, from: 2, to: 3)
        let solver = PackTripSolver(tables: t, region: "jp")

        let (variantOutcome, variantLegs) = solver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("B", type: "destination")],
            sections: [section(from: "A", to: "B", lineNames: ["Express線"])]))
        let variantTrip = try requireTrip(variantOutcome)
        #expect(variantTrip.refs.map(\.sec) == [10])
        #expect(variantLegs.first?.method == "similarityRestricted")

        let (zeroOutcome, zeroLegs) = solver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("B", type: "destination")],
            sections: [section(from: "A", to: "B", lineNames: ["TotallyDifferent"])]))
        let zeroTrip = try requireTrip(zeroOutcome)
        #expect(zeroTrip.refs.map(\.sec) == [20])
        #expect(zeroLegs.first?.notes.contains("userNamesNoPackMatch") == true)
        #expect(zeroLegs.first?.reason == nil)

        // Matched (Express) but no Express path A→C: restricted miss, then
        // unrestricted success — never a gap for a spelling-tier guess.
        let (fallOutcome, fallLegs) = solver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("C", type: "destination")],
            sections: [section(from: "A", to: "C", lineNames: ["Express"])]))
        let fallTrip = try requireTrip(fallOutcome)
        #expect(fallTrip.refs.map(\.sec) == [20, 21])
        #expect(fallLegs.first?.notes.contains("similarityRestrictedMiss") == true)
        #expect(fallLegs.first?.reason == nil)
    }

    @Test("Preferred operator flips a near-equal choice but loses to a big detour")
    func preferredOperatorPenalty() throws {
        func build(tokaiCm: Int32) -> StubTables {
            let t = StubTables()
            t.ords = ["A": 1, "B": 2]
            edge(t, "jp-RivalOp-Blue@A:B", 20, 502, 0, 9000, from: 1, to: 2)
            edge(t, "jp-TokaiOp-Red@A:B", 10, 501, 0, tokaiCm, from: 1, to: 2)
            return t
        }
        let stops = [stop("A", type: "origin"), stop("B", type: "destination")]
        let policy = RoutePolicy(preferredOperatorNames: ["TokaiOp"])

        let near = PackTripSolver(tables: build(tokaiCm: 10000), region: "jp")
        let (nearOut, _) = near.compile(train: train(stops: stops, policy: policy))
        #expect(try requireTrip(nearOut).refs.map(\.sec) == [10])

        let far = PackTripSolver(tables: build(tokaiCm: 40000), region: "jp")
        let (farOut, _) = far.compile(train: train(stops: stops, policy: policy))
        #expect(try requireTrip(farOut).refs.map(\.sec) == [20])
    }

    @Test("Manual lineIDs stay hard even when similarity would find a path")
    func manualLineIDsHard() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2, "X": 9]
        edge(t, "jp-JROp-Express@A:X", 10, 501, 0, 1000, from: 1, to: 9)
        edge(t, "jp-JROp-Local@A:B", 20, 502, 0, 1000, from: 1, to: 2)
        t.ords["X"] = 9
        let solver = PackTripSolver(tables: t, region: "jp")
        let (outcome, legs) = solver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("B", type: "destination")],
            sections: [section(from: "A", to: "B", lineNames: ["Local"],
                               lineIDs: ["jp-JROp-Express"])]))
        guard case .diagnostic(let diagnostic) = outcome else {
            Issue.record("expected hintRestricted diagnostic"); return
        }
        #expect(diagnostic.reason == "hintRestricted")
        #expect(legs.first?.reason == "hintRestricted")
    }

    @Test("Station identity: pattern name evidence resolves uniquely, ambiguity stays unmapped")
    func stationNameIdentity() throws {
        func build(duplicateMid: Bool) -> (StubTables, TrainServicePatterns.Pattern) {
            let t = StubTables()
            t.ords = ["A": 1, "MID": 5, "B": 2, "MID2": 6]
            edge(t, "jp-Op-L1@A:MID", 10, 501, 0, 1000, from: 1, to: 5)
            edge(t, "jp-Op-L1@B:MID", 11, 501, 1000, 0, from: 2, to: 5)
            edge(t, "jp-Op-L1@A:MID2", 12, 501, 0, 1000, from: 1, to: 6)
            edge(t, "jp-Op-L1@B:MID2", 13, 501, 1000, 0, from: 2, to: 6)
            var refs: [TrainServicePatterns.Pattern.StationRef] = [
                .init(name: "Aname", sourceCode: "A"), .init(name: "Mid", sourceCode: "MID"),
                .init(name: "Bname", sourceCode: "B"),
            ]
            if duplicateMid { refs.append(.init(name: "Mid", sourceCode: "MID2")) }
            let pattern = TrainServicePatterns.Pattern(
                id: "p1", serviceId: "svc", name: "Svc", company: "Op", label: "Svc",
                origin: "A", destination: "B", stopRefs: refs, optionalStopRefs: [],
                via: [], confidence: nil, source: nil, lines: ["L1"])
            return (t, pattern)
        }
        func trip() -> Train {
            train(stops: [
                stop("Aname", type: "origin", dep: "08:00"),
                stop("Mid", code: nil),
                stop("Bname", type: "destination", arr: "09:00"),
            ], number: "Svc 1")
        }

        let (t1, p1) = build(duplicateMid: false)
        let s1 = PackTripSolver(tables: t1, region: "jp", injectedPatterns: [p1])
        // Stop codes default to the stop name, so Mid's code is "Mid";
        // set A/B codes explicitly so overlap selects the pattern.
        var good = trip()
        good.stops[0].n02StationCode = "A"
        good.stops[2].n02StationCode = "B"
        let trip1 = try requireTrip(s1.compile(train: good))
        #expect(trip1.stops.map(\.station) == [1, 5, 2])

        let (t2, p2) = build(duplicateMid: true)
        let s2 = PackTripSolver(tables: t2, region: "jp", injectedPatterns: [p2])
        var ambiguous = trip()
        ambiguous.stops[0].n02StationCode = "A"
        ambiguous.stops[2].n02StationCode = "B"
        let (outcome, _) = s2.compile(train: ambiguous)
        guard case .diagnostic(let diagnostic) = outcome else {
            Issue.record("expected unmapped diagnostic"); return
        }
        #expect(diagnostic.reason == "unresolvedStation:Mid")
    }

    @Test("No-metadata trip is the pure shortest path (regression)")
    func noMetadataShortest() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2]
        edge(t, "jp-Op-Long@A:B", 10, 501, 0, 9000, from: 1, to: 2)
        edge(t, "jp-Op-Short@A:B", 20, 502, 0, 1000, from: 1, to: 2)
        let stops = [stop("A", type: "origin"), stop("B", type: "destination")]
        let solver = PackTripSolver(tables: t, region: "jp")
        let (outcome, legs) = solver.compile(train: train(stops: stops, sections: [
            section(from: "A", to: "B")]))
        let trip = try requireTrip(outcome)
        #expect(trip.refs.map(\.sec) == [20])
        #expect(legs.first?.method == "unrestricted")

        let bare = PackTripSolver(tables: t, region: "jp", hintsEnabled: false)
        let (o2, _) = bare.compile(train: train(
            stops: stops, sections: [section(from: "A", to: "B", lineNames: ["Long"])]))
        #expect(try requireTrip(o2).refs.map(\.sec) == [20])
    }

    // MARK: validation layer (demo validate + F3 suspect + ambiguity)

    @Test("Suspect by official: hinted line official 100km, only valid path 115km -> suspect_detour leg gap, trip still emitted")
    func suspectByOfficial() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2, "C": 3]
        // Red 100km direct: graph offers it (era filter covers eraMin
        // slots only) and the official pure shortest on the hinted Red
        // line is 100km, but per-piece validation drops it for the 2026
        // leg date (window 2020 only). The only valid path is Blue 115km,
        // which is > official x 1.10, so every valid candidate is suspect.
        edge(t, "jp-Op-Red@A:B", 10, 501, 0, 10_000_000, from: 1, to: 2)
        t.eraWindows[10] = [(fromInt: 20200101, toInt: 20210101)]
        edge(t, "jp-Op-Blue@A:B", 20, 502, 0, 11_500_000, from: 1, to: 2)
        edge(t, "jp-Op-Blue@B:C", 21, 502, 0, 1000, from: 2, to: 3)
        t.lineInts = ["jp-Op-Red": 501, "jp-Op-Blue": 502]
        t.fallbacks = [1: fallbackMP(135, 34), 2: fallbackMP(135.1, 34),
                       3: fallbackMP(135.2, 34)]
        let solver = PackTripSolver(tables: t, region: "jp")
        let (outcome, legs) = solver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("B"), stop("C", type: "destination")],
            sections: [section(from: "A", to: "B", lineNames: ["Red"])]))
        // Product adaptation: the suspect leg gaps, the trip still emits.
        let trip = try requireTrip(outcome)
        #expect(legs[0].method == "failed")
        #expect(legs[0].reason == "suspect_detour")
        #expect(legs[0].status == "suspect")
        #expect(legs[0].codes.isEmpty)
        #expect(trip.refs.map(\.sec) == [21])
        #expect(trip.gaps.count == 1)
        #expect(legs[1].method == "unrestricted")
        let counters = solver.snapshotCounters()
        #expect(counters.legsBySuspect == 1)
        // Red dropped once in the similarity tier, once unrestricted.
        #expect(counters.validationFailuresByReason["not_valid_on_date"] == 2)
    }

    @Test("Suspect by straight-line ratio when no official distance; within tolerance emitted")
    func suspectByRatio() throws {
        func build(pathCm: Int32, bLon: Double) -> StubTables {
            let t = StubTables()
            t.ords = ["A": 1, "B": 2, "X": 9, "Y": 10]
            // Hinted Red line exists but is disconnected from A/B:
            // similarity tier misses and official (pure on hint lines) is nil.
            edge(t, "jp-Op-Red@X:Y", 30, 501, 0, 1000, from: 9, to: 10)
            edge(t, "jp-Op-Blue@A:B", 20, 502, 0, pathCm, from: 1, to: 2)
            t.lineInts = ["jp-Op-Red": 501, "jp-Op-Blue": 502]
            t.fallbacks = [1: fallbackMP(135, 34), 2: fallbackMP(bLon, 34)]
            return t
        }
        func abTrain() -> Train {
            train(stops: [stop("A", type: "origin"), stop("B", type: "destination")],
                  sections: [section(from: "A", to: "B", lineNames: ["Red"])])
        }
        // Straight ~8.3km; path 40km: ratio > 3x and excess > 5km -> suspect.
        let suspectSolver = PackTripSolver(tables: build(pathCm: 4_000_000, bLon: 135.09),
                                           region: "jp")
        let (suspectOutcome, suspectLegs) = suspectSolver.compile(train: abTrain())
        guard case .diagnostic(let diagnostic) = suspectOutcome else {
            Issue.record("expected suspect diagnostic"); return
        }
        #expect(diagnostic.reason == "suspect_detour")
        #expect(suspectLegs.first?.reason == "suspect_detour")
        #expect(suspectLegs.first?.status == "suspect")
        #expect(suspectSolver.snapshotCounters().legsBySuspect == 1)

        // Same straight line, 12km path: ratio ~1.4 -> emitted.
        let okSolver = PackTripSolver(tables: build(pathCm: 1_200_000, bLon: 135.09),
                                      region: "jp")
        let (okOutcome, okLegs) = okSolver.compile(train: abTrain())
        let okTrip = try requireTrip(okOutcome)
        #expect(okTrip.refs.map(\.sec) == [20])
        #expect(okLegs.first?.reason == nil)
        #expect(okSolver.snapshotCounters().legsBySuspect == 0)

        // Ratio > 3x but excess <= 5km (straight ~0.9km, path 4km): the
        // demo AND-condition keeps it emitted.
        let excessSolver = PackTripSolver(tables: build(pathCm: 400_000, bLon: 135.01),
                                          region: "jp")
        let (excessOutcome, _) = excessSolver.compile(train: abTrain())
        #expect(try requireTrip(excessOutcome).refs.map(\.sec) == [20])
    }

    @Test("Ambiguity: equal-cm/viaHit runner-up flags ambiguous; viaHit breaks tie and is not ambiguous")
    func ambiguityTieAndVia() throws {
        // Equal cm, equal viaHit (no pattern): ambiguous, best still emitted.
        let t = StubTables()
        t.ords = ["A": 1, "B": 2]
        edge(t, "jp-Op-Blue@A:B", 20, 502, 0, 5000, from: 1, to: 2)
        edge(t, "jp-Op-Red@A:B", 10, 501, 0, 5000, from: 1, to: 2)
        let solver = PackTripSolver(tables: t, region: "jp")
        let (outcome, legs) = solver.compile(train: train(stops: [
            stop("A", type: "origin"), stop("B", type: "destination")]))
        let trip = try requireTrip(outcome)
        #expect(trip.refs.map(\.sec) == [20])
        #expect(legs.first?.ambiguous == true)
        #expect(legs.first?.status == "ambiguous")
        #expect(legs.first?.method == "unrestricted")
        #expect(solver.snapshotCounters().legsByAmbiguous == 1)
        #expect(solver.snapshotCounters().candidatesPerLeg[2] == 1)

        // Via station on the slightly longer Red path: viaHit decides the
        // sort, so no tie and the via path is chosen. The pattern matches
        // no pack line (restricted tier stays empty) but supplies viaOrds.
        let t2 = StubTables()
        t2.ords = ["A": 1, "B": 2, "X": 3]
        edge(t2, "jp-Op-Blue@A:B", 20, 502, 0, 4800, from: 1, to: 2)
        edge(t2, "jp-Op-Red@A:X", 10, 501, 0, 2500, from: 1, to: 3)
        edge(t2, "jp-Op-Red@X:B", 11, 501, 2500, 0, from: 3, to: 2)
        t2.nameOrds = ["ViaName": 3]
        let pattern = TrainServicePatterns.Pattern(
            id: "p1", serviceId: "svc", name: "Svc", company: "Op", label: "Svc",
            origin: "A", destination: "B",
            stopRefs: [.init(name: "A", sourceCode: "A"), .init(name: "B", sourceCode: "B")],
            optionalStopRefs: [], via: ["ViaName"], confidence: nil, source: nil,
            lines: ["NoSuchLine"])
        let viaSolver = PackTripSolver(tables: t2, region: "jp", injectedPatterns: [pattern])
        let (viaOutcome, viaLegs) = viaSolver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("B", type: "destination")],
            number: "Svc 1"))
        let viaTrip = try requireTrip(viaOutcome)
        #expect(viaTrip.refs.map(\.sec) == [10, 11])
        #expect(viaLegs.first?.codes == ["jp-Op-Red@A:X", "jp-Op-Red@X:B"])
        #expect(viaLegs.first?.ambiguous == false)
        #expect(viaLegs.first?.status == "ok")
        #expect(viaSolver.snapshotCounters().legsByAmbiguous == 0)
    }

    @Test("Alternative hunt pop budget truncates a long equal-cost rival hunt; unbounded primary still emitted")
    func alternativeHuntPopBudget() throws {
        // Calibrated pack equivalent of demo MAX_POPS=200 (see solver doc).
        #expect(PackTripSolver.alternativeHuntMaxPops == 5000)
        // Two disjoint parallel lines A..B, equal cm per edge, each longer
        // (in edges) than the hunt pop budget. The unbounded primary finds
        // line-1; an edge-banned re-run must pop ~n states to reach B on
        // line-2, exceeding the budget, so no alternative is retained
        // (without the budget the equal-cost rival would flag the leg
        // ambiguous). The primary choice and emitted refs are unaffected.
        let n = PackTripSolver.alternativeHuntMaxPops + 150
        let t = StubTables()
        t.ords = ["A": 1, "B": 2]
        for i in 1..<n {
            t.ords["P\(i)"] = Int32(100 + i)
            t.ords["Q\(i)"] = Int32(10_000 + i)
        }
        func nodes(_ prefix: String) -> [String] {
            ["A"] + (1..<n).map { "\(prefix)\($0)" } + ["B"]
        }
        let l1 = nodes("P"), l2 = nodes("Q")
        var expectedCodes: [String] = []
        for i in 0..<n {
            let c1 = "jp-Op-L1@\(l1[i]):\(l1[i + 1])"
            expectedCodes.append(c1)
            edge(t, c1, Int32(20_000 + i), 501, Int32(i * 1000), Int32((i + 1) * 1000),
                 from: t.ords[l1[i]]!, to: t.ords[l1[i + 1]]!)
            let c2 = "jp-Op-L2@\(l2[i]):\(l2[i + 1])"
            edge(t, c2, Int32(30_000 + i), 502, Int32(i * 1000), Int32((i + 1) * 1000),
                 from: t.ords[l2[i]]!, to: t.ords[l2[i + 1]]!)
        }
        t.lineInts = ["jp-Op-L1": 501, "jp-Op-L2": 502]
        let solver = PackTripSolver(tables: t, region: "jp")
        let (outcome, legs) = solver.compile(train: train(stops: [
            stop("A", type: "origin"), stop("B", type: "destination")]))
        let trip = try requireTrip(outcome)
        #expect(legs.first?.method == "unrestricted")
        #expect(legs.first?.codes == expectedCodes)
        #expect(legs.first?.ambiguous == false)
        #expect(legs.first?.status == "ok")
        #expect(trip.refs.count == n)
        #expect(solver.snapshotCounters().candidatesPerLeg[1] == 1)
    }

    @Test("Validation: reversal mid-interval and era-invalid candidates dropped for valid alternates; authored non-contiguous names code")
    func validationDropsInvalidCandidates() throws {
        // Reversal inside one interval: pieces 0->600 then 600->200.
        let t = StubTables()
        t.ords = ["A": 1, "B": 2, "C": 3]
        edgePieces(t, "jp-Op-L1@A:B",
                   [(slot: 10, line: 501, start: 0, end: 600),
                    (slot: 10, line: 501, start: 600, end: 200)], from: 1, to: 2)
        edge(t, "jp-Op-L1@A:C", 11, 501, 0, 500, from: 1, to: 3)
        edge(t, "jp-Op-L1@C:B", 12, 501, 500, 0, from: 3, to: 2)
        let solver = PackTripSolver(tables: t, region: "jp")
        #expect(solver.validationFailure(edgeIndices: [0], from: 1, to: 2,
                                         dateInt: 20260701)?.code
            == "reversal_not_at_station")
        let (outcome, legs) = solver.compile(train: train(stops: [
            stop("A", type: "origin"), stop("B", type: "destination")]))
        let trip = try requireTrip(outcome)
        #expect(trip.refs.map(\.sec) == [11, 12])
        #expect(legs.first?.codes == ["jp-Op-L1@A:C", "jp-Op-L1@C:B"])
        #expect(solver.snapshotCounters().validationFailuresByReason["reversal_not_at_station"] == 1)

        // Era-invalid direct candidate (window 2020, leg date 2026):
        // dropped in favor of the valid alternate within tolerance.
        let t2 = StubTables()
        t2.ords = ["A": 1, "B": 2, "C": 3]
        edge(t2, "jp-Op-Red@A:B", 10, 501, 0, 1000, from: 1, to: 2)
        t2.eraWindows[10] = [(fromInt: 20200101, toInt: 20210101)]
        edge(t2, "jp-Op-Red@A:C", 11, 501, 0, 500, from: 1, to: 3)
        edge(t2, "jp-Op-Red@C:B", 12, 501, 500, 0, from: 3, to: 2)
        let eraSolver = PackTripSolver(tables: t2, region: "jp")
        #expect(eraSolver.validationFailure(edgeIndices: [0], from: 1, to: 2,
                                            dateInt: 20260701)?.code
            == "not_valid_on_date")
        let (eraOutcome, eraLegs) = eraSolver.compile(train: train(stops: [
            stop("A", type: "origin"), stop("B", type: "destination")]))
        #expect(try requireTrip(eraOutcome).refs.map(\.sec) == [11, 12])
        #expect(eraLegs.first?.codes == ["jp-Op-Red@A:C", "jp-Op-Red@C:B"])
        #expect(eraSolver.snapshotCounters().validationFailuresByReason["not_valid_on_date"] == 1)

        // Authored non-contiguous still fails closed as authoredPathBroken,
        // now carrying the validation code in notes/counters.
        let t3 = StubTables()
        t3.ords = ["A": 1, "B": 2, "C": 3]
        edge(t3, "jp-Op-L1@A:B", 10, 501, 0, 2000, from: 1, to: 2)
        edge(t3, "jp-Op-L1@A:C", 12, 501, 0, 9000, from: 1, to: 3)
        let authoredSolver = PackTripSolver(tables: t3, region: "jp")
        let (badOutcome, badLegs) = authoredSolver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("C", type: "destination")],
            sections: [section(from: "A", to: "C",
                               codes: ["jp-Op-L1@A:B", "jp-Op-L1@A:C"])]))
        guard case .diagnostic(let diagnostic) = badOutcome else {
            Issue.record("expected diagnostic for broken authored path"); return
        }
        #expect(diagnostic.reason == "authoredPathBroken")
        #expect(badLegs.first?.reason == "authoredPathBroken")
        #expect(badLegs.first?.notes.contains("validation:no_connection") == true)
        #expect(authoredSolver.snapshotCounters().validationFailuresByReason["no_connection"] == 1)
    }

    @Test("Pack pattern (v2.2) selects the express line with no injected JSON pattern")
    func packPatternSelectsExpress() throws {
        let t = StubTables()
        t.ords = ["A": 1, "B": 2]
        edge(t, "jp-JROp-Express@A:B", 10, 501, 0, 12000, from: 1, to: 2)
        edge(t, "jp-JROp-Local@A:B", 20, 502, 0, 8000, from: 1, to: 2)
        t.oldPatterns = [PackOldDataPattern(
            name: "ExpressSvc", serviceId: "express-svc", company: "JROp",
            lineKeys: ["jp-JROp-Express"], lineInts: [501],
            stopOrds: [1, 2], numbers: [.init(number: 23, fromInt: 0, toInt: 0)])]
        let solver = PackTripSolver(tables: t, region: "jp")
        let (outcome, legs) = solver.compile(train: train(
            stops: [stop("A", type: "origin"), stop("B", type: "destination")],
            number: "ExpressSvc 23"))
        let trip = try requireTrip(outcome)
        #expect(trip.refs.map(\.sec) == [10])
        #expect(legs.first?.method == "similarityRestricted")
        #expect(solver.snapshotCounters().packPatternsLoaded == 1)
    }

    @Test("trackPreference filters by pack direction ordCm in manual and similarity tiers; absent table notes unapplied")
    func trackPreferenceDirectionFilter() throws {
        func build(withDirection: Bool) -> StubTables {
            let t = StubTables()
            t.ords = ["A": 1, "B": 2]
            edge(t, "jp-Op-Down@A:B", 10, 501, 0, 9000, from: 1, to: 2)
            edge(t, "jp-Op-Up@A:B", 20, 502, 0, 1000, from: 1, to: 2)
            if withDirection {
                // Down line: ordCm rises A->B. Up line: ordCm falls A->B.
                t.direction = [501: [1: 0, 2: 9000], 502: [1: 9000, 2: 0]]
            }
            return t
        }
        let stops = [stop("A", type: "origin"), stop("B", type: "destination")]
        // Manual tier + preference.
        let downSolver = PackTripSolver(tables: build(withDirection: true), region: "jp")
        let (dOut, dLegs) = downSolver.compile(train: train(stops: stops, sections: [
            section(from: "A", to: "B", lineIDs: ["jp-Op-Down", "jp-Op-Up"], trackPreference: .down)]))
        #expect(try requireTrip(dOut).refs.map(\.sec) == [10])
        #expect(dLegs.first?.method == "manualLineIDs")
        #expect(dLegs.first?.notes.contains("trackPreference:down") == true)
        #expect(dLegs.first?.notes.contains("trackPreferenceUnapplied") == false)
        let (uOut, uLegs) = downSolver.compile(train: train(stops: stops, sections: [
            section(from: "A", to: "B", lineIDs: ["jp-Op-Down", "jp-Op-Up"], trackPreference: .up)]))
        #expect(try requireTrip(uOut).refs.map(\.sec) == [20])
        #expect(uLegs.first?.notes.contains("trackPreference:up") == true)
        // Similarity tier + preference (fallthrough would be unfiltered).
        let (sOut, sLegs) = downSolver.compile(train: train(stops: stops, sections: [
            section(from: "A", to: "B", lineNames: ["Down", "Up"], trackPreference: .down)]))
        #expect(try requireTrip(sOut).refs.map(\.sec) == [10])
        #expect(sLegs.first?.method == "similarityRestricted")
        // No direction rows: preference unapplied, pure shortest wins.
        let bare = PackTripSolver(tables: build(withDirection: false), region: "jp")
        let (bOut, bLegs) = bare.compile(train: train(stops: stops, sections: [
            section(from: "A", to: "B", lineIDs: ["jp-Op-Down", "jp-Op-Up"], trackPreference: .down)]))
        #expect(try requireTrip(bOut).refs.map(\.sec) == [20])
        #expect(bLegs.first?.notes.contains("trackPreferenceUnapplied") == true)
    }

    @Test("Through service waives transfer cost (zero-cost path wins); expired row does not")
    func throughZeroTransferCost() throws {
        func build(toInt: Int32) -> StubTables {
            let t = StubTables()
            t.ords = ["A": 1, "B": 2, "C": 3]
            edge(t, "jp-Op-L1@A:B", 10, 501, 0, 12000, from: 1, to: 2)
            edge(t, "jp-Op-L1@A:C", 11, 501, 0, 2500, from: 1, to: 3)
            edge(t, "jp-Op-L2@B:C", 11, 502, 5000, 2500, from: 2, to: 3)
            t.throughRows = [PackThroughService(
                fromLineKey: "jp-Op-L1", fromLineInt: 501,
                toLineKey: "jp-Op-L2", toLineInt: 502,
                fromStationOrd: 3, toStationOrd: 3, fromInt: 20200101, toInt: toInt)]
            return t
        }
        let stops = [stop("A", type: "origin"), stop("B", type: "destination")]
        // Without the waiver via-C costs 2500+10000+2500=15000 > direct 12000.
        // With it: 5000 wins.
        let solver = PackTripSolver(tables: build(toInt: 0), region: "jp")
        let (outcome, legs) = solver.compile(train: train(stops: stops))
        _ = try requireTrip(outcome)
        #expect(legs.first?.codes == ["jp-Op-L1@A:C", "jp-Op-L2@B:C"])
        #expect(legs.first?.transfers == 1)
        #expect(solver.snapshotCounters().throughServicesLoaded == 1)
        let expired = PackTripSolver(tables: build(toInt: 20200101), region: "jp")
        let (eOut, eLegs) = expired.compile(train: train(stops: stops))
        _ = try requireTrip(eOut)
        #expect(eLegs.first?.codes == ["jp-Op-L1@A:B"])
    }

    @Test("Similarity tiers and per-region lineKey parsing")
    func similarityUnits() {
        #expect(PackTextSimilarity.score("Abc", "Abc") == 1.0)
        #expect(PackTextSimilarity.score("Ａｂｃ", "abc") == 0.9)
        #expect(PackTextSimilarity.score("Express線", "Express") == 0.85)
        #expect(PackTextSimilarity.matchScore(hint: "東海道新幹線", lineKey: "jp-東海旅客鉄道-東海道新幹線") >= 0.9)
        let jp = PackTextSimilarity.parseLineKey("jp-東海旅客鉄道-東海道新幹線")
        #expect(jp.region == "jp" && jp.operatorToken == "東海旅客鉄道" && jp.name == "東海道新幹線")
        let variant = PackTextSimilarity.parseLineKey("jp-九州旅客鉄道-筑肥線-2")
        #expect(variant.name == "筑肥線" && variant.variantSuffixes == ["2"])
        let tw = PackTextSimilarity.parseLineKey("tw-ntmetro-v-blue")
        #expect(tw.region == "tw" && tw.operatorToken == "ntmetro" && tw.name == "v-blue")
        #expect(PackTextSimilarity.operatorScore(hint: "JR東海", lineKey: "jp-東海旅客鉄道-東海道新幹線") >= 0.9)
        #expect(PackTextSimilarity.matchScore(hint: "筑肥線", lineKey: "jp-九州旅客鉄道-筑肥線-2") == 0.85)
    }
}

// MARK: - Stub pack tables

private final class StubTables: PackTripSolverTables {
    var codes: [String] = []
    var chains: [String: [SectionChainPiece]] = [:]
    var lengths: [Int32: Int32] = [:]
    var boundsBySlot: [Int32: (minX: Double, minY: Double, maxX: Double, maxY: Double)] = [:]
    var platforms: [Int32: [(slot: Int32, line: Int32, offCm: Int32)]] = [:]
    var ords: [String: Int32] = [:]
    var fallbacks: [Int32: (x: Double, y: Double)] = [:]
    var lineInts: [String: Int32] = [:]
    var eraWindows: [Int32: [(fromInt: Int32, toInt: Int32)]] = [:]
    var nameOrds: [String: Int32] = [:]
    var oldPatterns: [PackOldDataPattern] = []
    var throughRows: [PackThroughService] = []
    var pairedRows: [PackPairedTrack] = []
    var direction: [Int32: [Int32: Int32]] = [:]   // lineInt -> stationOrd -> ordCm
    var namesByOrd: [Int32: [String]] = [:]

    func sectionChain(intervalCode: String) -> [SectionChainPiece] { chains[intervalCode] ?? [] }
    func sectionLengthCm(slot: Int32) -> Int32 { lengths[slot] ?? 0 }
    func sectionBounds(slot: Int32) -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        boundsBySlot[slot] ?? (1, 1, 0, 0)
    }
    func platformOffset(stationOrd: Int32, slot: Int32, line: Int32) -> Int32? {
        platforms[stationOrd]?.first { $0.slot == slot && $0.line == line }?.offCm
    }
    func stationOrd(region: String, n02Code: String) -> Int32? { ords[n02Code] }
    func stationFallbackMP(ord: Int32, date: String?, lineName: String?) -> (x: Double, y: Double)? {
        fallbacks[ord]
    }
    func n02LineInt(lineID: String) -> Int32 { lineInts[lineID] ?? -1 }
    func eraSlot(historyIDs: [String]) -> Int32? { nil }
    func allIntervalChainCodes() -> [String] { codes }
    func platformEntries(station: Int32) -> [(slot: Int32, line: Int32, offCm: Int32)] {
        platforms[station] ?? []
    }
    func eraValidity(slot: Int32) -> [(fromInt: Int32, toInt: Int32)] { eraWindows[slot] ?? [] }
    func allLineIDs() -> [(lineID: String, lineInt: Int32)] {
        lineInts.map { (lineID: $0.key, lineInt: $0.value) }
    }
    func allCurLineNames() -> [String] { [] }
    func stationOrdByNameSimilarity(name: String, highlightLineKeys: [String]) -> Int32? {
        nameOrds[name]
    }
    func oldDataPatterns() -> [PackOldDataPattern] { oldPatterns }
    func throughServices() -> [PackThroughService] { throughRows }
    func pairedTracks() -> [PackPairedTrack] { pairedRows }
    func lineDirectionOrdCm(lineInt: Int32, stationOrd: Int32) -> Int32? { direction[lineInt]?[stationOrd] }
    func stationNames(ord: Int32) -> [String] { namesByOrd[ord] ?? [] }
}
