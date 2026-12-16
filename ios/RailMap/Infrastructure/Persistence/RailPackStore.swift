import CryptoKit
import Foundation
import os
import RailCore
import TransitCore

/// Single process-wide owner of bundled `TRPK v2.2` `.trippack` files and their
/// `PackTripSolver` instances. Shared across `MetalRailHost` (map rendering &
/// user-trip compilation), `MileageStatisticsStore` (pack-native stats), and
/// `EditorRoutePlanning` (instant trip route validation) so each region's pack
/// and solver graph are decoded and built once per process.
final class RailPackStore: @unchecked Sendable {
    static let shared = RailPackStore()

    final class Entry: @unchecked Sendable {
        let country: String
        let stem: String
        let pack: TripPack
        let version: String
        private let lineIndex = OSAllocatedUnfairLock<[Int32: String]?>(initialState: nil)
        var lineIDs: [Int32: String] {
            lineIndex.withLock { cached in
                if let cached { return cached }
                let ids = Dictionary(pack.allLineIDs().map { ($0.lineInt, $0.lineID) },
                                     uniquingKeysWith: { first, _ in first })
                cached = ids
                return ids
            }
        }
        private struct SolverState {
            var solver: PackTripSolver?
            // Coalesce parallel map, statistics and detail requests before
            // the enclosing batch has reached the append-only store.
            var recent: [String: CompiledTripOutcome] = [:]
        }
        private let solverLock = OSAllocatedUnfairLock(initialState: SolverState())

        init(country: String, stem: String, pack: TripPack, version: String) {
            self.country = country
            self.stem = stem
            self.pack = pack
            self.version = version
        }

        func compile(train: Train, force: Bool = false) -> CompiledTripOutcome {
            let key = UserTripTileStore.stableFingerprint(train: train, routeDigest: country)
            return solverLock.withLock { state in
                if !force, let recent = state.recent[key] { return recent }
                let solver = state.solver ?? PackTripSolver(tables: pack, region: country)
                state.solver = solver
                let result: (outcome: CompiledTripOutcome, legs: [PackTripLegOutcome]) = solver.compile(train: train)
                if state.recent.count >= 32 { state.recent.removeAll(keepingCapacity: true) }
                state.recent[key] = result.outcome
                return result.outcome
            }
        }

        func compiledJourney(_ train: Train) -> CompiledTrip? {
            let key = packFingerprint(trainFingerprint: RiddenRouteStore.PackInput(train: train, country: country).fingerprint)
            if let record = UserTripTileStore.shared.record(for: train.id), record.fingerprint == key,
               record.trip == nil || record.trip?.routeLegs != nil {
                return record.trip
            }
            if case .trip(let trip) = compile(train: train) { return trip }
            return nil
        }

        /// Canonical cache key prefix shared by `MetalRailHost`, `PackStatisticsEngine`,
        /// and `RiddenRouteStore` so compiled trip cache entries match 1:1 across callers.
        var packVersionKey: String {
            let revision = switch country {
            case "jp": 11
            case "tw": 6
            default: 5
            }
            return "pack-v\(revision)|\(stem)|\(version)"
        }

        func packFingerprint(trainFingerprint: String) -> String {
            "\(packVersionKey)|\(trainFingerprint)"
        }

        func batchEntry(
            trainID: String, fingerprint: String, outcome: CompiledTripOutcome
        ) -> UserTripTileStore.BatchEntry {
            switch outcome {
            case .trip(let compiled):
                UserTripTileStore.BatchEntry(
                    kind: .trip, trainID: trainID, fingerprint: fingerprint,
                    country: country, trip: compiled, reason: nil)
            case .diagnostic(let diagnostic):
                UserTripTileStore.BatchEntry(
                    kind: .diagnostic, trainID: trainID, fingerprint: fingerprint,
                    country: country, trip: nil, reason: diagnostic.reason)
            }
        }

        func purgeSolver() {
            solverLock.withLock { $0 = SolverState() }
        }
    }

    private static let stemByCountry: [String: String] = [
        "jp": "japan",
        "tw": "taiwan",
        "hk": "hk",
        "mo": "mo",
    ]

    private static let countryByStem: [String: String] = [
        "japan": "jp",
        "taiwan": "tw",
        "hk": "hk",
        "mo": "mo",
    ]

    private let cacheLock = OSAllocatedUnfairLock<[String: Entry]>(initialState: [:])

    private init() {}

    static func canonicalCountry(_ codeOrStem: String) -> String {
        let lower = codeOrStem.lowercased()
        return countryByStem[lower] ?? lower
    }

    static func stem(for countryOrStem: String) -> String? {
        let country = canonicalCountry(countryOrStem)
        return stemByCountry[country]
    }

    /// Returns the cached `(TripPack, version, lazy PackTripSolver)` for `countryOrStem`,
    /// decoding the bundled `.trippack` once on first access.
    func entry(for countryOrStem: String) -> Entry? {
        let country = Self.canonicalCountry(countryOrStem)
        guard let stem = Self.stemByCountry[country] else { return nil }
        if let existing = cacheLock.withLock({ $0[country] }) {
            return existing
        }
        guard let url = Bundle.main.url(forResource: stem, withExtension: "trippack"),
              let bytes = try? Data(contentsOf: url, options: .mappedIfSafe)
        else { return nil }
        let appliesGCJ02Shift = AppleMapDatum.gcj02Countries.contains(country)
        guard let pack = try? TripPack(url: url, appliesGCJ02Shift: appliesGCJ02Shift) else {
            return nil
        }
        var digest = SHA256()
        digest.update(data: bytes)
        if country == "jp" || country == "tw",
           let url = Bundle.main.url(forResource: "physical-rail-junctions", withExtension: "json"),
           let registry = try? Data(contentsOf: url, options: .mappedIfSafe) {
            digest.update(data: registry)
        }
        let version = digest.finalize().description
        let created = Entry(country: country, stem: stem, pack: pack, version: version)
        return cacheLock.withLock { cache in
            if let existing = cache[country] { return existing }
            cache[country] = created
            return created
        }
    }

    /// Compiles one train directly against the region's bundled `TRPK v2.2` pack.
    func compile(train: Train, country: String) -> CompiledTripOutcome? {
        entry(for: country)?.compile(train: train)
    }

    /// A draft repair can discard machine choices only. Keep the user's
    /// original spans even if a different route would also solve.
    func sanitizedForPack(_ train: Train, country: String) -> Train {
        guard let entry = entry(for: country), var sections = train.routeSections,
              sections.contains(where: { $0.sectionCodesOrigin != nil }) else { return train }
        var probe = train
        probe.routeConfirmation = nil
        guard case .trip(let trip) = entry.compile(train: probe), let legs = trip.routeLegs else { return train }
        let mapping = RecordedRouteMapping(stops: train.stops, sections: sections)
        for leg in legs where leg.status == "ok" {
            let range = mapping?.sectionRange(fromStopIndex: leg.fromStopIndex, toStopIndex: leg.toStopIndex)
                ?? leg.fromStopIndex..<leg.toStopIndex
            for index in range where sections.indices.contains(index) && sections[index].sectionCodesOrigin != nil {
                guard leg.notes.contains("staleInference") || leg.notes.contains("staleInference:\(index)") else { continue }
                sections[index].sectionCodes = nil
                sections[index].lineIDs = nil
                sections[index].sectionCodesOrigin = nil
            }
        }
        var repaired = train
        repaired.routeSections = sections
        return repaired
    }

    /// Evaluates dated and undated physical availability for candidate trains
    /// directly via `PackTripSolver` (~5 ms/train), replacing legacy JSON `RouteGraph`.
    func routeAvailabilities(
        _ trains: [Train], country: String
    ) -> [(datedResolved: Bool, undatedResolved: Bool)] {
        guard let entry = entry(for: country) else {
            return trains.map { _ in (datedResolved: false, undatedResolved: false) }
        }
        return trains.map { original in
            var train = original
            // Clear LocalJourneyAutofill's `.pending` placeholder so PackTripSolver
            // actually validates physical connectivity on the pack graph.
            train.routeConfirmation = nil
            let datedOK = Self.isPhysicallyResolved(entry.compile(train: train))
            let undatedOK: Bool
            if train.date == nil || train.date?.isEmpty == true {
                undatedOK = datedOK
            } else {
                var undated = train
                undated.date = nil
                undatedOK = Self.isPhysicallyResolved(entry.compile(train: undated))
            }
            return (datedResolved: datedOK, undatedResolved: undatedOK)
        }
    }

    func hasHistoricalEras(country: String) -> Bool {
        (entry(for: country)?.pack.nEraSecs ?? 0) > 0
    }

    static func isPhysicallyResolved(_ outcome: CompiledTripOutcome) -> Bool {
        guard case .trip(let compiled) = outcome else { return false }
        return !compiled.refs.isEmpty && compiled.gaps.isEmpty
    }

    /// Drops lazily-built solver graphs on memory pressure (keeps mapped packs
    /// lightweight or rebuilds cleanly on next solve).
    func purgeMemory() {
        let entries = cacheLock.withLock { Array($0.values) }
        for entry in entries {
            entry.purgeSolver()
        }
    }
}

/// Direct conformance of `TransitCore.TripPack` to `RailCore.PackTripSolverTables`
/// (zero intermediate wrapper object allocation).
extension TripPack: @retroactive CompiledTripPackTables, @retroactive PackTripSolverTables {
    /// Exact ridden span in display coordinates, shared with map fitting,
    /// hit testing, regional statistics and image sharing. Never bridge a gap.
    func riddenPolyline(_ ref: CompiledRef, lod: Int) -> [Vec2] {
        let section = Int(ref.sec)
        let lo = Int(min(ref.startCm, ref.endCm))
        let hi = Int(max(ref.startCm, ref.endCm))
        guard section >= 0, lo >= 0, hi > lo else { return [] }
        return section >= TripPack.eraMin
            ? eraSubPolyline(sec: section, loCm: lo, hiCm: hi, reversed: false, lod: lod)
            : alignedSubPolyline(sec: section, loCm: lo, hiCm: hi, reversed: false, lod: lod)
    }

    public func sectionChain(intervalCode: String) -> [SectionChainPiece] {
        intervalChain(forCode: intervalCode).map {
            SectionChainPiece(slot: $0.slot, line: $0.line, startCm: $0.startCm, endCm: $0.endCm)
        }
    }

    public func sectionLengthCm(slot: Int32) -> Int32 { sectionLengthCm(slot) }

    public func sectionBounds(slot: Int32) -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        if slot >= CompiledTripPack.eraMin, let box = eraBounds(Int(slot)) {
            return (box.minX, box.minY, box.maxX, box.maxY)
        }
        let box = sectionBounds(Int(slot))
        return (box.minX, box.minY, box.maxX, box.maxY)
    }

    public func platformOffset(stationOrd: Int32, slot: Int32, line: Int32) -> Int32? {
        platformOffsetCm(station: stationOrd, slot: slot, line: line)
    }

    public func stationOrd(region: String, n02Code: String) -> Int32? {
        stationSlot(forN02Code: n02Code, region: region)
    }

    public func n02LineInt(lineID: String) -> Int32 { n02LineInt(forLineID: lineID) }

    public func eraSlot(historyIDs: [String]) -> Int32? { eraSlot(forHistoryIDs: historyIDs) }

    public func oldDataPatterns() -> [PackOldDataPattern] {
        let rows: [TripPack.OldDataPattern] = oldDataPatterns()
        return rows.map { p in
            PackOldDataPattern(
                name: p.name, serviceId: p.serviceId, company: p.company,
                fromInt: p.fromInt, toInt: p.toInt,
                lineKeys: p.lineKeys, lineInts: p.lineInts,
                stopOrds: p.stopOrds, optionalStopOrds: p.optionalStopOrds,
                viaOrds: p.viaOrds,
                numbers: p.numbers.map {
                    PackOldDataPatternNumber(number: $0.number, fromInt: $0.fromInt, toInt: $0.toInt)
                })
        }
    }

    public func throughServices() -> [PackThroughService] {
        let rows: [TripPack.OldDataThroughService] = throughServices()
        return rows.map { t in
            PackThroughService(
                fromLineKey: t.fromLineKey, fromLineInt: t.fromLineInt,
                toLineKey: t.toLineKey, toLineInt: t.toLineInt,
                fromStationOrd: t.fromStationOrd, toStationOrd: t.toStationOrd,
                fromInt: t.fromInt, toInt: t.toInt)
        }
    }

    public func pairedTracks() -> [PackPairedTrack] {
        let rows: [TripPack.OldDataPairedTrack] = pairedTracks()
        return rows.map { r in
            PackPairedTrack(
                pairedLineKey: r.pairedLineKey, parentLineKey: r.parentLineKey,
                upLineKey: r.upLineKey, downLineKey: r.downLineKey,
                sharedLineKey: r.sharedLineKey,
                fromStationOrd: r.fromStationOrd, toStationOrd: r.toStationOrd,
                pairConfirmed: r.pairConfirmed, directionConfirmed: r.directionConfirmed)
        }
    }

    public func lineDirectionOrdCm(lineInt: Int32, stationOrd: Int32) -> Int32? {
        lineDirection(lineInt: lineInt, stationOrd: stationOrd)?.ordCm
    }

    public func sectionTangent(slot: Int32, atCm: Int32, towardCm: Int32) -> (dx: Double, dy: Double)? {
        let s = Int(slot)
        guard s >= 0, s < CompiledTripPack.eraMin, hasSection(s) else { return nil }
        let span = abs(Int(towardCm) - Int(atCm))
        guard span > 0 else { return nil }
        let step = min(15_000, span)
        let targetCm = towardCm >= atCm ? Int(atCm) + step : Int(atCm) - step
        let p0 = alignedPoint(sec: s, cm: Int(atCm))
        let p1 = alignedPoint(sec: s, cm: targetCm)
        let dx = p1.x - p0.x, dy = p1.y - p0.y
        let len = hypot(dx, dy)
        guard len > 1e-6 else { return nil }
        return (dx / len, dy / len)
    }
}

extension RailPackStore {
    /// Called off the main actor when a saved journey opens, never during map layout.
    func riddenLines(for train: Train, badges: RouteBadgeIndex? = nil) -> RiddenLineSequence {
        let country = RouteScope(train).code
        guard !train.requiresRouteConfirmation, let entry = entry(for: country) else {
            return RiddenLineSequence(train: train)
        }
        return .detected(train: train, trip: entry.compiledJourney(train), lineIDs: entry.lineIDs,
                         stationName: { code in
            entry.pack.stationSlot(forN02Code: code, region: country).flatMap { entry.pack.stationNames(ord: $0).first }
        }, databaseName: { badges?.lineName(lineID: $0) })
    }
}

extension RailPackStore {
    func timelineVisits(for train: Train, badges: RouteBadgeIndex?) -> (visits: [TripTimelineVisit], partial: Bool) {
        guard !train.requiresRouteConfirmation, let entry = entry(for: RouteScope(train).code),
              let legs = entry.compiledJourney(train)?.routeLegs else { return ([], true) }
        let visits = TripTimelineVisit.expanding(train: train, legs: legs, tables: entry.pack, region: entry.country) {
            badges?.lineName(lineID: $0)
        }
        let partial = visits.contains { $0.incomplete }
        return (visits, partial)
    }
}
