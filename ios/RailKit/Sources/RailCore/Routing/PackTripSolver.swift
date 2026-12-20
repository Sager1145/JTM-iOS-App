import Foundation
import os

private extension Duration {
    var packSolverSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) * 1e-18
    }
}

/// One train number of a pack pattern, with its [fromInt, toInt) window
/// (YYYYMMDD ints, 0 = open).
public struct PackOldDataPatternNumber: Sendable, Equatable {
    public var number: Int32, fromInt: Int32, toInt: Int32
    public init(number: Int32, fromInt: Int32, toInt: Int32) {
        self.number = number; self.fromInt = fromInt; self.toInt = toInt
    }
}

/// One limited-express pattern from the pack's v2.2 old-data tables
/// (`TripPack/oldDataPatterns()` in TransitCore; the host maps field-for-field
/// in Phase 2). `lineInts` parallels `lineKeys` (-1 = unresolved in pack).
public struct PackOldDataPattern: Sendable, Equatable {
    public var name: String, serviceId: String, company: String
    public var fromInt: Int32, toInt: Int32
    public var lineKeys: [String], lineInts: [Int32]
    public var stopOrds: [Int32], optionalStopOrds: [Int32], viaOrds: [Int32]
    public var numbers: [PackOldDataPatternNumber]
    public init(name: String, serviceId: String, company: String,
                fromInt: Int32 = 0, toInt: Int32 = 0,
                lineKeys: [String] = [], lineInts: [Int32] = [],
                stopOrds: [Int32] = [], optionalStopOrds: [Int32] = [], viaOrds: [Int32] = [],
                numbers: [PackOldDataPatternNumber] = []) {
        self.name = name; self.serviceId = serviceId; self.company = company
        self.fromInt = fromInt; self.toInt = toInt
        self.lineKeys = lineKeys; self.lineInts = lineInts
        self.stopOrds = stopOrds; self.optionalStopOrds = optionalStopOrds
        self.viaOrds = viaOrds; self.numbers = numbers
    }
}

/// One through-service join from the pack's v2.2 tables. Zero-cost transfer
/// requires `fromStationOrd == toStationOrd` (see solver docs).
public struct PackThroughService: Sendable, Equatable {
    public var fromLineKey: String, fromLineInt: Int32
    public var toLineKey: String, toLineInt: Int32
    public var fromStationOrd: Int32, toStationOrd: Int32
    public var fromInt: Int32, toInt: Int32
    public init(fromLineKey: String, fromLineInt: Int32, toLineKey: String, toLineInt: Int32,
                fromStationOrd: Int32, toStationOrd: Int32, fromInt: Int32 = 0, toInt: Int32 = 0) {
        self.fromLineKey = fromLineKey; self.fromLineInt = fromLineInt
        self.toLineKey = toLineKey; self.toLineInt = toLineInt
        self.fromStationOrd = fromStationOrd; self.toStationOrd = toStationOrd
        self.fromInt = fromInt; self.toInt = toInt
    }
}

/// One reviewed paired-track row from the pack's v2.2 tables.
public struct PackPairedTrack: Sendable, Equatable {
    public var pairedLineKey: String, parentLineKey: String
    public var upLineKey: String?, downLineKey: String?, sharedLineKey: String?
    public var fromStationOrd: Int32, toStationOrd: Int32
    public var pairConfirmed: Bool, directionConfirmed: Bool
    public init(pairedLineKey: String, parentLineKey: String,
                upLineKey: String? = nil, downLineKey: String? = nil, sharedLineKey: String? = nil,
                fromStationOrd: Int32, toStationOrd: Int32,
                pairConfirmed: Bool = false, directionConfirmed: Bool = false) {
        self.pairedLineKey = pairedLineKey; self.parentLineKey = parentLineKey
        self.upLineKey = upLineKey; self.downLineKey = downLineKey; self.sharedLineKey = sharedLineKey
        self.fromStationOrd = fromStationOrd; self.toStationOrd = toStationOrd
        self.pairConfirmed = pairConfirmed; self.directionConfirmed = directionConfirmed
    }
}

/// Tables a pack-native trip solve needs beyond
/// ``CompiledTripPackTables`` (the adapter's seam, reused unchanged):
/// whole-pack enumeration for the solver graph, per-station platform rows,
/// era-validity windows, the line-id table, current display line names, and
/// the optional station-name identity hook. Implementations that cannot
/// answer a lookup return empty/nil so the affected leg fails closed to a
/// gap instead of inventing geometry.
public protocol PackTripSolverTables: CompiledTripPackTables {
    /// Every interval-chain code in the pack, sorted-endpoint form.
    func allIntervalChainCodes() -> [String]
    /// Every platform row for a station slot, `(slot, line, offCm)`.
    func platformEntries(station: Int32) -> [(slot: Int32, line: Int32, offCm: Int32)]
    /// Era-validity windows `[fromInt, toInt)` (0 = open) for one slot;
    /// empty = unrestricted (current sections carry no rows).
    func eraValidity(slot: Int32) -> [(fromInt: Int32, toInt: Int32)]
    /// Every (lineID string, pack line int) pair in the pack.
    func allLineIDs() -> [(lineID: String, lineInt: Int32)]
    /// The pack's current display line names (sorted; no int column).
    func allCurLineNames() -> [String]
    /// Best-effort station identity by name similarity, for stops whose
    /// code is missing/unmapped. Identity only — returning an ord never
    /// creates topology. Default nil (fail closed to `unmappedStation`).
    func stationOrdByNameSimilarity(name: String, highlightLineKeys: [String]) -> Int32?
    /// Pack limited-express patterns (v2.2 `ODT1`). Default empty: the solver
    /// then falls back to the bundled `TrainServicePatterns` JSON catalog
    /// (transition fallback; the JSON path is removed only after a Phase-2
    /// pack rebuild supplies these rows — host override in
    /// `MetalRailHost`'s `TripPackTables` is Phase 2, not edited here).
    func oldDataPatterns() -> [PackOldDataPattern]
    /// Pack through-service joins (v2.2 `ODT1`). Default empty (no zero-cost
    /// transfers). Matching is symmetric (from/to may swap).
    func throughServices() -> [PackThroughService]
    /// Pack paired-track rows (v2.2 `ODT1`), the direction-assignment
    /// supplement to the direction table. Default empty.
    func pairedTracks() -> [PackPairedTrack]
    /// Signed direction ordCm for one station on one pack line (down =
    /// increasing, per demo `direction.py`); nil = no row (unknown, never
    /// blocks a `trackPreference` filter). Default nil.
    func lineDirectionOrdCm(lineInt: Int32, stationOrd: Int32) -> Int32?
    /// Canonical name + aliases for a station ord (v2.2 `ODT1`). Default
    /// empty. Phase-2 host override delegates `TripPack.stationNames(ord:)`;
    /// Phase 1 defines the seam only — there is no enumeration API here, so
    /// name-similarity identity still goes through
    /// `stationOrdByNameSimilarity` above (host override, Phase 2).
    func stationNames(ord: Int32) -> [String]
    /// Unit tangent vector in MapPoint space (x east, y south) along `slot`
    /// starting at `atCm` toward `towardCm`. Used for physical track turn-continuity
    /// across loops and through-service junctions (default nil → station chord fallback).
    func sectionTangent(slot: Int32, atCm: Int32, towardCm: Int32) -> (dx: Double, dy: Double)?
}

public extension PackTripSolverTables {
    func stationOrdByNameSimilarity(name: String, highlightLineKeys: [String]) -> Int32? { nil }
    func oldDataPatterns() -> [PackOldDataPattern] { [] }
    func throughServices() -> [PackThroughService] { [] }
    func pairedTracks() -> [PackPairedTrack] { [] }
    func lineDirectionOrdCm(lineInt: Int32, stationOrd: Int32) -> Int32? { nil }
    func stationNames(ord: Int32) -> [String] { [] }
    func sectionTangent(slot: Int32, atCm: Int32, towardCm: Int32) -> (dx: Double, dy: Double)? { nil }
}

/// Pure string-similarity helpers for hint derivation. Similarity NEVER
/// creates edges or topology; it only (a) chooses among existing pack edges
/// and (b) restricts a Dijkstra subgraph. All identity decisions built on
/// these scores require the documented thresholds below.
public enum PackTextSimilarity {
    /// Score at/above which a hint is considered to match a pack line.
    public static let matchThreshold = 0.75
    /// Station-name identity: unique best at/above this, margin below.
    public static let stationNameThreshold = 0.85
    public static let uniqueBestMargin = 0.05

    /// NFKC, trim, remove spaces and middle dots, lowercase.
    public static func normalized(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in s.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            if scalar == "\u{30FB}" || scalar == "\u{00B7}" { continue } // ・ ·
            out.append(scalar)
        }
        return String(out)
    }

    /// The weak variant with a trailing route suffix （線/綫） removed.
    public static func stripRouteSuffix(_ normalized: String) -> String {
        if normalized.hasSuffix("線") || normalized.hasSuffix("綫") {
            return String(normalized.dropLast())
        }
        return normalized
    }

    /// Tiered score: exact 1.0 > normalized-equal 0.9 > suffix-stripped
    /// equal 0.85 > containment/prefix in [0.70, 0.89]; otherwise the
    /// Levenshtein ratio (callers threshold it).
    public static func score(_ a: String, _ b: String) -> Double {
        if a == b { return 1.0 }
        let x = normalized(a), y = normalized(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        if x == y { return 0.9 }
        let xs = stripRouteSuffix(x), ys = stripRouteSuffix(y)
        if !xs.isEmpty, xs == ys { return 0.85 }
        let short = min(x.count, y.count), long = max(x.count, y.count)
        if short >= 2, x.contains(y) || y.contains(x) {
            return 0.70 + 0.19 * (Double(short) / Double(long))
        }
        return levenshteinRatio(x, y)
    }

    /// `1 - editDistance/maxLen`, bounded: length-capped so pathological
    /// inputs stay cheap (ratios below the match threshold short-circuit).
    public static func levenshteinRatio(_ x: String, _ y: String) -> Double {
        let a = Array(x), b = Array(y)
        let maxLen = max(a.count, b.count)
        guard maxLen > 0 else { return 1 }
        guard maxLen <= 256 else { return 0 }
        // If lengths already force the ratio under 0.7, skip the DP.
        if abs(a.count - b.count) * 4 > maxLen { return 0 }
        var prev = [Int](0...b.count)
        var curr = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        let dist = prev[b.count]
        return 1.0 - Double(dist) / Double(maxLen)
    }

    public struct LineKeyParts: Sendable, Equatable {
        public let region: String?
        public let operatorToken: String
        public let name: String
        /// Trailing variant tokens (`-2`, `-p1`, …) stripped from the name.
        public let variantSuffixes: [String]
    }

    /// Generic pack lineID parse. Observed shapes: JP
    /// `jp-{operator}-{name}[-variant…]`, TW `tw-{opCode}-{lineCode}`,
    /// HK `hk-{opCode}-{lineCode}`, MO `mo-{opCode}-{lineCode}` — i.e.
    /// `{region}-{operator}-{name…}` with the name possibly hyphenated.
    /// Trailing tokens matching `p?\d+` are variant suffixes.
    public static func parseLineKey(_ key: String) -> LineKeyParts {
        let tokens = key.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        func isVariant(_ t: String) -> Bool {
            var t = t
            if t.hasPrefix("p") || t.hasPrefix("P") { t = String(t.dropFirst()) }
            return !t.isEmpty && t.allSatisfy(\.isNumber)
        }
        guard tokens.count >= 3 else {
            return LineKeyParts(region: nil, operatorToken: tokens.first ?? "",
                                name: tokens.dropFirst().joined(separator: "-"), variantSuffixes: [])
        }
        var rest = Array(tokens.dropFirst(2))
        var variants: [String] = []
        while let last = rest.last, isVariant(last) {
            variants.insert(last, at: 0)
            rest.removeLast()
        }
        return LineKeyParts(region: tokens[0], operatorToken: tokens[1],
                            name: rest.joined(separator: "-"), variantSuffixes: variants)
    }

    /// Best score of `hint` against a lineKey's forms. A match that only
    /// works through the variant-stripped name is capped at the weak tier
    /// (0.85), below normalized-equal (0.9).
    public static func matchScore(hint: String, lineKey: String) -> Double {
        let parts = parseLineKey(lineKey)
        var best = score(hint, lineKey)
        if !parts.name.isEmpty {
            best = max(best, score(hint, parts.name))
        }
        if !parts.variantSuffixes.isEmpty, normalized(hint) != normalized(lineKey) {
            // The match only works without the variant suffix: weak tier,
            // below normalized-equal (0.9) but still a match.
            best = min(best, 0.85)
        }
        return best
    }

    /// Best score of an operator hint against a lineKey's operator token
    /// (raw and passenger-label forms).
    public static func operatorScore(hint: String, lineKey: String) -> Double {
        let parts = parseLineKey(lineKey)
        var best = score(hint, parts.operatorToken)
        let label = OperatorBranding.companyLabel(parts.operatorToken)
        if !label.isEmpty { best = max(best, score(hint, label)) }
        return best
    }

    /// Unique best score in `candidates` for `hint`: above `threshold`
    /// and ahead of the runner-up by `margin`. Nil when tied/weak.
    public static func uniqueBest(hint: String, candidates: [String],
                                  threshold: Double) -> (value: String, score: Double)? {
        var scored: [(String, Double)] = []
        scored.reserveCapacity(candidates.count)
        for c in candidates { scored.append((c, score(hint, c))) }
        scored.sort { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        guard let top = scored.first, top.1 >= threshold else { return nil }
        if let second = scored.dropFirst().first, top.1 - second.1 < uniqueBestMargin {
            return nil
        }
        return top
    }
}

/// One leg's outcome, for censuses and diagnostics. `method` is one of
/// authored / manualLineIDs / similarityRestricted / unrestricted /
/// penalizedUnrestricted / sameStation / notRidden / failed. `status` is
/// the demo solveCore status transplanted: ok / ambiguous / suspect /
/// failed. A suspect leg keeps `method == "failed"` and
/// `reason == "suspect_detour"` with no codes retained (demo: cands = []).
public struct PackTripLegOutcome: Sendable, Equatable, Codable {
    /// The first station in travel order disambiguates sorted interval codes.
    public var originCode: String?
    /// Only identical surveyed platform-to-platform pieces can share a label.
    public var sharedLines: [String: [String]]?
    /// First different interval in each of the two tied walks, for review.
    public var competingIntervals: [String]?
    /// Equal passenger station sequences do not establish which track was used.
    public var commonVisits: Bool?

    public var legIndex: Int
    public var fromStopIndex: Int
    public var toStopIndex: Int
    public var method: String
    public var reason: String?
    public var codes: [String]
    public var cm: Int
    public var transfers: Int
    public var notes: [String]
    /// Demo status: "ok" (default for pre-validation callers), "ambiguous",
    /// "suspect", or "failed". Backward-compatible addition (defaulted).
    public var status: String
    /// True when a runner-up candidate ties the chosen one (same viaHit,
    /// cm within 5%); the best candidate is still emitted (JTM partial-trip
    /// semantics — see the product adaptation in `PackTripSolver`).
    public var ambiguous: Bool

    public init(legIndex: Int, fromStopIndex: Int, toStopIndex: Int, method: String,
                reason: String? = nil, codes: [String] = [], cm: Int = 0,
                transfers: Int = 0, notes: [String] = [],
                status: String = "ok", ambiguous: Bool = false) {
        self.legIndex = legIndex; self.fromStopIndex = fromStopIndex
        self.toStopIndex = toStopIndex; self.method = method; self.reason = reason
        self.codes = codes; self.cm = cm; self.transfers = transfers; self.notes = notes
        self.status = status; self.ambiguous = ambiguous
    }
}

/// Counters for one solver instance (speed accounting, host log lines).
public struct PackTripSolverCounters: Sendable, Equatable {
    public var graphEdges = 0
    public var graphBuildMs = 0.0
    public var skippedUnmappedCodes = 0
    public var skippedEmptyChains = 0
    public var legsByMethod: [String: Int] = [:]
    public var legsByFailure: [String: Int] = [:]
    public var similarityRestrictedFirstHit = 0
    public var similarityRestrictedAttempts = 0
    public var nameHintNoMatch = 0
    public var patternIndexBuildMs = 0.0
    public var patternsLoaded = 0
    public var similarityMemoHits = 0
    public var similarityMemoMisses = 0
    /// Legs rejected as suspect detours (demo F3 all-candidates-suspect).
    public var legsBySuspect = 0
    /// Legs whose best candidate tied a runner-up (demo ambiguity rule);
    /// the best candidate is still emitted.
    public var legsByAmbiguous = 0
    /// Histogram: retained candidate count per solved leg (0...3, after
    /// validation, suspect filtering, and dedup).
    public var candidatesPerLeg: [Int: Int] = [:]
    /// Histogram: validation failure code -> dropped candidate count
    /// (no_connection / impossible_turn / reversal_not_at_station /
    /// not_valid_on_date).
    public var validationFailuresByReason: [String: Int] = [:]
    /// Pack (v2.2) pattern rows loaded, and through-service rows loaded.
    public var packPatternsLoaded = 0
    public var throughServicesLoaded = 0

    public init() {}
}

/// Pack-native trip solver: builds one interval graph from a
/// ``PackTripSolverTables`` (JP ~9.6k interval edges — trivial beside the
/// old 377k-node section graph), then solves each leg between consecutive
/// user stops by, in order:
///
/// 1. authored `sectionCodes` — exact interval codes in order; they must
///    form a contiguous path or the leg fails closed (no fallback);
/// 2. manual `lineIDs` — exact string (plus pack-int fallback) restriction;
///    no path = fail closed (no fallback);
/// 3. similarity-restricted subgraph — user line/operator names and the
///    best limited-express pattern's lines, similarity-matched to pack
///    lineKeys (≥ ``PackTextSimilarity/matchThreshold``). Only this tier
///    may fall through to unrestricted: its identity is *guessed* from
///    spelling, so a hard restriction could gap a leg whose line exists
///    under a different spelling. The fallback still uses only real pack
///    edges — fail-closed is preserved, guessing is not;
/// 4. unrestricted Dijkstra with soft penalties (company/operator,
///    preferred names, pattern lines) under a detour guard: a penalized
///    path longer than 3× the pure-cm best is discarded for the pure path.
///
/// `trackPreference` (manual/similarity tiers only; authored is exempt as
/// ground truth, unrestricted is the fallthrough escape): when the pack's
/// v2.2 direction table has rows for an edge's endpoints under its line int,
/// the traversal's ordCm sign must match the preference (down = ordCm
/// increasing) or the edge is filtered; a confirmed paired-track row naming
/// the edge's line as its up/down track filters likewise on the seam span.
/// Unknown rows never filter. With no usable rows the leg notes
/// `trackPreferenceUnapplied` (the pre-v2.2 behaviour).
///
/// Through services: a line change at a station matching a pack through row
/// (from/to lines, either orientation) for the leg date costs 0 instead of
/// ``transferCm`` and earns one via-hit-equivalent bonus unit in Dijkstra's
/// secondary key (``throughViaBonus``). This waives a penalty only — it never
/// creates edges; through rows with distinct endpoint stations never match.
///
/// Dijkstra state is (station ord, arrival lineKey); changing lineKey at a
/// station costs ``transferCm``. Edge cost is physical chain centimetres.
/// Era pieces (slot ≥ ``CompiledTripPack/eraMin``) whose validity rows
/// exclude the leg date are unusable; undated legs ignore era windows.
/// Current-section validity beyond the era table is not in the pack —
/// treated as valid (documented gap).
///
/// Validation layer (transplanted from the demo offline solver's
/// `solveCore` + `validate`, F3 suspect-detour guard, and ambiguity rule):
/// search tiers generate up to ``maxCandidatesPerLeg`` distinct candidates
/// by edge-banning re-runs of the tier search; every candidate is passed
/// through ``validate(_:from:to:dateInt:)`` over its interval sequence
/// (station continuity at joins, piece-cm monotonicity inside each atomic
/// interval, per-piece era validity for the leg date) and invalid
/// candidates are dropped with the first error retained for diagnostics.
/// Surviving candidates are suspect-filtered (see ``isSuspect(cm:official:straight:)``),
/// deduped by interval sequence, scored by pattern via hits, and ordered
/// by (viaHit desc, tier cost asc, cm asc). A top-two tie in viaHit with
/// cm within 5% marks the leg ambiguous (best still emitted).
/// Authored `sectionCodes` remain hard ground truth: validated like every
/// candidate, but exempt from the suspect guard and from alternatives —
/// a recorded route may legitimately be longer than the pure shortest
/// path on its lines (the demo has no authored tier; its `line_run`
/// candidate is always a shortest slice).
///
/// PRODUCT ADAPTATION (explicit deviation from the demo): the demo never
/// draws a trip with a failed/suspect leg (its draft stays undrawn). JTM
/// keeps partial-trip emission — a suspect or failed leg contributes no
/// refs for that leg, the existing single-gap emission and leg outcome
/// (`status`/`reason`, e.g. `suspect_detour`) record it, the trip is still
/// emitted, and miles are excluded via the gap semantics. Suspect and
/// validation failures therefore gap one leg; they never convert a whole
/// trip to a diagnostic (unless every leg gaps and no refs remain, the
/// pre-existing rule).
///
/// Assemble output mirrors ``CompiledTripAdapter``'s rules (user stops,
/// both-endpoints ridden rule, one gap per unsolved leg, leg-end station
/// stamps, passes, day-break role, bounds) minus its `Result` dependency.
/// This solver is synchronous and not thread-safe for concurrent compiles
/// on one instance; the graph is immutable after init.
public final class PackTripSolver: @unchecked Sendable {
    public static let transferCm = 10_000
    /// Soft-penalty rates, as fractions of each interval's physical cm.
    /// Calibrated so a strongly-hinted line beats a modestly shorter rival
    /// (a 25%-shorter non-preferred path loses at rate 0.5) while the 3×
    /// detour guard still rejects large detours outright.
    public static let operatorMismatchRate = 0.5
    public static let patternMismatchRate = 0.5
    public static let preferredMismatchRate = 0.25
    public static let penaltyRateCap = 1.0
    /// Penalized-tier detour guard: a penalized path longer than this
    /// multiple of the pure-cm best is discarded for the pure path.
    /// (Same numeric value as the demo's straight-line suspect ratio
    /// ``detourRatio`` below, but a distinct guard.)
    public static let detourRatio = 3.0
    /// Via-hit-equivalent bonus (Dijkstra secondary key) per through-service
    /// transfer whose cost is waived to 0 — the same unit as one via station.
    public static let throughViaBonus = 1
    /// Demo F3 constants (Solver.swift / trips.py): a candidate longer
    /// than the official distance by more than this fraction is suspect;
    /// with no official distance, suspect requires exceeding
    /// ``detourRatio`` × straight-line AND ``detourMinExcessCm``.
    public static let officialTol = 0.10
    public static let detourMinExcessCm = 500_000
    /// Bounded candidate generation per leg (demo alternatives spirit).
    public static let maxCandidatesPerLeg = 3
    /// Heap-pop budget for ONE edge-banning alternative hunt (one
    /// ``candidatePaths`` re-run), mirroring the demo's pop-budgeted
    /// alternative generation: `MAX_POPS = 200` in
    /// `tools/trip-prototype/alternatives.py:36` ("paths popped from
    /// Yen's heap (distinct or not)"; Swift port `Alternatives.swift:6`,
    /// loop guard `pops < MAX_POPS` at :151). Unit differs: a demo pop is
    /// a Yen candidate whose spur searches are corridor- and
    /// heuristic-pruned, while a pack re-run is uniform-cost Dijkstra
    /// popping every state cheaper than the target — so the demo value
    /// transplants as a calibrated pack state-pop budget, not literally.
    /// Same-pack JP census A/B: 200 and 2000 truncate a successful
    /// runner-up hunt (ambiguity census changes); 5000 preserves the
    /// hints-on census exactly while still bounding failed hunts that
    /// would otherwise exhaust the reachable state space. A hunt that
    /// exhausts the budget returns no candidate (identical to a failed
    /// re-run); the primary path is generated unbounded and is never
    /// budgeted, so a truncated hunt can only drop an alternative,
    /// never the primary choice generated by the tier search.
    public static let alternativeHuntMaxPops = 5000

    private static let logger = Logger(subsystem: "RailCore", category: "PackTripSolver")

    private struct Edge {
        let index: Int
        let code: String
        let lineKey: String
        let lineKeyId: Int
        let operatorKey: String
        let lineInt: Int32
        let from: Int32 // stored-direction station A (code's first endpoint)
        let to: Int32
        let pieces: [SectionChainPiece] // stored (sorted-endpoint) direction
        let costCm: Int
        let eraSlots: [Int32]
        /// Unit MapPoint tangent departing `from` along stored direction (`from -> to`).
        let startDir: (dx: Double, dy: Double)?
        /// Unit MapPoint tangent arriving at `to` along stored direction (`from -> to`).
        let endDir: (dx: Double, dy: Double)?

        func endpoint(at station: Int32) -> (slot: Int32, cm: Int32) {
            if station == from {
                let piece = pieces[0]
                return (piece.slot, piece.startCm)
            }
            let piece = pieces[pieces.count - 1]
            return (piece.slot, piece.endCm)
        }

        /// Unit MapPoint tangent when departing `station` along this edge.
        func departureDir(from station: Int32) -> (dx: Double, dy: Double)? {
            if station == from { return startDir }
            return endDir.map { (-$0.dx, -$0.dy) }
        }

        /// Unit MapPoint tangent when arriving at `station` along this edge.
        func arrivalDir(at station: Int32) -> (dx: Double, dy: Double)? {
            if station == to { return endDir }
            return startDir.map { (-$0.dx, -$0.dy) }
        }

        func connects(to next: Edge, at station: Int32) -> Bool {
            lineKeyId == next.lineKeyId || endpoint(at: station) == next.endpoint(at: station)
        }
    }

    private let junctions: TripConnectivity.Junctions
    private let junctionCodes: [Int32: String]

    // Operator boundaries can have separate surveyed slots. Only the reviewed
    // pair of line IDs at that station and date can bridge those slots.
    private func connects(_ first: Edge, to second: Edge, at station: Int32, dateInt: Int32?) -> Bool {
        if first.lineKeyId == second.lineKeyId { return true }
        let sharedTrack = first.connects(to: second, at: station)
        guard let code = junctionCodes[station], junctions.hasPair(first.lineKey, second.lineKey, at: code)
        else { return sharedTrack && (region != "jp" || first.operatorKey == second.operatorKey) }
        let day = dateInt.map { String(format: "%04d-%02d-%02d", $0 / 10000, $0 / 100 % 100, $0 % 100) }
        return junctions.join(first.lineKey, second.lineKey, at: code, on: day) != nil
    }

    private struct StateKey: Hashable {
        let station: Int32
        let lineKeyId: Int // -1 at start
        let arrivalEdge: Int?
    }

    public let tables: any PackTripSolverTables
    public let region: String
    public let hintsEnabled: Bool

    private let edges: [Edge]
    private let adjacency: [Int32: [Int]]
    private let edgesByCode: [String: Int]
    private let lineKeys: [String]
    private let conventionalKeys: Set<String>
    private let shinkansenKeys: Set<String>
    private let lineKeyIds: [String: Int]
    private let lineKeysByInt: [Int32: Set<String>]
    private let curLineNames: [String]
    private let injectedPatterns: [TrainServicePatterns.Pattern]?

    private let lock = NSLock()
    private var counters = PackTripSolverCounters()
    private var stationOrdCache: [String: Int32?] = [:]
    private var eraCache: [Int32: [(fromInt: Int32, toInt: Int32)]] = [:]
    private var similarityMemo: [String: Double] = [:]
    private var patternCache: [String: PatternHint?] = [:]
    private var patternsResolved: [TrainServicePatterns.Pattern]?
    private var packPatternsResolved: [PackOldDataPattern]?
    private var throughResolved: [PackThroughService]?
    private var pairedResolved: [PackPairedTrack]?
    private var directionCache: [String: Int32?] = [:]

    private struct PatternHint {
        /// JSON-catalog pattern, or nil when pack-sourced (then `packPattern`
        /// is set and stop-name identity evidence is unavailable — compile()
        /// falls through to `stationOrdByNameSimilarity` for such hints).
        let pattern: TrainServicePatterns.Pattern?
        let packPattern: PackOldDataPattern?
        let matchedLineKeys: Set<String>
        let viaOrds: Set<Int32>
    }

    public init(tables: any PackTripSolverTables, region: String,
                hintsEnabled: Bool = true,
                injectedPatterns: [TrainServicePatterns.Pattern]? = nil) {
        self.tables = tables
        self.region = region
        self.hintsEnabled = hintsEnabled
        self.injectedPatterns = injectedPatterns
        let registry = TripConnectivity.Junctions.bundled(region: region)
        self.junctions = registry
        self.junctionCodes = registry.stationCodes.reduce(into: [:]) { lookup, code in
            if let station = tables.stationOrd(region: region, n02Code: code) { lookup[station] = code }
        }
        let started = ContinuousClock.now

        var builtEdges: [Edge] = []
        var adjacency: [Int32: [Int]] = [:]
        var byCode: [String: Int] = [:]
        var keyIds: [String: Int] = [:]
        var skippedUnmapped = 0
        var skippedEmpty = 0

        func lineKeyId(_ key: String) -> Int {
            if let existing = keyIds[key] { return existing }
            let id = keyIds.count
            keyIds[key] = id
            return id
        }

        for code in tables.allIntervalChainCodes() {
            guard let parsed = Self.parseIntervalCode(code) else { continue }
            guard let fromOrd = tables.stationOrd(region: region, n02Code: parsed.first),
                  let toOrd = tables.stationOrd(region: region, n02Code: parsed.second),
                  fromOrd != toOrd
            else { skippedUnmapped += 1; continue }
            let chain = tables.sectionChain(intervalCode: code)
            guard !chain.isEmpty else { skippedEmpty += 1; continue }
            let lineIntRaw = tables.n02LineInt(lineID: parsed.lineKey)
            let lineInt = lineIntRaw >= 0 ? lineIntRaw : (chain.first?.line ?? -1)
            var eraSlots: [Int32] = []
            var cost = 0
            for piece in chain {
                cost += abs(Int(piece.endCm) - Int(piece.startCm))
                if piece.slot >= CompiledTripPack.eraMin, !eraSlots.contains(piece.slot) {
                    eraSlots.append(piece.slot)
                }
            }
            let index = builtEdges.count
            let chordDir: (dx: Double, dy: Double)? = {
                guard let a = tables.stationFallbackMP(ord: fromOrd, date: nil, lineName: nil),
                      let b = tables.stationFallbackMP(ord: toOrd, date: nil, lineName: nil)
                else { return nil }
                let dx = b.x - a.x, dy = b.y - a.y
                let len = hypot(dx, dy)
                return len > 1e-6 ? (dx / len, dy / len) : nil
            }()
            let startDir: (dx: Double, dy: Double)? = {
                for piece in chain where piece.startCm != piece.endCm {
                    if let t = tables.sectionTangent(slot: piece.slot, atCm: piece.startCm, towardCm: piece.endCm) {
                        return t
                    }
                }
                return chordDir
            }()
            let endDir: (dx: Double, dy: Double)? = {
                for piece in chain.reversed() where piece.startCm != piece.endCm {
                    if let rev = tables.sectionTangent(slot: piece.slot, atCm: piece.endCm, towardCm: piece.startCm) {
                        return (-rev.dx, -rev.dy)
                    }
                }
                return chordDir
            }()
            builtEdges.append(Edge(index: index, code: code, lineKey: parsed.lineKey,
                                   lineKeyId: lineKeyId(parsed.lineKey),
                                   operatorKey: PackTextSimilarity.parseLineKey(parsed.lineKey).operatorToken,
                                   lineInt: lineInt,
                                   from: fromOrd, to: toOrd, pieces: chain,
                                   costCm: cost, eraSlots: eraSlots,
                                   startDir: startDir, endDir: endDir))
            byCode[code] = index
            adjacency[fromOrd, default: []].append(index)
            adjacency[toOrd, default: []].append(index)
        }
        // Deterministic adjacency: by code within a station.
        for station in adjacency.keys {
            adjacency[station]?.sort { builtEdges[$0].code < builtEdges[$1].code }
        }

        self.edges = builtEdges
        self.adjacency = adjacency
        self.edgesByCode = byCode
        self.lineKeys = keyIds.keys.sorted()
        let highSpeed = Set(keyIds.keys.filter { PackTextSimilarity.parseLineKey($0).name.contains("新幹線") })
        self.shinkansenKeys = highSpeed
        self.conventionalKeys = Set(keyIds.keys).subtracting(highSpeed)
        self.lineKeyIds = keyIds
        var byInt: [Int32: Set<String>] = [:]
        for edge in builtEdges where edge.lineInt >= 0 {
            byInt[edge.lineInt, default: []].insert(edge.lineKey)
        }
        self.lineKeysByInt = byInt
        self.curLineNames = tables.allCurLineNames()
        counters.graphEdges = builtEdges.count
        counters.skippedUnmappedCodes = skippedUnmapped
        counters.skippedEmptyChains = skippedEmpty
        counters.graphBuildMs = (ContinuousClock.now - started).packSolverSeconds * 1000
    }

    /// `lineID@stationA:stationB[~n]` → (lineKey, A, B) with the occurrence
    /// suffix stripped from station B for lookup. Code *identity* (with
    /// suffix) is kept by callers.
    static func parseIntervalCode(_ code: String) -> (lineKey: String, first: String, second: String)? {
        guard let at = code.firstIndex(of: "@") else { return nil }
        let lineKey = String(code[..<at])
        let rest = code[code.index(after: at)...]
        let parts = rest.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, !lineKey.isEmpty else { return nil }
        var second = String(parts[1])
        if let tilde = second.firstIndex(of: "~") {
            second = String(second[..<tilde])
        }
        guard !parts[0].isEmpty, !second.isEmpty else { return nil }
        return (lineKey, String(parts[0]), second)
    }

    public func snapshotCounters() -> PackTripSolverCounters {
        lock.lock(); defer { lock.unlock() }
        return counters
    }

    public var edgeCount: Int { edges.count }
    public var knownLineKeys: [String] { lineKeys }

    // MARK: - Cached lookups

    private func stationOrd(code: String) -> Int32? {
        lock.lock()
        if let cached = stationOrdCache[code] { lock.unlock(); return cached }
        lock.unlock()
        let value = tables.stationOrd(region: region, n02Code: code)
        lock.lock(); stationOrdCache[code] = value; lock.unlock()
        return value
    }

    private func eraRows(slot: Int32) -> [(fromInt: Int32, toInt: Int32)] {
        lock.lock()
        if let cached = eraCache[slot] { lock.unlock(); return cached }
        lock.unlock()
        let value = tables.eraValidity(slot: slot)
        lock.lock(); eraCache[slot] = value; lock.unlock()
        return value
    }

    private func directionOrdCm(lineInt: Int32, stationOrd: Int32) -> Int32? {
        let key = "\(lineInt):\(stationOrd)"
        lock.lock()
        if let cached = directionCache[key] { lock.unlock(); return cached }
        lock.unlock()
        let value = tables.lineDirectionOrdCm(lineInt: lineInt, stationOrd: stationOrd)
        lock.lock(); directionCache[key] = value; lock.unlock()
        return value
    }

    /// Pack patterns, loaded lazily once (empty = JSON transition fallback).
    private func resolvePackPatterns() -> [PackOldDataPattern] {
        lock.lock()
        if let packPatternsResolved { lock.unlock(); return packPatternsResolved }
        lock.unlock()
        let patterns = tables.oldDataPatterns()
        lock.lock()
        packPatternsResolved = patterns
        counters.packPatternsLoaded = patterns.count
        lock.unlock()
        return patterns
    }

    private func resolveThroughServices() -> [PackThroughService] {
        lock.lock()
        if let throughResolved { lock.unlock(); return throughResolved }
        lock.unlock()
        let rows = tables.throughServices()
        lock.lock()
        throughResolved = rows
        counters.throughServicesLoaded = rows.count
        lock.unlock()
        return rows
    }

    private func resolvePairedTracks() -> [PackPairedTrack] {
        lock.lock()
        if let pairedResolved { lock.unlock(); return pairedResolved }
        lock.unlock()
        let rows = tables.pairedTracks()
        lock.lock(); pairedResolved = rows; lock.unlock()
        return rows
    }

    private func similarityScore(_ hint: String, _ key: String, _ mode: Int) -> Double {
        // mode 0 = name forms, 1 = operator forms
        let memoKey = "\(mode)\u{1f}\(hint)\u{1f}\(key)"
        lock.lock()
        if let hit = similarityMemo[memoKey] {
            counters.similarityMemoHits += 1
            lock.unlock()
            return hit
        }
        lock.unlock()
        let value = mode == 0
            ? PackTextSimilarity.matchScore(hint: hint, lineKey: key)
            : PackTextSimilarity.operatorScore(hint: hint, lineKey: key)
        lock.lock()
        similarityMemo[memoKey] = value
        counters.similarityMemoMisses += 1
        lock.unlock()
        return value
    }

    private func bumpCounter(_ change: (inout PackTripSolverCounters) -> Void) {
        lock.lock(); change(&counters); lock.unlock()
    }

    // MARK: - Pattern hints

    /// Train patterns are loaded lazily, once per solver instance, and only
    /// for JP trips carrying number/type/company evidence. Other regions
    /// degrade to no patterns.
    private func resolvePatterns() -> [TrainServicePatterns.Pattern] {
        lock.lock()
        if let patternsResolved { lock.unlock(); return patternsResolved }
        lock.unlock()
        let started = ContinuousClock.now
        // Production patterns come from the pack table (all shipped packs
        // carry ODT1 patterns since Phase 2); the bundled JSON catalog is
        // no longer loaded here. Injection remains for tests only.
        let patterns = injectedPatterns ?? []
        let ms = (ContinuousClock.now - started).packSolverSeconds * 1000
        lock.lock()
        patternsResolved = patterns
        counters.patternIndexBuildMs = ms
        counters.patternsLoaded = patterns.count
        lock.unlock()
        return patterns
    }

    private func patternHint(for train: Train) -> PatternHint? {
        guard hintsEnabled else { return nil }
        let hasEvidence = !train.number.trimmingCharacters(in: .whitespaces).isEmpty
            || train.trainType != nil || train.company != nil
        guard hasEvidence else { return nil }
        let parsed = TrainNumberParser.parse(train.number)
        let cacheKey = [parsed?.name ?? "", String(parsed?.number ?? -1),
                        train.company ?? "", train.date ?? "",
                        train.stops.map { $0.n02StationCode ?? $0.name }.joined(separator: ",")]
            .joined(separator: "\u{1f}")
        lock.lock()
        if let cached = patternCache[cacheKey] { lock.unlock(); return cached }
        lock.unlock()

        // Pack patterns first (any region, sole production source since
        // Phase 2 packs carry ODT1). The JSON-shaped path below now only
        // ever sees injected test patterns (resolvePatterns no longer
        // loads the bundled catalog).
        if let packResult = scorePackPatterns(train: train, parsedName: parsed?.name,
                                              number: parsed?.number) {
            lock.lock(); patternCache[cacheKey] = packResult; lock.unlock()
            return packResult
        }
        guard region == "jp" else {
            lock.lock(); patternCache.updateValue(nil, forKey: cacheKey); lock.unlock()
            return nil
        }
        let result = scorePatterns(train: train, parsedName: parsed?.name,
                                   number: parsed?.number)
        lock.lock(); patternCache[cacheKey] = result; lock.unlock()
        return result
    }

    /// Both formats rank by number, overlap and name. Each supplies its own
    /// stop evidence and stable tie-break ID. A tied rival service gives no hint.
    private struct PatternScore {
        let index: Int
        let id: String
        let service: String
        let numberHit: Bool
        let overlap: Double
        let nameScore: Double

        init?(index: Int, id: String, service: String, name: String,
              candidates: [String], numberHit: Bool, overlap: Double) {
            var best = 0.0
            for candidate in candidates {
                best = max(best, PackTextSimilarity.score(candidate, name),
                           PackTextSimilarity.score(candidate, service))
            }
            guard numberHit || best >= PackTextSimilarity.matchThreshold else { return nil }
            self.index = index
            self.id = id
            self.service = service
            self.numberHit = numberHit
            self.overlap = overlap
            self.nameScore = best
        }

        static func winner(in scores: [Self]) -> Int? {
            guard let top = scores.max(by: { a, b in
                if a.numberHit != b.numberHit { return !a.numberHit && b.numberHit }
                if a.overlap != b.overlap { return a.overlap < b.overlap }
                if a.nameScore != b.nameScore { return a.nameScore < b.nameScore }
                return a.id > b.id
            }) else { return nil }
            let ambiguous = scores.contains {
                $0.id != top.id && $0.service != top.service && $0.numberHit == top.numberHit
                    && abs($0.overlap - top.overlap) < 0.001 && abs($0.nameScore - top.nameScore) < 0.001
            }
            return ambiguous ? nil : top.index
        }
    }

    /// Score pack (v2.2) patterns for one train. Mirrors the JSON scoring
    /// (number hit or service-name score ≥ threshold, stop-overlap evidence,
    /// ambiguity → no hint), with one documented leniency: a pattern whose
    /// stops could not be resolved to pack ords (empty `stopOrds`) or with a
    /// train-number hit is not overlap-filtered, since pack ord resolution
    /// is builder-side and a stringently empty overlap would silently drop
    /// every pattern on an incompletely mapped pack.
    private func scorePackPatterns(train: Train, parsedName: String?, number: Int?) -> PatternHint? {
        let patterns = resolvePackPatterns()
        guard !patterns.isEmpty else { return nil }
        var tripOrdSet: Set<Int32> = []
        for stop in train.stops where stop.stopType != "pass_through" {
            if let code = stop.n02StationCode, !code.isEmpty, let ord = stationOrd(code: code) {
                tripOrdSet.insert(ord)
            } else if let ord = tables.stationOrdByNameSimilarity(name: stop.name, highlightLineKeys: []) {
                tripOrdSet.insert(ord)
            }
        }
        let tripStopCount = tripOrdSet.count
        let dayInt = dateInt(train.date)

        // Strip common Japanese train-class prefixes ("特急 ", "新幹線 ", "急行 ", "快速 ")
        // when comparing against ODT service names like "はやぶさ", "はるか", "ソニック".
        let strippedParsedName: String? = parsedName.flatMap { raw in
            var s = raw.trimmingCharacters(in: .whitespaces)
            for prefix in ["新幹線", "特急", "急行", "快速", "普通"] {
                if s.hasPrefix(prefix) && s.count > prefix.count {
                    s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                }
            }
            return s.isEmpty || s == raw ? nil : s
        }

        let names = [strippedParsedName, parsedName, train.numberEn, train.number].compactMap { $0 }.filter { !$0.isEmpty }
        var scores: [PatternScore] = []
        for (index, pattern) in patterns.enumerated() {
            if let dayInt {
                if pattern.fromInt != 0 && dayInt < pattern.fromInt { continue }
                if pattern.toInt != 0 && dayInt >= pattern.toInt { continue }
            }
            var numberHit = false
            if let number {
                for entry in pattern.numbers where Int(entry.number) == number {
                    if let dayInt {
                        if entry.fromInt != 0 && dayInt < entry.fromInt { continue }
                        if entry.toInt != 0 && dayInt >= entry.toInt { continue }
                    }
                    numberHit = true
                }
            }
            let requiredHit = pattern.stopOrds.filter { tripOrdSet.contains($0) }.count
            let optionalHit = pattern.optionalStopOrds.filter { tripOrdSet.contains($0) }.count
            let covered = Double(requiredHit) + 0.5 * Double(optionalHit)
            let byTrip = tripStopCount > 0 ? min(1.0, covered / Double(tripStopCount)) : 0
            let byPattern = !pattern.stopOrds.isEmpty ? min(1.0, covered / Double(pattern.stopOrds.count)) : 0
            let overlap = max(byTrip, byPattern)
            let hasStops = !pattern.stopOrds.isEmpty || !pattern.optionalStopOrds.isEmpty
            if hasStops && !numberHit && overlap < 0.5 { continue }
            if let score = PatternScore(index: index, id: pattern.serviceId, service: pattern.serviceId,
                                        name: pattern.name, candidates: names, numberHit: numberHit, overlap: overlap) {
                scores.append(score)
            }
        }
        guard let index = PatternScore.winner(in: scores) else { return nil }
        let winner = patterns[index]

        var matchedKeys: Set<String> = []
        for (index, key) in winner.lineKeys.enumerated() {
            // A service can mix exact IDs with unresolved Japanese route names.
            // N02 shortens 東海道本線 to 東海道線, likewise 山陽 and 山陰.
            if lineKeys.contains(key) {
                matchedKeys.insert(key)
            } else if region == "jp", ["東海道本線", "山陽本線", "山陰本線"].contains(key) {
                let short = String(key.dropLast(2)) + "線"
                for id in lineKeys {
                    let name = PackTextSimilarity.parseLineKey(id).name
                    if name == key || name == short { matchedKeys.insert(id) }
                }
            }
            if index < winner.lineInts.count, winner.lineInts[index] >= 0,
               let byInt = lineKeysByInt[winner.lineInts[index]] {
                matchedKeys.formUnion(byInt)
            }
        }
        if matchedKeys.isEmpty {
            for key in lineKeys {
                for lineName in winner.lineKeys
                where similarityScore(lineName, key, 0) >= PackTextSimilarity.matchThreshold {
                    matchedKeys.insert(key)
                    break
                }
            }
        }
        return PatternHint(pattern: nil, packPattern: winner,
                           matchedLineKeys: matchedKeys, viaOrds: Set(winner.viaOrds))
    }

    private func scorePatterns(train: Train, parsedName: String?, number: Int?) -> PatternHint? {
        let patterns = resolvePatterns()
        guard !patterns.isEmpty else { return nil }
        let tripCodes = train.stops.compactMap(\.n02StationCode)
        let tripCodeSet = Set(tripCodes)
        let day = train.date

        let names = [parsedName, train.numberEn, train.number].compactMap { $0 }.filter { !$0.isEmpty }
        var scores: [PatternScore] = []
        for (index, pattern) in patterns.enumerated() {
            let required = pattern.stopRefs.map(\.sourceCode)
            let optional = pattern.optionalStopRefs.map(\.sourceCode)
            let requiredHit = required.filter { tripCodeSet.contains($0) }
            let optionalHit = optional.filter { tripCodeSet.contains($0) }
            // Order evidence: required hits must appear in trip order.
            var inOrder = true
            var cursor = tripCodes.startIndex
            for code in requiredHit {
                guard let found = tripCodes[cursor...].firstIndex(of: code) else {
                    inOrder = false; break
                }
                cursor = tripCodes.index(after: found)
            }
            guard inOrder else { continue }
            let covered = Double(requiredHit.count) + 0.5 * Double(optionalHit.count)
            let overlap = tripCodes.isEmpty ? 0 : covered / Double(tripCodes.count)
            guard overlap >= 0.5 else { continue }
            if let day, pattern.applicability(on: day) == .notApplicable { continue }
            var numberHit = false
            if let number, let variants = pattern.variants {
                for revision in variants.revisions {
                    if let day, !revision.covers(day) { continue }
                    for variant in revision.patterns {
                        for group in variant.trains where group.numbers.contains(number) {
                            numberHit = true
                        }
                    }
                }
            }
            if let score = PatternScore(index: index, id: pattern.id, service: pattern.serviceId,
                                        name: pattern.name, candidates: names, numberHit: numberHit, overlap: overlap) {
                scores.append(score)
            }
        }
        guard let index = PatternScore.winner(in: scores) else { return nil }
        let winner = patterns[index]

        var matchedKeys: Set<String> = []
        for key in lineKeys {
            for lineName in winner.lines
            where similarityScore(lineName, key, 0) >= PackTextSimilarity.matchThreshold {
                matchedKeys.insert(key)
                break
            }
        }
        var viaOrds: Set<Int32> = []
        for viaName in winner.via {
            if let ord = tables.stationOrdByNameSimilarity(name: viaName,
                                                           highlightLineKeys: Array(matchedKeys)) {
                viaOrds.insert(ord)
            }
        }
        return PatternHint(pattern: winner, packPattern: nil,
                           matchedLineKeys: matchedKeys, viaOrds: viaOrds)
    }

    // MARK: - Dijkstra

    private struct DijkstraPath {
        let edgeIndices: [Int]
        let stations: [Int32]
        let pureCm: Int
        let transfers: Int
        let cost: Int
    }

    private func edgeEraOK(_ edge: Edge, dateInt: Int32?) -> Bool {
        guard let dateInt else { return true }
        for slot in edge.eraSlots {
            let rows = eraRows(slot: slot)
            guard !rows.isEmpty else { continue }
            let covered = rows.contains { row in
                (row.fromInt == 0 || row.fromInt <= dateInt)
                    && (row.toInt == 0 || dateInt < row.toInt)
            }
            if !covered { return false }
        }
        return true
    }

    /// True when changing lines at `station` from the arrival edge to `edge`
    /// is a pack through-service join for the leg date (undated legs ignore
    /// the window, as era windows do). Single shared station only.
    private func isThroughTransfer(arrivalEdge: Int?, edge: Edge, station: Int32,
                                   dateInt: Int32?) -> Bool {
        guard let arrivalEdge, edges.indices.contains(arrivalEdge) else { return false }
        let from = edges[arrivalEdge]
        for row in resolveThroughServices()
        where row.fromStationOrd == station && row.toStationOrd == station {
            if let dateInt {
                if row.fromInt != 0 && dateInt < row.fromInt { continue }
                if row.toInt != 0 && dateInt >= row.toInt { continue }
            }
            let forward = (row.fromLineKey == from.lineKey || (row.fromLineInt >= 0 && row.fromLineInt == from.lineInt))
                && (row.toLineKey == edge.lineKey || (row.toLineInt >= 0 && row.toLineInt == edge.lineInt))
            let backward = (row.toLineKey == from.lineKey || (row.toLineInt >= 0 && row.toLineInt == from.lineInt))
                && (row.fromLineKey == edge.lineKey || (row.fromLineInt >= 0 && row.fromLineInt == edge.lineInt))
            if forward || backward { return true }
        }
        return false
    }

    /// Dijkstra over (station, arrival lineKey). Primary key penalized
    /// cost, secondary −viaHits (demo via ordering as tie-break).
    /// `directionOK` (edge, fromStation, toStation) is the trackPreference
    /// filter for the tier calling; through transfers waive `transferCm`
    /// and earn `throughViaBonus` secondary units. `maxPops` bounds heap
    /// pops for edge-banning alternative hunts only (see
    /// ``alternativeHuntMaxPops``); `nil` (every primary/tier search) is
    /// unbounded. Exceeding the budget aborts the hunt with `nil`,
    /// indistinguishable from a failed (disconnected) re-run.
    private func dijkstra(from: Int32, to: Int32,
                          allowed: (Edge) -> Bool,
                          penalty: (Edge) -> Int,
                          viaOrds: Set<Int32>,
                          dateInt: Int32?,
                          directionOK: (_ edge: Edge, _ fromStation: Int32, _ toStation: Int32) -> Bool = { _, _, _ in true },
                          entryDir: (dx: Double, dy: Double)? = nil,
                          exitDir: (dx: Double, dy: Double)? = nil,
                          maxPops: Int? = nil) -> DijkstraPath? {
        if from == to {
            return DijkstraPath(edgeIndices: [], stations: [from], pureCm: 0, transfers: 0, cost: 0)
        }
        struct DistEntry { let cost: Int; let negVia: Int }
        struct HeapItem: Comparable {
            let cost: Int; let negVia: Int; let seq: Int
            let state: StateKey
            static func < (a: HeapItem, b: HeapItem) -> Bool {
                (a.cost, a.negVia, a.seq) < (b.cost, b.negVia, b.seq)
            }
        }
        func isBetter(_ a: DistEntry, than b: DistEntry?) -> Bool {
            guard let b else { return true }
            return (a.cost, a.negVia) < (b.cost, b.negVia)
        }
        var dist: [StateKey: DistEntry] = [:]
        var prev: [StateKey: (from: StateKey, edge: Int)] = [:]
        var heap: [HeapItem] = []
        var seq = 0
        func push(_ item: HeapItem) {
            heap.append(item)
            var i = heap.count - 1
            while i > 0 {
                let parent = (i - 1) / 2
                if heap[parent] <= heap[i] { break }
                heap.swapAt(parent, i); i = parent
            }
        }
        func pop() -> HeapItem? {
            guard !heap.isEmpty else { return nil }
            let top = heap[0]
            let last = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = last
                var i = 0
                while true {
                    let left = 2 * i + 1, right = left + 1
                    var smallest = i
                    if left < heap.count, heap[left] < heap[smallest] { smallest = left }
                    if right < heap.count, heap[right] < heap[smallest] { smallest = right }
                    if smallest == i { break }
                    heap.swapAt(i, smallest); i = smallest
                }
            }
            return top
        }
        let start = StateKey(station: from, lineKeyId: -1, arrivalEdge: nil)
        dist[start] = DistEntry(cost: 0, negVia: 0)
        seq += 1
        push(HeapItem(cost: 0, negVia: 0, seq: seq, state: start))

        var pops = 0
        while let item = pop() {
            pops += 1
            if let maxPops, pops > maxPops { return nil }
            let current = item.state
            guard let best = dist[current], best.cost == item.cost, best.negVia == item.negVia else { continue }
            if current.station == to {
                var edgeIndices: [Int] = []
                var stations: [Int32] = [current.station]
                var pure = 0
                var transfers = 0
                var state = current
                var lastLineKeyId = current.lineKeyId
                while let step = prev[state] {
                    edgeIndices.append(step.edge)
                    pure += edges[step.edge].costCm
                    if lastLineKeyId != -1, edges[step.edge].lineKeyId != lastLineKeyId {
                        transfers += 1
                    }
                    lastLineKeyId = edges[step.edge].lineKeyId
                    state = step.from
                    stations.append(state.station)
                }
                _ = lastLineKeyId
                return DijkstraPath(edgeIndices: Array(edgeIndices.reversed()),
                                    stations: Array(stations.reversed()),
                                    pureCm: pure, transfers: transfers, cost: item.cost)
            }
            for edgeIndex in adjacency[current.station] ?? [] {
                let edge = edges[edgeIndex]
                if let arrival = current.arrivalEdge,
                   !connects(edges[arrival], to: edge, at: current.station, dateInt: dateInt) { continue }
                guard allowed(edge), edgeEraOK(edge, dateInt: dateInt) else { continue }
                let nextStation = edge.from == current.station ? edge.to : edge.from
                guard directionOK(edge, current.station, nextStation) else { continue }
                let lineChange = current.lineKeyId != -1 && current.lineKeyId != edge.lineKeyId
                let through = lineChange && isThroughTransfer(
                    arrivalEdge: current.arrivalEdge, edge: edge,
                    station: current.station, dateInt: dateInt)
                let transfer = lineChange ? (through ? 0 : Self.transferCm) : 0
                // Physical track turn-continuity cost: strongly discourage sharp >90°
                // backwards bends when entering a loop/junction from the previous leg,
                // passing through a non-stop intermediate junction, or arriving backwards
                // relative to the next leg's continuation (e.g., express trains entering
                // Osaka Loop from Hanwa Line take the smooth left/west loop instead of
                // bending backwards onto the east loop).
                var turnPenalty = 0
                if let outDir = edge.departureDir(from: current.station) {
                    if let arrivalIdx = current.arrivalEdge {
                        if let inDir = edges[arrivalIdx].arrivalDir(at: current.station) {
                            let dot = inDir.dx * outDir.dx + inDir.dy * outDir.dy
                            if dot < -0.35 {
                                turnPenalty += Int(((-dot) - 0.35) * 400_000.0)
                            }
                        }
                    } else if let entryDir {
                        let dot = entryDir.dx * outDir.dx + entryDir.dy * outDir.dy
                        if dot < 0.0 {
                            turnPenalty += Int((-dot) * 300_000.0)
                        }
                    }
                }
                if nextStation == to, let exitDir, let arrDir = edge.arrivalDir(at: nextStation) {
                    let dot = arrDir.dx * exitDir.dx + arrDir.dy * exitDir.dy
                    if dot < 0.0 {
                        turnPenalty += Int((-dot) * 200_000.0)
                    }
                }
                let viaBonus = (viaOrds.contains(nextStation) ? 1 : 0)
                    + (through ? Self.throughViaBonus : 0)
                let entry = DistEntry(
                    cost: best.cost + edge.costCm + transfer + turnPenalty + penalty(edge),
                    negVia: best.negVia - viaBonus)
                let next = StateKey(station: nextStation, lineKeyId: edge.lineKeyId, arrivalEdge: edgeIndex)
                if isBetter(entry, than: dist[next]) {
                    dist[next] = entry
                    prev[next] = (from: current, edge: edgeIndex)
                    seq += 1
                    push(HeapItem(cost: entry.cost, negVia: entry.negVia, seq: seq, state: next))
                }
            }
        }
        return nil
    }

    // MARK: - Validation layer (demo validate + F3 suspect + ambiguity)

    /// One validation failure: demo code + position in the interval
    /// sequence. Internal (not private) so host tests can assert codes
    /// directly via ``validationFailure(edgeIndices:from:to:dateInt:)``.
    struct ValidationFailure: Equatable {
        let code: String
        let edgePosition: Int
    }

    /// Validate a candidate interval sequence, transplanting the demo's
    /// `Rail.validate` pair rules to pack intervals (atomic; their piece
    /// chains were pre-validated by the pack builder):
    ///
    /// - era/date: every piece's slot validity rows (any slot carrying
    ///   rows, not only eraMin slots — the graph filter covers eraMin
    ///   slots, this recheck is per-piece for the leg date) must cover
    ///   `dateInt` → else `not_valid_on_date`. Undated legs skip.
    /// - station continuity: each interval must be incident to the
    ///   station the previous interval ended at, the walk must start at
    ///   `from` and end at `to` → else `no_connection`.
    /// - joins: consecutive intervals must ``Edge/connects(to:at:)``
    ///   (same lineKey, or the same platform slot+cm at the join
    ///   station). Failure on the same lineKey is `impossible_turn`
    ///   (demo: same line at a junction with no connection row), across
    ///   lines `no_connection`. Note the same-line branch is unreachable
    ///   while `connects` admits every same-lineKey join at a station —
    ///   the pack carries no connection table, so that demo check is a
    ///   no-op by construction (see report mapping).
    /// - inside an interval: consecutive pieces of the SAME slot must be
    ///   chain-contiguous in travel direction (gap → `no_connection`) and
    ///   monotonic (a direction sign flip between them is a reversal away
    ///   from any station → `reversal_not_at_station`; reversals AT a join
    ///   station are the interval-atomic norm and are allowed). Pieces of
    ///   successive slots are builder-ordered section adjacencies whose cm
    ///   offsets live on different slots (and whose stored orientations
    ///   may alternate), so no cm relation is checked across a slot
    ///   change — that adjacency is pre-validated by the pack builder.
    func validationFailure(edgeIndices: [Int], from: Int32, to: Int32,
                           dateInt: Int32?) -> ValidationFailure? {
        guard !edgeIndices.isEmpty else { return nil }
        // Era/date pass over all pieces first (demo validate order).
        for (position, edgeIndex) in edgeIndices.enumerated() {
            guard edges.indices.contains(edgeIndex) else {
                return ValidationFailure(code: "no_connection", edgePosition: position)
            }
            if let dateInt {
                for piece in edges[edgeIndex].pieces {
                    let rows = eraRows(slot: piece.slot)
                    guard !rows.isEmpty else { continue }
                    let covered = rows.contains { row in
                        (row.fromInt == 0 || row.fromInt <= dateInt)
                            && (row.toInt == 0 || dateInt < row.toInt)
                    }
                    if !covered {
                        return ValidationFailure(code: "not_valid_on_date",
                                                 edgePosition: position)
                    }
                }
            }
        }
        var current = from
        var previous: Edge? = nil
        for (position, edgeIndex) in edgeIndices.enumerated() {
            let edge = edges[edgeIndex]
            guard edge.from == current || edge.to == current else {
                return ValidationFailure(code: "no_connection", edgePosition: position)
            }
            if let previous,
               !connects(previous, to: edge, at: current, dateInt: dateInt) {
                let code = previous.lineKeyId == edge.lineKeyId
                    ? "impossible_turn" : "no_connection"
                return ValidationFailure(code: code, edgePosition: position)
            }
            let forward = edge.from == current
            // Piece chain in travel direction, scoped to consecutive
            // pieces of the same slot (see doc comment: cross-slot cm
            // offsets are per-slot and orientations may alternate).
            if edge.pieces.isEmpty {
                return ValidationFailure(code: "no_connection", edgePosition: position)
            }
            var runSlot: Int32? = nil
            var runEnd: Int32? = nil
            var runSign = 0
            let ordered: [SectionChainPiece] = forward
                ? edge.pieces : Array(edge.pieces.reversed())
            for piece in ordered {
                let startCm = forward ? piece.startCm : piece.endCm
                let endCm = forward ? piece.endCm : piece.startCm
                let delta = Int(endCm) - Int(startCm)
                let sign = delta > 0 ? 1 : (delta < 0 ? -1 : 0)
                if piece.slot == runSlot {
                    if let runEnd, runEnd != startCm {
                        return ValidationFailure(code: "no_connection",
                                                 edgePosition: position)
                    }
                    if sign != 0 {
                        if runSign != 0, sign != runSign {
                            return ValidationFailure(
                                code: "reversal_not_at_station", edgePosition: position)
                        }
                        runSign = sign
                    }
                } else {
                    runSlot = piece.slot
                    runSign = sign
                }
                runEnd = endCm
            }
            previous = edge
            current = forward ? edge.to : edge.from
        }
        guard current == to else {
            return ValidationFailure(code: "no_connection",
                                     edgePosition: edgeIndices.count - 1)
        }
        return nil
    }

    /// Demo `validate(refs)`: nil = physically possible path, else code.
    private func validate(_ path: DijkstraPath, from: Int32, to: Int32,
                          dateInt: Int32?) -> String? {
        validationFailure(edgeIndices: path.edgeIndices, from: from, to: to,
                          dateInt: dateInt)?.code
    }

    /// Demo F3 suspect test (Swift `Solver.suspect` semantics — the two
    /// guards OR: exceeding official×1.10, OR exceeding the straight-line
    /// ratio by the minimum excess. The ratio guard therefore also catches
    /// a hinted-subgraph shortest path that is itself a huge detour
    /// (official defined from the same hint set cannot fire there).
    func isSuspect(cm: Int, official: Int?, straight: Int?) -> Bool {
        if let official, Double(cm) > Double(official) * (1 + Self.officialTol) {
            return true
        }
        guard let straight, straight > 0 else { return false }
        return Double(cm) > Self.detourRatio * Double(straight)
            && cm - straight > Self.detourMinExcessCm
    }

    /// Straight-line centimetres between station fallback points:
    /// pack map points → lon/lat (``StrokeProjection/coordinate(_:)``) →
    /// haversine (demo `straightCm`). Nil when either endpoint lacks a
    /// fallback (ratio guard skipped, per adaptation spec).
    func straightLineCm(from: Int32, to: Int32, date: String?) -> Int? {
        guard let a = tables.stationFallbackMP(ord: from, date: date, lineName: nil),
              let b = tables.stationFallbackMP(ord: to, date: date, lineName: nil)
        else { return nil }
        let ca = StrokeProjection.coordinate(StrokePoint(x: a.x, y: a.y))
        let cb = StrokeProjection.coordinate(StrokePoint(x: b.x, y: b.y))
        let p = Double.pi / 180
        let s1 = sin((cb.lat - ca.lat) * p / 2)
        let s2 = sin((cb.lon - ca.lon) * p / 2)
        let h = s1 * s1 + cos(ca.lat * p) * cos(cb.lat * p) * s2 * s2
        let clamped = min(1.0, max(0.0, h))
        return Int((2 * 6371008.8 * asin(sqrt(clamped)) * 100).rounded(.toNearestOrEven))
    }

    /// Bounded alternatives (demo alternatives.py spirit): ban one
    /// interval edge of the current best at a time and re-run the tier
    /// search, collecting up to ``maxCandidatesPerLeg`` distinct paths.
    /// An invalid primary's offending edge is banned first. Attempts are
    /// capped (2 for a valid primary — two successful bans still yield
    /// the 3-candidate bound — 6 when hunting a valid replacement) so
    /// linear legs, where every ban disconnects and a failed re-run
    /// exhausts the state space, do not pay a re-run per interval. Each
    /// re-run is additionally a budgeted hunt (``alternativeHuntMaxPops``
    /// heap pops, demo `MAX_POPS` equivalent): a failed re-run on a linear
    /// leg otherwise pops every reachable state before returning `nil`,
    /// which is the hints-off census cost. Budget exhaustion returns
    /// `nil` — no candidate — exactly like a disconnected re-run; the
    /// unbounded primary in `collected[0]` is unaffected.
    private func candidatePaths(primary: DijkstraPath, from: Int32, to: Int32,
                                dateInt: Int32?,
                                rerun: (Set<Int>) -> DijkstraPath?) -> [DijkstraPath] {
        var collected: [DijkstraPath] = [primary]
        var seen: Set<[Int]> = [primary.edgeIndices]
        var banOrder: [Int] = []
        var primaryInvalid = false
        if let failure = validationFailure(edgeIndices: primary.edgeIndices,
                                           from: from, to: to, dateInt: dateInt),
           primary.edgeIndices.indices.contains(failure.edgePosition) {
            primaryInvalid = true
            banOrder.append(primary.edgeIndices[failure.edgePosition])
        }
        for edgeIndex in primary.edgeIndices where !banOrder.contains(edgeIndex) {
            banOrder.append(edgeIndex)
        }
        let maxAttempts = primaryInvalid ? 6 : 2
        var attempts = 0
        var cursor = 0
        while cursor < banOrder.count, attempts < maxAttempts,
              collected.count < Self.maxCandidatesPerLeg {
            let banned = banOrder[cursor]
            cursor += 1
            attempts += 1
            guard let alt = rerun([banned]) else { continue }
            // An invalid alternative's offending edge is worth banning
            // next (still within the attempt budget).
            if let failure = validationFailure(edgeIndices: alt.edgeIndices,
                                               from: from, to: to, dateInt: dateInt),
               alt.edgeIndices.indices.contains(failure.edgePosition) {
                let offender = alt.edgeIndices[failure.edgePosition]
                if !banOrder.contains(offender) {
                    banOrder.insert(offender, at: cursor)
                }
            }
            if seen.insert(alt.edgeIndices).inserted {
                collected.append(alt)
            }
        }
        return collected
    }

    private struct CandidateResolution {
        var chosen: DijkstraPath?
        var outcome: PackTripLegOutcome
        var retainedCount: Int
        var firstValidationError: String?
        var suspectRejected: Bool
    }

    private func bumpCandidatesHistogram(_ count: Int) {
        bumpCounter { $0.candidatesPerLeg[count, default: 0] += 1 }
    }

    /// Demo `accept` + suspect filter + dedup + viaHit sort + ambiguity,
    /// adapted to pack tiers. `failureReason`/`failureCodes` preserve the
    /// pre-existing tier failure diagnostics (authoredPathBroken /
    /// hintRestricted / noConnection) when every candidate is invalid;
    /// the first validation code is retained in notes and counted in
    /// ``PackTripSolverCounters/validationFailuresByReason``.
    ///
    /// Ordering adaptation: the demo sorts purely by (viaHit desc, cm
    /// asc) because its candidates are pure paths. Pack search tiers
    /// carry their own objective (penalty cost / transfer cost), so the
    /// pack order is (viaHit desc, tier cost asc, cm asc, generation
    /// order) — otherwise a shorter unpenalized alternative generated by
    /// edge-banning would silently override the tier's penalized choice.
    /// Ambiguity still uses the demo cm-ratio rule symmetrically.
    private func resolveCandidates(
        _ candidates: [DijkstraPath], method: String,
        from: Int32, to: Int32, dateInt: Int32?, viaOrds: Set<Int32>,
        official: Int?, straight: Int?, applySuspect: Bool,
        failureReason: String, failureCodes: [String] = [],
        notes: [String], recordHistogram: Bool = true
    ) -> CandidateResolution {
        var resultNotes = notes
        func failedOutcome(reason: String, codes: [String],
                           status: String, extraNotes: [String]) -> PackTripLegOutcome {
            PackTripLegOutcome(legIndex: 0, fromStopIndex: 0, toStopIndex: 0,
                               method: "failed", reason: reason, codes: codes,
                               notes: resultNotes + extraNotes, status: status)
        }
        var firstErr: String? = nil
        var valid: [DijkstraPath] = []
        valid.reserveCapacity(candidates.count)
        for candidate in candidates {
            if let code = validate(candidate, from: from, to: to, dateInt: dateInt) {
                if firstErr == nil { firstErr = code }
                bumpCounter { $0.validationFailuresByReason[code, default: 0] += 1 }
            } else {
                valid.append(candidate)
            }
        }
        if let firstErr { resultNotes.append("validation:\(firstErr)") }
        if valid.isEmpty {
            // Speculative resolutions (similarity tier, recordHistogram ==
            // false) fall through to the next tier: count the validation
            // drops above, but not a leg failure or a histogram entry.
            if recordHistogram {
                bumpCounter { $0.legsByFailure[failureReason, default: 0] += 1 }
                bumpCandidatesHistogram(0)
            }
            return CandidateResolution(
                chosen: nil,
                outcome: failedOutcome(reason: failureReason, codes: failureCodes,
                                       status: "failed", extraNotes: []),
                retainedCount: 0, firstValidationError: firstErr, suspectRejected: false)
        }
        if applySuspect {
            let kept = valid.filter {
                !isSuspect(cm: $0.pureCm, official: official, straight: straight)
            }
            if kept.isEmpty {
                // Demo: all candidates suspect -> status suspect, no
                // candidate retained. Pack adaptation: the leg gaps
                // (no refs) but the trip is still emitted (see class doc).
                bumpCounter {
                    $0.legsBySuspect += 1
                    $0.legsByFailure["suspect_detour", default: 0] += 1
                }
                if recordHistogram { bumpCandidatesHistogram(0) }
                return CandidateResolution(
                    chosen: nil,
                    outcome: failedOutcome(reason: "suspect_detour", codes: [],
                                           status: "suspect",
                                           extraNotes: ["suspect_detour"]),
                    retainedCount: 0, firstValidationError: firstErr,
                    suspectRejected: true)
            }
            valid = kept
        }
        // Dedup by interval sequence (pack equivalent of demo refs dedup).
        var seen: Set<[Int]> = []
        var deduped: [(path: DijkstraPath, generation: Int)] = []
        for (generation, path) in valid.enumerated()
        where seen.insert(path.edgeIndices).inserted {
            deduped.append((path, generation))
        }
        let scored = deduped.map { entry -> (path: DijkstraPath, viaHit: Int, generation: Int) in
            let viaHit = Set(entry.path.stations).intersection(viaOrds).count
            return (entry.path, viaHit, entry.generation)
        }.sorted { a, b in
            if a.viaHit != b.viaHit { return a.viaHit > b.viaHit }
            if a.path.cost != b.path.cost { return a.path.cost < b.path.cost }
            if a.path.pureCm != b.path.pureCm { return a.path.pureCm < b.path.pureCm }
            return a.generation < b.generation
        }
        let top = scored[0]
        let tied = scored.dropFirst().filter { other in
            let lo = min(top.path.pureCm, other.path.pureCm)
            let hi = max(top.path.pureCm, other.path.pureCm)
            return top.viaHit == other.viaHit && Double(hi) <= 1.05 * Double(lo)
        }
        let ambiguous = !tied.isEmpty && (region == "jp" || tied[0].generation == scored[1].generation)
        if ambiguous {
            bumpCounter { $0.legsByAmbiguous += 1 }
        }
        if recordHistogram { bumpCandidatesHistogram(scored.count) }
        let chosen = scored[0].path
        var outcome = PackTripLegOutcome(
            legIndex: 0, fromStopIndex: 0, toStopIndex: 0, method: method,
            codes: codes(of: chosen), cm: chosen.pureCm,
            transfers: chosen.transfers, notes: resultNotes,
            status: ambiguous ? "ambiguous" : "ok", ambiguous: ambiguous)
        if ambiguous, region == "jp" {
            // A different slot with the same ordered stations and passenger
            // line need not conceal visits. Never infer a physical join here.
            let different = tied.first { other in
                if chosen.stations != other.path.stations { return true }
                return zip(chosen.edgeIndices, other.path.edgeIndices).contains { a, b in
                    if a == b { return false }
                    let lhs = PackTextSimilarity.parseLineKey(edges[a].lineKey)
                    let rhs = PackTextSimilarity.parseLineKey(edges[b].lineKey)
                    return lhs.name != rhs.name || lhs.operatorToken != rhs.operatorToken
                }
            }
            if let different, let pair = zip(outcome.codes, codes(of: different.path)).first(where: { $0 != $1 }) {
                outcome.competingIntervals = [pair.0, pair.1]
            }
            outcome.commonVisits = different == nil
        }
        return CandidateResolution(
            chosen: chosen, outcome: outcome,
            retainedCount: scored.count, firstValidationError: firstErr,
            suspectRejected: false)
    }

    // MARK: - Leg solve

    private struct PenaltyContext {
        var companyHints: [String] = []
        var preferredLineNames: [String] = []
        var preferredOperatorNames: [String] = []
        var patternKeys: Set<String> = []
    }

    private func penalty(for edge: Edge, context: PenaltyContext) -> Int {
        var rate = 0.0
        if !context.companyHints.isEmpty {
            let matched = context.companyHints.contains {
                similarityScore($0, edge.lineKey, 1) >= PackTextSimilarity.matchThreshold
            }
            if !matched { rate += Self.operatorMismatchRate }
        }
        if !context.preferredOperatorNames.isEmpty {
            let matched = context.preferredOperatorNames.contains {
                similarityScore($0, edge.lineKey, 1) >= PackTextSimilarity.matchThreshold
            }
            if !matched { rate += Self.operatorMismatchRate }
        }
        if !context.preferredLineNames.isEmpty {
            let matched = context.preferredLineNames.contains {
                similarityScore($0, edge.lineKey, 0) >= PackTextSimilarity.matchThreshold
            }
            if !matched { rate += Self.preferredMismatchRate }
        }
        if !context.patternKeys.isEmpty, !context.patternKeys.contains(edge.lineKey) {
            rate += Self.patternMismatchRate
        }
        return Int(Double(edge.costCm) * min(rate, Self.penaltyRateCap))
    }

    private func dateInt(_ date: String?) -> Int32? {
        guard let date else { return nil }
        let digits = date.compactMap { $0.isNumber ? $0 : nil }
        guard digits.count >= 8 else { return nil }
        return Int32(String(digits.prefix(8)))
    }

    private func annotate(_ outcome: inout PackTripLegOutcome, path: DijkstraPath, from: Int32) {
        guard let index = path.edgeIndices.first, let parsed = Self.parseIntervalCode(edges[index].code) else { return }
        outcome.originCode = edges[index].from == from ? parsed.first : parsed.second
        for idx in path.edgeIndices {
            let edge = edges[idx]
            let shared = (adjacency[edge.from] ?? []).compactMap { other -> String? in
                let peer = edges[other]
                guard peer.from == edge.from, peer.to == edge.to, peer.lineKey != edge.lineKey,
                      peer.pieces.count == edge.pieces.count,
                      shinkansenKeys.contains(peer.lineKey) == shinkansenKeys.contains(edge.lineKey),
                      zip(peer.pieces, edge.pieces).allSatisfy({ a, b in
                          a.slot == b.slot && a.startCm == b.startCm && a.endCm == b.endCm
                      }) else { return nil }
                return peer.lineKey
            }
            if !shared.isEmpty {
                if outcome.sharedLines == nil { outcome.sharedLines = [:] }
                outcome.sharedLines?[edge.code] = Set(shared).sorted()
            }
        }
    }

    /// Solve one leg. `pattern` is the train-level hint (may be nil).
    private func solveLeg(from: Int32, to: Int32, sections: [RouteSection],
                          train: Train, pattern: PatternHint?,
                          viaOrds: Set<Int32>,
                          entryDir: (dx: Double, dy: Double)? = nil,
                          exitDir: (dx: Double, dy: Double)? = nil) -> (path: DijkstraPath?, outcome: PackTripLegOutcome) {
        let dayInt = dateInt(train.date)
        var notes: [String] = []
        // trackPreference: applied (manual/similarity tiers) only when the
        // pack v2.2 direction table (or a confirmed paired row on the seam
        // span) actually decides an edge; otherwise the pre-v2.2
        // `trackPreferenceUnapplied` note is kept. Authored stays exempt.
        let trackPref = sections.compactMap(\.trackPreference).first
        var directionApplied = false
        let directionOK: (Edge, Int32, Int32) -> Bool = { edge, fromStation, toStation in
            guard let trackPref else { return true }
            for pair in self.resolvePairedTracks()
            where pair.pairConfirmed && pair.directionConfirmed
                && Set([edge.from, edge.to]) == Set([pair.fromStationOrd, pair.toStationOrd]) {
                if edge.lineKey == pair.upLineKey {
                    directionApplied = true
                    return trackPref == .up
                }
                if edge.lineKey == pair.downLineKey {
                    directionApplied = true
                    return trackPref == .down
                }
            }
            guard let a = self.directionOrdCm(lineInt: edge.lineInt, stationOrd: fromStation),
                  let b = self.directionOrdCm(lineInt: edge.lineInt, stationOrd: toStation), a != b
            else { return true }
            directionApplied = true
            return trackPref == .down ? b > a : b < a
        }
        func appendTrackPreferenceNote() {
            guard let trackPref else { return }
            notes.append(directionApplied
                ? "trackPreference:\(trackPref.rawValue)" : "trackPreferenceUnapplied")
        }

        func failed(_ reason: String, _ codes: [String] = []) -> (DijkstraPath?, PackTripLegOutcome) {
            (nil, PackTripLegOutcome(legIndex: 0, fromStopIndex: 0, toStopIndex: 0,
                                     method: "failed", reason: reason, codes: codes,
                                     notes: notes, status: "failed"))
        }

        // Straight-line distance for the F3 ratio guard is computed lazily
        // in the unrestricted tier, only when no official distance exists
        // (nil when either endpoint lacks a fallback -> guard skipped).

        let policy = JapanRoutePolicy(type: train.trainType,
            service: sections.first?.number ?? [train.number, train.numberEn].compactMap { $0 }.joined(separator: " "),
            date: train.date)
        var network = policy.network
        if region == "jp", network == .unknown {
            let names = sections.filter { $0.sectionCodesOrigin == nil }.flatMap { $0.lineNames ?? [] }
            let patternIDs = pattern?.matchedLineKeys ?? []
            let high = names.contains { $0.contains("新幹線") } || !patternIDs.isDisjoint(with: shinkansenKeys)
            let low = names.contains { !$0.isEmpty && !$0.contains("新幹線") } || !patternIDs.isDisjoint(with: conventionalKeys)
            if high != low { network = high ? .highSpeed : .conventional }
        }
        // The TRA and THSR platforms can share a station ordinal. Preserve
        // the declared TRA operator even when the shorter path uses THSR.
        let traOnly = region == "tw" && train.operatorID == "op:tw:6"
            && (train.operatorIDs ?? []).allSatisfy { $0 == "op:tw:6" }
        // Osaka's underground and surface platforms share a station ordinal.
        // Resolve both sides of the stop using the same dated service, even
        // when the solver processes them as independent legs in reverse.
        let underground = "jp-西日本旅客鉄道-東海道線-2@006911:007068"
        let service = [sections.first?.number, train.number, train.numberEn].compactMap { $0 }
            .joined(separator: " ").lowercased()
        let viaUmekita = region == "jp" && edgesByCode[underground] != nil
            && (dayInt ?? 0) >= 20230318
            && ["はるか", "haruka", "くろしお", "kuroshio", "おおさか東線"].contains(where: service.contains)
        func eligible(_ edge: Edge) -> Bool {
            if traOnly { return edge.lineKey.hasPrefix("tw-tra-") }
            guard region == "jp" else { return true }
            if edge.code == underground && !viaUmekita { return false }
            if viaUmekita && (edge.code == "jp-西日本旅客鉄道-東海道線@006911:007068"
                || edge.code == "jp-西日本旅客鉄道-大阪環状線@007068:007091") { return false }
            switch network {
            case .highSpeed: return shinkansenKeys.contains(edge.lineKey) || policy.exceptions.contains(edge.code)
            case .conventional: return conventionalKeys.contains(edge.lineKey)
            case .unknown: return true
            }
        }
        // Authored constraints have precedence. Machine suggestions must still
        // pass today's checks, including the service class, before reuse.
        let authoredSections = region == "jp" ? sections.filter { $0.sectionCodesOrigin == nil } : sections
        let inferred = sections.filter { $0.sectionCodesOrigin != nil }
        if region == "jp", network != .unknown, authoredSections.isEmpty, !inferred.isEmpty {
            let codes = inferred.flatMap { $0.sectionCodes ?? [] }
            let indices = codes.compactMap { edgesByCode[$0] }
            if !codes.isEmpty, indices.count == codes.count,
               indices.allSatisfy({ eligible(edges[$0]) }),
               validationFailure(edgeIndices: indices, from: from, to: to, dateInt: dayInt) == nil {
                var validated = inferred
                for i in validated.indices { validated[i].sectionCodesOrigin = nil }
                return solveLeg(from: from, to: to, sections: validated, train: train, pattern: pattern,
                                viaOrds: viaOrds, entryDir: entryDir, exitDir: exitDir)
            }
            notes.append("staleInference")
        }

        // 1. Authored sectionCodes: exact codes, contiguous, no fallback.
        //    Validated like every candidate (contiguity, joins, piece
        //    monotonicity, per-piece era), but hard ground truth: no
        //    alternatives and no suspect-detour rejection (see class doc).
        let authored = authoredSections.flatMap { $0.sectionCodes ?? [] }.filter { !$0.isEmpty }
        if !authored.isEmpty {
            var indices: [Int] = []
            var unresolved = false
            for code in authored {
                guard let idx = edgesByCode[code] else { unresolved = true; break }
                indices.append(idx)
            }
            if unresolved {
                bumpCounter { $0.legsByFailure["authoredPathBroken", default: 0] += 1 }
                bumpCandidatesHistogram(0)
                return failed("authoredPathBroken", authored)
            }
            // Best-effort station walk for via scoring; validate()
            // recomputes continuity from the interval sequence itself.
            var stations: [Int32] = [from]
            var current = from
            for idx in indices {
                let edge = edges[idx]
                if edge.from == current { current = edge.to }
                else if edge.to == current { current = edge.from }
                else { current = edge.to }
                stations.append(current)
            }
            let pure = indices.reduce(0) { $0 + edges[$1].costCm }
            var transfers = 0
            for i in indices.indices.dropFirst() where edges[indices[i]].lineKeyId != edges[indices[i - 1]].lineKeyId {
                transfers += 1
            }
            let authoredPath = DijkstraPath(edgeIndices: indices, stations: stations,
                                            pureCm: pure, transfers: transfers, cost: pure)
            appendTrackPreferenceNote()   // authored is exempt: notes unapplied
            let resolution = resolveCandidates(
                [authoredPath], method: "authored", from: from, to: to,
                dateInt: dayInt, viaOrds: viaOrds, official: nil,
                straight: nil, applySuspect: false,
                failureReason: "authoredPathBroken", failureCodes: authored,
                notes: notes)
            return (resolution.chosen, resolution.outcome)
        }

        // 2. Manual lineIDs: exact string, pack-int fallback. Hard: single
        //    candidate, no alternatives beyond this tier. Official distance
        //    is the pure manual path itself, so the suspect guard cannot
        //    fire here by construction; validation still applies.
        let manualIDs = authoredSections.flatMap { $0.lineIDs ?? [] }.filter { !$0.isEmpty }
        if !manualIDs.isEmpty {
            var manualSet: Set<String> = []
            for id in manualIDs {
                if lineKeyIds[id] != nil { manualSet.insert(id) }
                else if let matches = lineKeysByInt[tables.n02LineInt(lineID: id)],
                        matches.count == 1, let resolved = matches.first { manualSet.insert(resolved) }
                else { return failed("unknownManualLine", manualIDs) }
            }
            let manualPath = dijkstra(from: from, to: to,
                                      allowed: { manualSet.contains($0.lineKey) },
                                      penalty: { _ in 0 }, viaOrds: viaOrds, dateInt: dayInt,
                                      directionOK: directionOK,
                                      entryDir: entryDir, exitDir: exitDir)
            appendTrackPreferenceNote()
            if let path = manualPath {
                let resolution = resolveCandidates(
                    [path], method: "manualLineIDs", from: from, to: to,
                    dateInt: dayInt, viaOrds: viaOrds, official: path.pureCm,
                    straight: nil, applySuspect: true,
                    failureReason: "hintRestricted", failureCodes: manualIDs,
                    notes: notes)
                return (resolution.chosen, resolution.outcome)
            }
            bumpCounter { $0.legsByFailure["hintRestricted", default: 0] += 1 }
            bumpCandidatesHistogram(0)
            return failed("hintRestricted", manualIDs)
        }

        // 3. Similarity-restricted subgraph: try SPECIFIC line hints first (explicit section
        //    lineNames, matched limited-express/Shinkansen pattern lines, and explicit line names
        //    in train.number) before broadening to an operator-wide bag, so a Shinkansen or named
        //    subway line is never diluted by shorter conventional/parallel lines of the same operator.
        var specificKeys: Set<String> = []
        var operatorKeys: Set<String> = []
        var restrictedSources: [String] = []
        let inferredNames = hintsEnabled ? Self.inferredLineNames(from: train.number) : []
        if hintsEnabled {
            let lineNames = sections.flatMap { $0.lineNames ?? [] }
            let operatorNames = sections.flatMap { $0.operatorNames ?? [] }
            if !operatorNames.isEmpty {
                for key in lineKeys where operatorNames.contains(where: {
                    similarityScore($0, key, 1) >= PackTextSimilarity.matchThreshold
                }) {
                    operatorKeys.insert(key)
                }
            }
            if !lineNames.isEmpty {
                var matchedByName: Set<String> = []
                for key in lineKeys where lineNames.contains(where: {
                    similarityScore($0, key, 0) >= PackTextSimilarity.matchThreshold
                }) {
                    matchedByName.insert(key)
                }
                if matchedByName.isEmpty {
                    bumpCounter { $0.nameHintNoMatch += 1 }
                    notes.append("userNamesNoPackMatch")
                } else {
                    let narrowed = !operatorKeys.isEmpty ? matchedByName.intersection(operatorKeys) : []
                    specificKeys.formUnion(narrowed.isEmpty ? matchedByName : narrowed)
                    restrictedSources.append("userNames")
                }
            } else if !operatorNames.isEmpty && operatorKeys.isEmpty {
                bumpCounter { $0.nameHintNoMatch += 1 }
                notes.append("userNamesNoPackMatch")
            } else if !operatorKeys.isEmpty {
                restrictedSources.append("userNames")
            }
            if let pattern, !pattern.matchedLineKeys.isEmpty {
                specificKeys.formUnion(pattern.matchedLineKeys)
                restrictedSources.append("pattern")
            }
            if !inferredNames.isEmpty {
                var matchedInferred: Set<String> = []
                for key in lineKeys where inferredNames.contains(where: {
                    similarityScore($0, key, 0) >= PackTextSimilarity.matchThreshold
                }) {
                    matchedInferred.insert(key)
                }
                if !matchedInferred.isEmpty {
                    var opScope = operatorKeys
                    if opScope.isEmpty, let company = train.company, !company.isEmpty {
                        for key in matchedInferred where similarityScore(company, key, 1) >= PackTextSimilarity.matchThreshold {
                            opScope.insert(key)
                        }
                    }
                    let narrowed = !opScope.isEmpty ? matchedInferred.intersection(opScope) : []
                    specificKeys.formUnion(narrowed.isEmpty ? matchedInferred : narrowed)
                    if !restrictedSources.contains("inferredLine") { restrictedSources.append("inferredLine") }
                }
            }
        }

        // Build soft-penalty context once so both Stage 3B (operator bag) and Tier 4 prefer
        // pattern & inferred lines over rival parallel lines of the same operator.
        var context = PenaltyContext()
        if hintsEnabled {
            var companyHints: [String] = []
            if let company = train.company, !company.isEmpty {
                companyHints.append(company)
                let label = OperatorBranding.companyLabel(company)
                if !label.isEmpty, label != company { companyHints.append(label) }
                let tw = OperatorBranding.normalizeTaiwanCompanyName(company)
                if !tw.isEmpty, tw != company { companyHints.append(tw) }
            }
            context.companyHints = companyHints
            var preferredLines = train.routePolicy?.preferredLineNames ?? []
            for inferred in inferredNames where !preferredLines.contains(inferred) {
                preferredLines.append(inferred)
            }
            context.preferredLineNames = preferredLines
            context.preferredOperatorNames = train.routePolicy?.preferredOperatorNames ?? []
            context.patternKeys = pattern?.matchedLineKeys ?? []
        }

        let hasPenalties = !context.companyHints.isEmpty
            || !context.preferredLineNames.isEmpty
            || !context.preferredOperatorNames.isEmpty || !context.patternKeys.isEmpty
        let restrictedKeys = specificKeys.union(operatorKeys)
        let failureReason = restrictedKeys.isEmpty ? "noConnection" : "hintRestricted"

        // A nil key set drops similarity hints only. Both the primary search
        // and alternative hunt still enforce service class and direction.
        func searchEligible(keys: Set<String>?, applySoftPenalty: Bool) -> (DijkstraPath?, PackTripLegOutcome)? {
            if let keys {
                guard !keys.isEmpty else { return nil }
                bumpCounter { $0.similarityRestrictedAttempts += 1 }
            }
            func allowed(_ edge: Edge) -> Bool {
                eligible(edge) && (keys?.contains(edge.lineKey) ?? true)
            }
            let penFn: (Edge) -> Int = applySoftPenalty ? { self.penalty(for: $0, context: context) } : { _ in 0 }
            let restrictedPath = dijkstra(from: from, to: to,
                                          allowed: allowed,
                                          penalty: penFn, viaOrds: viaOrds, dateInt: dayInt,
                                          directionOK: directionOK,
                                          entryDir: entryDir, exitDir: exitDir)
            appendTrackPreferenceNote()
            guard let path = restrictedPath else {
                if keys != nil { notes.append("similarityRestrictedMiss") }
                return nil
            }
            if keys != nil { bumpCounter { $0.similarityRestrictedFirstHit += 1 } }
            let method = keys != nil ? "similarityRestricted"
                : (hasPenalties ? "penalizedUnrestricted" : "unrestricted")
            let candidates = candidatePaths(
                primary: path, from: from, to: to, dateInt: dayInt,
                rerun: { banned in
                    self.dijkstra(from: from, to: to,
                                  allowed: { allowed($0) && !banned.contains($0.index) },
                                  penalty: penFn, viaOrds: viaOrds, dateInt: dayInt,
                                  directionOK: directionOK,
                                  entryDir: entryDir, exitDir: exitDir,
                                  maxPops: Self.alternativeHuntMaxPops)
                })
            let resolution = resolveCandidates(
                candidates, method: method, from: from, to: to,
                dateInt: dayInt, viaOrds: viaOrds, official: path.pureCm,
                straight: straightLineCm(from: from, to: to, date: train.date),
                applySuspect: true,
                failureReason: keys == nil ? failureReason : "hintRestricted",
                notes: notes + restrictedSources, recordHistogram: false)
            if resolution.chosen != nil {
                bumpCandidatesHistogram(resolution.retainedCount)
                return (resolution.chosen, resolution.outcome)
            }
            if resolution.suspectRejected {
                bumpCandidatesHistogram(0)
                return (nil, resolution.outcome)
            }
            if let code = resolution.firstValidationError {
                notes.append("validation:\(code)")
            }
            if keys != nil { notes.append("similarityRestrictedInvalid") }
            return nil
        }

        if region == "jp", network == .unknown {
            func supports(_ keys: Set<String>) -> Bool {
                [from, to].allSatisfy { ord in
                    adjacency[ord]?.contains { keys.contains(edges[$0].lineKey) } == true
                }
            }
            let fast = supports(shinkansenKeys), local = supports(conventionalKeys)
            guard fast != local else { return failed(fast ? "ambiguousNetwork" : "noConnection") }
            network = fast ? .highSpeed : .conventional
        }
        if let hit = searchEligible(keys: specificKeys, applySoftPenalty: false) { return hit }
        if restrictedKeys != specificKeys,
           let hit = searchEligible(keys: restrictedKeys, applySoftPenalty: true) { return hit }
        if region == "jp" || traOnly {
            if let hit = searchEligible(keys: nil, applySoftPenalty: hasPenalties) { return hit }
            bumpCounter { $0.legsByFailure[failureReason, default: 0] += 1 }
            bumpCandidatesHistogram(0)
            return failed(failureReason)
        }

        // 4. Unrestricted with soft penalties + detour guard. The
        // trackPreference filter deliberately does not apply here: the
        // similarity tier is the only fallthrough past a filtered miss.
        if trackPref != nil { notes.append("trackPreferenceFellThrough") }
        let pure = dijkstra(from: from, to: to, allowed: { _ in true },
                            penalty: { _ in 0 }, viaOrds: viaOrds, dateInt: dayInt,
                            entryDir: entryDir, exitDir: exitDir)
        guard let pure else {
            bumpCounter { $0.legsByFailure[failureReason, default: 0] += 1 }
            bumpCandidatesHistogram(0)
            return failed(failureReason)
        }
        var primary = pure
        var method = "unrestricted"
        if hasPenalties {
            if let penalized = dijkstra(from: from, to: to, allowed: { _ in true },
                                        penalty: { self.penalty(for: $0, context: context) },
                                        viaOrds: viaOrds, dateInt: dayInt,
                                        entryDir: entryDir, exitDir: exitDir),
               Double(penalized.pureCm) <= Self.detourRatio * Double(max(pure.pureCm, 1)) {
                primary = penalized
                method = "penalizedUnrestricted"
            } else {
                notes.append("detourGuardPureFallback")
            }
        }
        // Official distance for the suspect guard: pure-cm shortest path
        // restricted to the leg's hint lines — the similarity tier's
        // matched keys plus every lineKey matched by the penalty hints
        // (company / preferred operator / preferred line names / pattern
        // lines). With no hint lines, the unrestricted pure path is its
        // own official distance. (Demo deviation, by adaptation spec: the
        // demo official is a single line-run; the pack official is the
        // multi-line pure shortest on hint lines.)
        var hintKeys = restrictedKeys
        if hintsEnabled {
            for key in lineKeys where !hintKeys.contains(key) {
                let byCompany = !context.companyHints.isEmpty && context.companyHints.contains {
                    self.similarityScore($0, key, 1) >= PackTextSimilarity.matchThreshold
                }
                let byPreferredOperator = !context.preferredOperatorNames.isEmpty
                    && context.preferredOperatorNames.contains {
                        self.similarityScore($0, key, 1) >= PackTextSimilarity.matchThreshold
                    }
                let byPreferredLine = !context.preferredLineNames.isEmpty
                    && context.preferredLineNames.contains {
                        self.similarityScore($0, key, 0) >= PackTextSimilarity.matchThreshold
                    }
                if byCompany || byPreferredOperator || byPreferredLine
                    || context.patternKeys.contains(key) {
                    hintKeys.insert(key)
                }
            }
        }
        let officialCm: Int? = hintKeys.isEmpty
            ? pure.pureCm
            : dijkstra(from: from, to: to,
                       allowed: { hintKeys.contains($0.lineKey) },
                       penalty: { _ in 0 }, viaOrds: [], dateInt: dayInt)?.pureCm
        // Alternatives via edge-banning re-runs of the *same* tier search
        // (penalized re-runs keep the tier objective for ordering).
        let usePenalties = method == "penalizedUnrestricted"
        let candidates = candidatePaths(
            primary: primary, from: from, to: to, dateInt: dayInt,
            rerun: { banned in
                self.dijkstra(from: from, to: to,
                              allowed: { !banned.contains($0.index) },
                              penalty: usePenalties
                                  ? { self.penalty(for: $0, context: context) }
                                  : { _ in 0 },
                              viaOrds: viaOrds, dateInt: dayInt,
                              entryDir: entryDir, exitDir: exitDir,
                              maxPops: Self.alternativeHuntMaxPops)
            })
        let straightCm = straightLineCm(from: from, to: to, date: train.date)
        let resolution = resolveCandidates(
            candidates, method: method, from: from, to: to, dateInt: dayInt,
            viaOrds: viaOrds, official: officialCm, straight: straightCm,
            applySuspect: true, failureReason: failureReason, notes: notes)
        return (resolution.chosen, resolution.outcome)
    }

    private func codes(of path: DijkstraPath) -> [String] {
        path.edgeIndices.map { edges[$0].code }
    }

    // MARK: - Trip assembly

    /// Compiles one train. `tripID` is carried only if a trip is emitted.
    public func compile(train: Train, tripID: Int32 = 1)
        -> (outcome: CompiledTripOutcome, legs: [PackTripLegOutcome]) {
        func fail(_ reason: String) -> (CompiledTripOutcome, [PackTripLegOutcome]) {
            (.diagnostic(CompiledTripDiagnostic(trainID: train.id, reason: reason)), [])
        }
        if train.requiresRouteConfirmation { return fail("awaitingConfirmation") }

        let stops = train.stops
        let userIdx = stops.indices.filter { stops[$0].stopType != "pass_through" }
        guard userIdx.count >= 2 else { return fail("fewerThanTwoUserStops") }

        let pattern = patternHint(for: train)
        let highlightKeys = Array(pattern?.matchedLineKeys ?? [])
        var userOrd: [Int: Int32] = [:]
        for index in userIdx {
            let stop = stops[index]
            if let code = stop.n02StationCode, !code.isEmpty,
               let ord = stationOrd(code: code) {
                userOrd[index] = ord
                continue
            }
            // Pattern stopRefs identity evidence (name → sourceCode). Pack-
            // sourced hints carry no stop names, so this branch needs the
            // JSON pattern; pack hints fall through to name similarity below.
            var resolved: Int32? = nil
            if let jsonPattern = pattern?.pattern,
               let hit = PackTextSimilarity.uniqueBest(
                   hint: stop.name,
                   candidates: (jsonPattern.stopRefs + jsonPattern.optionalStopRefs).map(\.name),
                   threshold: PackTextSimilarity.stationNameThreshold),
               let ref = (jsonPattern.stopRefs + jsonPattern.optionalStopRefs)
                   .first(where: { $0.name == hit.value }) {
                resolved = stationOrd(code: ref.sourceCode)
            }
            if resolved == nil {
                resolved = tables.stationOrdByNameSimilarity(name: stop.name,
                                                             highlightLineKeys: highlightKeys)
            }
            guard let resolved else {
                let code = stop.n02StationCode
                let reason = (code != nil && !code!.isEmpty)
                    ? "unresolvedStation:\(code!)" : "unmappedStation:\(stop.name)"
                return fail(reason)
            }
            userOrd[index] = resolved
        }

        let breaks = Dates.dayBreaks(train)
        let recordedSections = train.routeSections ?? []
        let mapping = RecordedRouteMapping(stops: stops, sections: recordedSections)
        let patternViaOrds = pattern?.viaOrds ?? []
        let legCount = userIdx.count - 1
        var refs: [CompiledRef] = []
        var gaps: [CompiledGap] = []
        var refLineNames: [String] = []
        var legRefRange: [Int: (first: Int32, last: Int32)] = [:]
        var legOutcomes: [PackTripLegOutcome] = []
        var bounds = CompiledBounds.empty
        var firstFailureReason: String?

        func fallbackQuantized(ord: Int32, lineName: String?)
            -> (qx: Int32, qy: Int32, mp: (x: Double, y: Double)?) {
            guard let point = tables.stationFallbackMP(ord: ord, date: train.date, lineName: lineName)
            else { return (CompiledTripPack.noFallbackQX, 0, nil) }
            return (CompiledTripPack.quantize(point.x), CompiledTripPack.quantize(point.y), point)
        }

        // Partial-ride exclusion applies when at least one leg is marked ridden;
        // a wholly-unridden (upcoming / planned) journey still compiles all legs
        // so it renders on the Upcoming map while RideLedger excludes it from
        // History and Mileage Statistics.
        let anyRiddenLeg = (0..<legCount).contains { leg in
            Statistics.effectiveStopRide(stops, userIdx[leg])
                && Statistics.effectiveStopRide(stops, userIdx[leg + 1])
        }

        var prevLegArrivalDir: (dx: Double, dy: Double)? = nil
        for leg in 0..<legCount {
            let fromIndex = userIdx[leg], toIndex = userIdx[leg + 1]
            let fromOrd = userOrd[fromIndex] ?? -1
            let toOrd = userOrd[toIndex] ?? -1
            let lower = mapping?.stopSectionBoundaries[fromIndex] ?? fromIndex
            let upper = mapping?.stopSectionBoundaries[toIndex] ?? toIndex
            var legSections = Array(recordedSections.dropFirst(lower).prefix(max(0, upper - lower)))
            var datedTrain = train
            if region == "jp", !breaks.isEmpty {
                datedTrain.date = Dates.addDays(train.date, Dates.dayIndexForSegment(breaks, fromIndex)) ?? train.date
            }
            let ridden = !anyRiddenLeg
                || (Statistics.effectiveStopRide(stops, fromIndex)
                    && Statistics.effectiveStopRide(stops, toIndex))

            let exitDir: (dx: Double, dy: Double)? = {
                guard leg + 1 < legCount else { return nil }
                let nextToOrd = userOrd[userIdx[leg + 2]] ?? -1
                guard toOrd >= 0, nextToOrd >= 0, toOrd != nextToOrd,
                      let a = tables.stationFallbackMP(ord: toOrd, date: train.date, lineName: nil),
                      let b = tables.stationFallbackMP(ord: nextToOrd, date: train.date, lineName: nil)
                else { return nil }
                let dx = b.x - a.x, dy = b.y - a.y
                let len = hypot(dx, dy)
                return len > 1e-6 ? (dx / len, dy / len) : nil
            }()

            var outcome = PackTripLegOutcome(legIndex: leg, fromStopIndex: fromIndex,
                                             toStopIndex: toIndex, method: "failed")

            if !ridden {
                outcome.method = "notRidden"
                outcome.reason = "notRidden"
                bumpCounter { $0.legsByMethod["notRidden", default: 0] += 1 }
                if firstFailureReason == nil { firstFailureReason = "notRidden" }
                prevLegArrivalDir = nil
            } else if region == "jp", let date = datedTrain.date, date < "2026-03-14",
                      stops[fromIndex...toIndex].contains(where: { $0.n02StationCode == "M000001" }) {
                outcome.status = "failed"
                outcome.reason = "not_valid_on_date"
                firstFailureReason = firstFailureReason ?? outcome.reason
                prevLegArrivalDir = nil
            } else if fromOrd == toOrd {
                outcome.method = "sameStation"
                outcome.cm = 0
                bumpCounter { $0.legsByMethod["sameStation", default: 0] += 1 }
            } else {
                // Solve mandatory intermediate visits and per-span overrides in
                // order, then check the joined walk. Never union different overrides.
                var brokenSpan: String?
                var tiedSpan = false
                var alternatives: [String]?
                var commonVisits = true
                var staleSpans: [Int] = []
                if region == "jp", toIndex > fromIndex + 1, legSections.isEmpty {
                    legSections = Array(repeating: RouteSection(), count: toIndex - fromIndex)
                }
                if region == "jp", legSections.count > 1 {
                    var current = fromOrd
                    for i in legSections.indices {
                        let stopIndex = fromIndex + i + 1
                        let code = legSections[i].toN02StationCode
                            ?? (stopIndex < toIndex ? stops[stopIndex].n02StationCode : nil)
                        guard let next = i == legSections.count - 1 ? toOrd : code.flatMap({ stationOrd(code: $0) })
                        else { brokenSpan = "unresolvedBoundary"; break }
                        let interval = solveLeg(from: current, to: next, sections: [legSections[i]],
                                                train: datedTrain, pattern: pattern, viaOrds: patternViaOrds)
                        guard let path = interval.path else { brokenSpan = interval.outcome.reason ?? "unreachable"; break }
                        if interval.outcome.notes.contains("staleInference") { staleSpans.append(lower + i) }
                        if interval.outcome.ambiguous, interval.outcome.commonVisits != true { commonVisits = false }
                        alternatives = alternatives ?? interval.outcome.competingIntervals
                        tiedSpan = tiedSpan || interval.outcome.ambiguous
                        legSections[i].sectionCodes = path.edgeIndices.map { edges[$0].code }
                        legSections[i].sectionCodesOrigin = nil
                        current = next
                    }
                }
                let (path, legOutcome) = brokenSpan.map { reason in
                    (nil as DijkstraPath?, PackTripLegOutcome(legIndex: leg, fromStopIndex: fromIndex,
                        toStopIndex: toIndex, method: "failed", reason: reason, status: "failed"))
                } ?? solveLeg(from: fromOrd, to: toOrd, sections: legSections, train: datedTrain,
                              pattern: pattern, viaOrds: patternViaOrds,
                              entryDir: prevLegArrivalDir, exitDir: exitDir)
                outcome = legOutcome
                for index in staleSpans { outcome.notes.append("staleInference:\(index)") }
                if tiedSpan, path != nil {
                    outcome.ambiguous = true
                    outcome.status = "ambiguous"
                    outcome.competingIntervals = alternatives
                    outcome.commonVisits = commonVisits
                }
                outcome.legIndex = leg
                outcome.fromStopIndex = fromIndex
                outcome.toStopIndex = toIndex
                if let path, let built = buildLegRefs(path: path, fromOrd: fromOrd, toOrd: toOrd) {
                    annotate(&outcome, path: path, from: fromOrd)
                    if let lastEdgeIdx = path.edgeIndices.last {
                        prevLegArrivalDir = edges[lastEdgeIdx].arrivalDir(at: toOrd)
                    } else {
                        prevLegArrivalDir = nil
                    }
                    bumpCounter { $0.legsByMethod[outcome.method, default: 0] += 1 }
                    let first = Int32(refs.count)
                    refs.append(contentsOf: built.refs)
                    refLineNames.append(contentsOf: built.names)
                    legRefRange[leg] = (first, Int32(refs.count - 1))
                    for ref in built.refs {
                        let box = tables.sectionBounds(slot: ref.sec)
                        bounds = bounds.union(CompiledBounds(minX: box.minX, minY: box.minY,
                                                              maxX: box.maxX, maxY: box.maxY))
                    }
                } else {
                    prevLegArrivalDir = nil
                    if path != nil {
                        outcome.method = "failed"
                        outcome.reason = "platformMismatch"
                        outcome.status = "failed"
                        outcome.ambiguous = false
                        bumpCounter { $0.legsByFailure["platformMismatch", default: 0] += 1 }
                    }
                    if firstFailureReason == nil { firstFailureReason = outcome.reason }
                }
            }

            if legRefRange[leg] == nil, fromOrd != toOrd {
                // Exactly one gap per unsolved leg, from endpoint fallbacks.
                let fa = fallbackQuantized(ord: fromOrd, lineName: nil)
                let fb = fallbackQuantized(ord: toOrd, lineName: nil)
                gaps.append(CompiledGap(ax: fa.qx, ay: fa.qy, bx: fb.qx, by: fb.qy))
                if fa.qx != CompiledTripPack.noFallbackQX {
                    bounds = bounds.union(x: CompiledTripPack.mp(fa.qx), y: CompiledTripPack.mp(fa.qy))
                }
                if fb.qx != CompiledTripPack.noFallbackQX {
                    bounds = bounds.union(x: CompiledTripPack.mp(fb.qx), y: CompiledTripPack.mp(fb.qy))
                }
            }
            legOutcomes.append(outcome)
        }

        guard !refs.isEmpty else {
            return (.diagnostic(CompiledTripDiagnostic(
                trainID: train.id, reason: firstFailureReason ?? "unavailable")), legOutcomes)
        }

        func platformStation(_ station: Int32, line: Int32) -> Int32? {
            if region == "jp" { return station }
            return stationOrd(code: "\(station)@\(line)")
        }

        // Demo leg stitching: first ref of a leg carries the from-station,
        // last ref the to-station.
        for leg in 0..<legCount {
            guard let range = legRefRange[leg] else { continue }
            let first = Int(range.first)
            let last = Int(range.last)
            guard let start = platformStation(userOrd[userIdx[leg]] ?? -1, line: refs[first].n02Line),
                  let end = platformStation(userOrd[userIdx[leg + 1]] ?? -1, line: refs[last].n02Line)
            else { return fail("unresolvedPlatform") }
            refs[first].startStation = start
            refs[last].endStation = end
        }

        let breakSeq = breaks.first.flatMap { br in userIdx.firstIndex(where: { $0 > br.index }) }

        var stopRecords: [CompiledStop] = []
        stopRecords.reserveCapacity(userIdx.count)
        for (seq, stopIndex) in userIdx.enumerated() {
            let legIn: Int32 = seq > 0 ? (legRefRange[seq - 1]?.last ?? -1) : -1
            let legOut: Int32 = seq < legCount ? (legRefRange[seq]?.first ?? -1) : -1
            let ord = legIn >= 0 ? refs[Int(legIn)].endStation
                : legOut >= 0 ? refs[Int(legOut)].startStation : (userOrd[stopIndex] ?? -1)
            let lineName = (seq < legCount
                ? legRefRange[seq].flatMap { refLineNames.indices.contains(Int($0.first)) ? refLineNames[Int($0.first)] : nil }
                : nil)
                ?? (seq > 0
                    ? legRefRange[seq - 1].flatMap { refLineNames.indices.contains(Int($0.last)) ? refLineNames[Int($0.last)] : nil }
                    : nil)
            let fallback = fallbackQuantized(ord: ord, lineName: lineName)
            if let point = fallback.mp { bounds = bounds.union(x: point.x, y: point.y) }
            let role: Int32
            if let breakSeq, seq == breakSeq {
                role = 3
            } else if seq == 0 || stops[stopIndex].stopType == "origin" {
                role = 0
            } else if seq == userIdx.count - 1 || stops[stopIndex].stopType == "destination" {
                role = 1
            } else {
                role = 2
            }
            stopRecords.append(CompiledStop(station: ord, role: role,
                                            legInRef: legIn, legOutRef: legOut,
                                            fallbackQx: fallback.qx, fallbackQy: fallback.qy))
        }

        // Pass-throughs strictly inside a leg (adapter rule 6).
        let userOrdSet = Set(userOrd.values)
        var passRecords: [CompiledPass] = []
        var platformCache: [Int32: [(slot: Int32, line: Int32, offCm: Int32)]] = [:]
        for leg in 0..<legCount {
            let from = userIdx[leg], to = userIdx[leg + 1]
            guard to > from + 1 else { continue }
            let range = legRefRange[leg]
            let legRefs: [CompiledRef] = range.map { Array(refs[Int($0.first)...Int($0.last)]) } ?? []
            let legLines = legRefs.map(\.n02Line)
            for stopIndex in (from + 1)..<to where stops[stopIndex].stopType == "pass_through" {
                guard let code = stops[stopIndex].n02StationCode, !code.isEmpty,
                      let ord = stationOrd(code: code),
                      !userOrdSet.contains(ord)
                else { continue }
                var passStation = ord
                var match: (sec: Int32, cm: Int32, line: Int32)? = nil
                for ref in legRefs where ref.sec < CompiledTripPack.eraMin {
                    let lo = min(ref.startCm, ref.endCm), hi = max(ref.startCm, ref.endCm)
                    var tried: [Int32] = []
                    for line in [ref.n02Line] + legLines where !tried.contains(line) {
                        tried.append(line)
                        guard let station = platformStation(ord, line: line) else { continue }
                        if platformCache[station] == nil {
                            platformCache[station] = tables.platformEntries(station: station)
                        }
                        let entries = platformCache[station] ?? []
                        if let entry = entries.first(where: {
                            $0.slot == ref.sec && $0.line == line && $0.offCm >= lo && $0.offCm <= hi
                        }) {
                            passStation = station
                            match = (ref.sec, entry.offCm, ref.n02Line)
                            break
                        }
                    }
                    if match != nil { break }
                }
                let fallback = fallbackQuantized(ord: passStation, lineName: nil)
                passRecords.append(CompiledPass(
                    station: passStation, sec: match?.sec ?? -1, cm: match?.cm ?? 0,
                    n02Line: match?.line ?? -1,
                    fallbackQx: fallback.qx, fallbackQy: fallback.qy))
            }
        }

        var trip = CompiledTrip(
            id: tripID,
            kind: breaks.isEmpty ? 0 : 1,
            rgb: Self.rgb(of: train),
            bounds: bounds,
            refs: refs, stops: stopRecords, passes: passRecords, gaps: gaps)
        trip.routeLegs = legOutcomes
        return (.trip(trip), legOutcomes)
    }

    /// One train's outcome (the adapter's `compile(train:result:)` shape).
    public func compile(train: Train, tripID: Int32 = 1) -> CompiledTripOutcome {
        compile(train: train, tripID: tripID).outcome
    }

    // MARK: - Leg refs

    /// Refs for one solved leg, or nil when any piece's cm lies outside its
    /// slot or a leg-end platform offset disagrees with the chain cm
    /// (adapter rule 3, at leg granularity). Never partial.
    private func buildLegRefs(path: DijkstraPath, fromOrd: Int32, toOrd: Int32)
        -> (refs: [CompiledRef], names: [String])? {
        var built: [CompiledRef] = []
        var names: [String] = []
        var currentStation = fromOrd
        for edgeIndex in path.edgeIndices {
            let edge = edges[edgeIndex]
            let forward = edge.from == currentStation
            guard forward || edge.to == currentStation else { return nil }
            let ordered: [SectionChainPiece] = forward ? edge.pieces : Array(edge.pieces.reversed())
            let name = PackTextSimilarity.parseLineKey(edge.lineKey).name
            for piece in ordered {
                let startCm = forward ? piece.startCm : piece.endCm
                let endCm = forward ? piece.endCm : piece.startCm
                let length = tables.sectionLengthCm(slot: piece.slot)
                guard startCm >= 0, endCm >= 0,
                      length == 0 || (startCm <= length && endCm <= length)
                else { return nil }
                let line = piece.line >= 0 ? piece.line : edge.lineInt
                built.append(CompiledRef(sec: piece.slot, startCm: startCm, endCm: endCm,
                                         n02Line: line))
                names.append(name)
            }
            currentStation = forward ? edge.to : edge.from
        }
        guard currentStation == toOrd, let first = built.first, let last = built.last else {
            return nil
        }
        if let off = tables.platformOffset(stationOrd: fromOrd, slot: first.sec, line: first.n02Line),
           off != first.startCm { return nil }
        if let off = tables.platformOffset(stationOrd: toOrd, slot: last.sec, line: last.n02Line),
           off != last.endCm { return nil }
        return (built, names)
    }

    /// Extracts explicit route-name tokens ending in `線`/`綫` from a train's title/number
    /// outside parenthesized remarks (e.g. `"札幌市営地下鉄 南北線（さっぽろ→すすきの）"` → `["南北線"]`),
    /// used strictly as a soft preference so parallel lines of the same operator resolve to the
    /// named line without breaking legs whose official pack key differs.
    static func inferredLineNames(from trainNumber: String) -> [String] {
        guard !trainNumber.isEmpty else { return [] }
        // Drop parenthesized annotations such as "（さっぽろ→すすきの）" or "（...から直通）".
        var stripped = ""
        stripped.reserveCapacity(trainNumber.count)
        var depth = 0
        for ch in trainNumber {
            if ch == "(" || ch == "（" {
                depth += 1
                stripped.append(" ")
            } else if ch == ")" || ch == "）" {
                if depth > 0 { depth -= 1 }
                stripped.append(" ")
            } else if depth == 0 {
                stripped.append(ch)
            }
        }
        var results: [String] = []
        let seps = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "・/／,、"))
        for raw in stripped.components(separatedBy: seps) where raw.count >= 2 {
            guard raw.hasSuffix("線") || raw.hasSuffix("綫") else { continue }
            if raw == "本線" || raw == "支線" || raw == "新線" { continue }
            if !results.contains(raw) { results.append(raw) }
        }
        return results
    }

    private static func rgb(of train: Train) -> UInt32 {
        var body = train.displayColorHex
        if body.hasPrefix("#") { body.removeFirst() }
        if body.utf8.count == 6, let value = UInt32(body, radix: 16) { return value }
        return 0xD9364F
    }
}

/// A display-only visit. Recorded indices continue to refer to the saved train.
public struct TripTimelineVisit: Sendable {
    public let stop: Stop
    public let recordedIndex: Int?
    public var outgoing: RiddenLineSequence.Line?
    public struct Alternative: Sendable {
        public let line: RiddenLineSequence.Line
        public let stations: [(code: String, name: String)]
    }
    public var alternatives: [Alternative] = []
    public var incomplete = false

    public init(stop: Stop, recordedIndex: Int?, outgoing: RiddenLineSequence.Line? = nil) {
        self.stop = stop
        self.recordedIndex = recordedIndex
        self.outgoing = outgoing
    }

    /// Walk the actual solved edges, including reverse travel and repeat visits.
    /// Keep the original leg intact if its recorded passes cannot be matched in order.
    public static func expanding(
        train: Train, legs: [PackTripLegOutcome], tables: any PackTripSolverTables, region: String,
        lineName: (String) -> String? = { _ in nil }
    ) -> [Self] {
        let stops = train.stops
        let breaks = Dates.dayBreaks(train)
        func ordinal(_ code: String) -> Int32? { tables.stationOrd(region: region, n02Code: code) }
        func expanded(_ leg: PackTripLegOutcome) -> [Self]? {
            let start = leg.fromStopIndex, end = leg.toStopIndex
            let confirmed = leg.status == "ok" && !leg.ambiguous
            guard confirmed || (leg.status == "ambiguous" && leg.commonVisits == true),
                  leg.reason == nil, !leg.codes.isEmpty,
                  let origin = (stops[start].n02StationCode ?? leg.originCode).flatMap(ordinal),
                  let destination = stops[end].n02StationCode.flatMap(ordinal) else { return nil }
            var current = origin
            var rows = [Self(stop: stops[start], recordedIndex: start)]
            var pending = start + 1
            for (offset, code) in leg.codes.enumerated() {
                guard let (a, b) = RailIntervalCodes.stationCodes(ofIntervalCode: code),
                      let first = ordinal(a), let second = ordinal(b),
                      current == first || current == second,
                      let id = RailIntervalCodes.lineID(ofIntervalCode: code) else { return nil }
                rows[rows.count - 1].outgoing = .resolved(id, shared: leg.sharedLines?[code] ?? [],
                                                          databaseName: lineName)
                let forward = current == first
                current = forward ? second : first
                if offset == leg.codes.count - 1 { break }
                let nextCode = forward ? b : a
                if region == "jp", nextCode == "M000001",
                   let day = Dates.addDays(train.date, Dates.dayIndexForSegment(breaks, start)),
                   day < "2026-03-14" { continue }
                let name = tables.stationNames(ord: current).first
                if pending < end, stops[pending].n02StationCode.flatMap(ordinal).map({ $0 == current })
                    ?? (name == stops[pending].name) {
                    rows.append(Self(stop: stops[pending], recordedIndex: pending))
                    pending += 1
                } else if let name, !name.isEmpty {
                    let stop = Stop(name: name, n02StationCode: nextCode, stopType: "pass_through",
                                    rideSegment: rows.last?.stop.rideSegment ?? true)
                    rows.append(Self(stop: stop, recordedIndex: nil))
                } else {
                    return nil
                }
            }
            return current == destination && pending == end ? rows : nil
        }

        var result: [Self] = []
        var cursor = 0
        func appendRecorded(until end: Int) {
            while cursor < end {
                result.append(Self(stop: stops[cursor], recordedIndex: cursor))
                cursor += 1
            }
        }
        for leg in legs where !train.requiresRouteConfirmation {
            guard leg.fromStopIndex >= cursor, leg.toStopIndex > leg.fromStopIndex,
                  stops.indices.contains(leg.toStopIndex) else { continue }
            appendRecorded(until: leg.fromStopIndex)
            if let rows = expanded(leg) {
                result += rows
                cursor = leg.toStopIndex
            } else {
                let index = result.count
                appendRecorded(until: leg.toStopIndex)
                result[index].incomplete = leg.method != "notRidden" && leg.method != "sameStation"
                result[index].alternatives = (leg.competingIntervals ?? []).compactMap { code in
                    guard let id = RailIntervalCodes.lineID(ofIntervalCode: code),
                          let (a, b) = RailIntervalCodes.stationCodes(ofIntervalCode: code) else { return nil }
                    let stations = [a, b].compactMap { key -> (String, String)? in
                        guard let ord = ordinal(key), let name = tables.stationNames(ord: ord).first else { return nil }
                        return (key, name)
                    }
                    return Alternative(line: .resolved(id, shared: [], databaseName: lineName), stations: stations)
                }
            }
        }
        appendRecorded(until: stops.count)
        return result
    }
}
