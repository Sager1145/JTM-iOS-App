#!/usr/bin/env bash
# perf-cross-platform.sh — cross-platform build evidence + host performance
# measurements for RailKit (RailCore / TransitCore / RailMetal) and the
# RailMap Mac Catalyst app. MEASUREMENTS ONLY: this is not a test runner,
# not a pass/fail gate, and never presents host numbers as device numbers.
# It builds nothing for a simulator and launches no app.
#
# Usage: bash ios/tools/perf-cross-platform.sh [flags]
#   --skip-builds     skip macOS host + Catalyst + iOS-generic builds
#   --skip-catalyst   skip the Mac Catalyst xcodebuild
#   --skip-ios        skip the iOS generic-device (build-only) builds
#   --skip-bench      skip RailBench (ios/tools/bench, release)
#   --skip-shader     skip in-process Metal shader-compile timing
#   --skip-stylepack  skip the StylePack.shared host-resolution probe
# Env:
#   PERF_WORK   scratch dir (default: $TMPDIR/opencode/perf-crossplatform,
#               falling back to the macOS temp dir used by prior sessions)
#   PERF_OUT    results dir (default: $PERF_WORK/results-<timestamp>)
# One heavy job at a time: before each build/run the script waits until no
# real xcodebuild/swift build/swift test process is running (shell wait
# loops that merely mention those strings do not count).
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$IOS_DIR/.." && pwd)"
RAILKIT_PATH="$IOS_DIR/RailKit"

SKIP_BUILDS=0; SKIP_CATALYST=0; SKIP_IOS=0; SKIP_BENCH=0; SKIP_SHADER=0; SKIP_STYLEPACK=0
for arg in "$@"; do
  case "$arg" in
    --skip-builds) SKIP_BUILDS=1 ;;
    --skip-catalyst) SKIP_CATALYST=1 ;;
    --skip-ios) SKIP_IOS=1 ;;
    --skip-bench) SKIP_BENCH=1 ;;
    --skip-shader) SKIP_SHADER=1 ;;
    --skip-stylepack) SKIP_STYLEPACK=1 ;;
    -h|--help) grep '^#' "$0" | head -30; exit 0 ;;
    *) echo "unknown flag: $arg (try --help)" >&2; exit 2 ;;
  esac
done

WORK="${PERF_WORK:-${TMPDIR:-/private/var/folders/rv/5lcwz9x15x77g62q_68lw9w40000gn/T/opencode}/opencode/perf-crossplatform}"
mkdir -p "$WORK"
OUT="${PERF_OUT:-$WORK/results-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUT"
RESULTS="$OUT/results.txt"
DERIVED="$WORK/derived"
echo "perf-cross-platform $(date -u +%Y-%m-%dT%H:%M:%SZ) host=$(hostname) arch=$(uname -m) macos=$(sw_vers -productVersion)" | tee "$RESULTS"

# --- heavy-job gate (python file so this shell's cmdline never self-matches)
cat > "$WORK/wait-heavy.py" <<'PY'
import subprocess, time, sys, os
PATTERN = 'xcodebuil[d]|swift buil[d]|swift tes[t]|swift-fronten[d]'
def real():
    out = subprocess.run(['pgrep','-f',PATTERN], capture_output=True, text=True).stdout.split()
    r=[]
    for pid in out:
        if pid == str(os.getpid()): continue
        comm = subprocess.run(['ps','-o','comm=','-p',pid], capture_output=True, text=True).stdout.strip().rsplit('/',1)[-1]
        if comm in ('zsh','sh','bash'): continue
        r.append((pid,comm))
    return r
deadline = time.time()+2400
while True:
    r = real()
    if not r: print('HEAVY-CLEAR'); break
    print('waiting:', r, flush=True)
    if time.time() > deadline: print('TIMEOUT-40MIN'); sys.exit(2)
    time.sleep(10)
PY
wait_heavy() { python3 "$WORK/wait-heavy.py"; }

record() { echo "$*" | tee -a "$RESULTS"; }

run_timed() { # $1 label, rest = command
  local label="$1"; shift
  wait_heavy || { record "BUILD $label SKIPPED heavy-timeout"; return 1; }
  local start=$SECONDS; local log="$OUT/$label.log"
  "$@" >"$log" 2>&1; local rc=$?
  record "BUILD $label exit=$rc wall_s=$((SECONDS-start)) log=$log"
  tail -3 "$log" | tee -a "$RESULTS"
  return $rc
}

# --- 1. builds ---------------------------------------------------------------
if [ "$SKIP_BUILDS" -eq 0 ]; then
  run_timed host-swift-build swift build --package-path "$RAILKIT_PATH" || true
  if [ "$SKIP_CATALYST" -eq 0 ]; then
    run_timed catalyst-app xcodebuild build -project "$IOS_DIR/RailMap.xcodeproj" -scheme RailMap \
      -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst' \
      CODE_SIGNING_ALLOWED=NO -derivedDataPath "$DERIVED/catalyst" -jobs 2 || true
  fi
  if [ "$SKIP_IOS" -eq 0 ]; then
    run_timed ios-generic-railcore xcodebuild build -project "$IOS_DIR/RailMap.xcodeproj" -scheme RailCore \
      -configuration Debug -destination 'generic/platform=iOS' \
      CODE_SIGNING_ALLOWED=NO -derivedDataPath "$DERIVED/ios-generic" -jobs 2 || true
    run_timed ios-generic-railmetal xcodebuild build -project "$IOS_DIR/RailMap.xcodeproj" -scheme RailMetal \
      -configuration Debug -destination 'generic/platform=iOS' \
      CODE_SIGNING_ALLOWED=NO -derivedDataPath "$DERIVED/ios-generic" -jobs 2 || true
  fi
fi

# --- 2. census + shader harness (host, release) ------------------------------
HARNESS="$WORK/perf-harness"
mkdir -p "$HARNESS/Sources/PerfHarness"
cat > "$HARNESS/Package.swift" <<EOF
// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "PerfHarness",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "$RAILKIT_PATH")],
    targets: [.executableTarget(name: "PerfHarness", dependencies: [
        .product(name: "RailCore", package: "RailKit"),
        .product(name: "TransitCore", package: "RailKit"),
        .product(name: "RailMetal", package: "RailKit"),
    ])]
)
EOF

cat > "$HARNESS/Sources/PerfHarness/main.swift" <<'SWIFT'
import Foundation
import Metal
import RailCore
import TransitCore
import RailMetal

// Delegating PackTripSolverTables over a demo TripPack. Mirrors the public
// delegations of the app's TripPackTables (MetalRailHost.swift) without
// importing RailMap; regenerated by perf-cross-platform.sh on every run.
final class HarnessTables: PackTripSolverTables, @unchecked Sendable {
    private let pack: TripPack
    init(pack: TripPack) { self.pack = pack }
    func sectionChain(intervalCode: String) -> [SectionChainPiece] {
        pack.intervalChain(forCode: intervalCode).map {
            SectionChainPiece(slot: $0.slot, line: $0.line, startCm: $0.startCm, endCm: $0.endCm)
        }
    }
    func sectionLengthCm(slot: Int32) -> Int32 { pack.sectionLengthCm(slot) }
    func sectionBounds(slot: Int32) -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        if slot >= CompiledTripPack.eraMin, let box = pack.eraBounds(Int(slot)) {
            return (box.minX, box.minY, box.maxX, box.maxY)
        }
        let box = pack.sectionBounds(Int(slot))
        return (box.minX, box.minY, box.maxX, box.maxY)
    }
    func platformOffset(stationOrd: Int32, slot: Int32, line: Int32) -> Int32? {
        pack.platformOffsetCm(station: stationOrd, slot: slot, line: line)
    }
    func stationOrd(region: String, n02Code: String) -> Int32? {
        pack.stationSlot(forN02Code: n02Code, region: region)
    }
    func stationFallbackMP(ord: Int32, date: String?, lineName: String?) -> (x: Double, y: Double)? {
        if pack.packVersion == 2 { return pack.stationFallbackMP(ord: ord, date: date, lineName: lineName) }
        guard let point = pack.stationAnchor(Int(ord), preferredLineIdx: nil, styleZoom: 12) else { return nil }
        return (Double(point.x), Double(point.y))
    }
    func n02LineInt(lineID: String) -> Int32 { pack.n02LineInt(forLineID: lineID) }
    func eraSlot(historyIDs: [String]) -> Int32? { pack.eraSlot(forHistoryIDs: historyIDs) }
    func allIntervalChainCodes() -> [String] { pack.allIntervalChainCodes() }
    func platformEntries(station: Int32) -> [(slot: Int32, line: Int32, offCm: Int32)] {
        pack.platformEntries(station: station)
    }
    func eraValidity(slot: Int32) -> [(fromInt: Int32, toInt: Int32)] { pack.eraValidity(slot: slot) }
    func allLineIDs() -> [(lineID: String, lineInt: Int32)] { pack.allLineIDs() }
    func allCurLineNames() -> [String] { pack.allCurLineNames() }
}

func emit(_ obj: [String: Any]) {
    let data = try! JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
    print("PERF_JSON " + String(decoding: data, as: UTF8.self))
}
func pct(_ xs: [Double], _ q: Double) -> Double {
    guard !xs.isEmpty else { return 0 }
    let s = xs.sorted()
    return s[min(s.count - 1, max(0, Int(q * Double(s.count))))]
}
func ms(_ t: ContinuousClock.Instant) -> Double {
    let d = ContinuousClock.now - t
    return Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) * 1e-15
}

let args = CommandLine.arguments
let repoRoot = ProcessInfo.processInfo.environment["PERF_REPO_ROOT"] ?? FileManager.default.currentDirectoryPath

if args.contains("--stylepack") {
    _ = StylePack.shared.sheet(contentScale: 2)
    emit(["mode": "stylepack", "ok": true])
    exit(0)
}

if args.contains("--shader") {
    guard let device = MTLCreateSystemDefaultDevice() else {
        emit(["mode": "shader", "available": false]); exit(0)
    }
    var times: [Double] = []
    var failures = 0
    for _ in 0..<3 {
        let t = ContinuousClock.now
        do {
            let r = try MetalRailRenderer(device: device, pixelFormat: .bgra8Unorm_srgb, sampleCount: 1)
            withExtendedLifetime(r) {}
        } catch { failures += 1 }
        times.append(ms(t))
    }
    emit(["mode": "shader", "available": true, "init_ms": times,
          "median_ms": pct(times, 0.5), "failures": failures])
    exit(0)
}

// Census: PackTripSolver over the real demo packs + shipped sample trains.
let packDir = ProcessInfo.processInfo.environment["PERF_PACK_DIR"]
    ?? (URL(fileURLWithPath: repoRoot).deletingLastPathComponent()
        .appending(path: "transit-style-test-app/build/japan").path)
let sampleFiles = [
    "app/data/train-store.json", "app/data/train-store-tw.json",
    "app/data/train-store-hk.json", "app/data/train-store-mo.json",
    "app/data/special-samples/new-year-grand-loop.json",
    "app/data/special-samples/tokyo-limited-express-loop.json",
]
var trainsByRegion: [String: [Train]] = [:]
for rel in sampleFiles {
    let url = URL(fileURLWithPath: repoRoot).appending(path: rel)
    let store = try JSONDecoder().decode(TrainStore.self, from: Data(contentsOf: url))
    for train in store.trains { trainsByRegion[train.region ?? "jp", default: []].append(train) }
}
let packName = ["jp": "japan", "tw": "taiwan", "hk": "hk", "mo": "mo"]
for region in ["jp", "tw", "hk", "mo"] {
    guard let trains = trainsByRegion[region], !trains.isEmpty else { continue }
    let packURL = URL(fileURLWithPath: packDir).appending(path: "\(packName[region]!).trippack")
    let pack = try TripPack(url: packURL)
    let tables = HarnessTables(pack: pack)
    for hints in [true, false] {
        let t0 = ContinuousClock.now
        let solver = PackTripSolver(tables: tables, region: region, hintsEnabled: hints)
        let graphWallMs = ms(t0)
        var perTrip: [Double] = []
        var emitted = 0, refs = 0, gaps = 0, withGaps = 0
        var diagnostics: [String: Int] = [:]
        var legMethods: [String: Int] = [:]
        for train in trains {
            let t = ContinuousClock.now
            let (outcome, legs) = solver.compile(train: train)
            perTrip.append(ms(t))
            for leg in legs { legMethods[leg.method, default: 0] += 1 }
            switch outcome {
            case .trip(let trip):
                emitted += 1; refs += trip.refs.count; gaps += trip.gaps.count
                if !trip.gaps.isEmpty { withGaps += 1 }
            case .diagnostic(let d): diagnostics[d.reason, default: 0] += 1
            }
        }
        let c = solver.snapshotCounters()
        emit([
            "mode": "census", "region": region, "hints": hints, "trains": trains.count,
            "graph_wall_ms": graphWallMs, "graph_build_ms": c.graphBuildMs,
            "graph_edges": c.graphEdges, "skipped_unmapped": c.skippedUnmappedCodes,
            "skipped_empty": c.skippedEmptyChains,
            "emitted": emitted, "diagnostics": diagnostics,
            "refs": refs, "gaps": gaps, "trips_with_gaps": withGaps,
            "solve_ms_mean": perTrip.reduce(0, +) / Double(max(1, perTrip.count)),
            "solve_ms_median": pct(perTrip, 0.5), "solve_ms_p95": pct(perTrip, 0.95),
            "solve_ms_max": perTrip.max() ?? 0,
            "legs_by_method": legMethods, "legs_by_failure": c.legsByFailure,
            "pattern_index_ms": c.patternIndexBuildMs, "patterns_loaded": c.patternsLoaded,
        ])
        withExtendedLifetime(solver) {}
    }
}
SWIFT

run_timed perf-harness-build swift build -c release --package-path "$HARNESS" --scratch-path "$WORK/harness-scratch" || true
HARNESS_BIN="$WORK/harness-scratch/release/PerfHarness"

run_perf() { # $1 label, rest args
  local label="$1"; shift
  if [ ! -x "$HARNESS_BIN" ]; then record "PERF $label UNAVAILABLE harness-not-built"; return 0; fi
  wait_heavy || { record "PERF $label SKIPPED heavy-timeout"; return 0; }
  local start=$SECONDS
  PERF_REPO_ROOT="$REPO_ROOT" /usr/bin/time -l "$HARNESS_BIN" "$@" >"$OUT/$label.log" 2>&1; local rc=$?
  record "PERF $label exit=$rc wall_s=$((SECONDS-start)) log=$OUT/$label.log"
  grep '^PERF_JSON ' "$OUT/$label.log" | tee -a "$RESULTS" || true
  grep 'maximum resident set size' "$OUT/$label.log" | tee -a "$RESULTS" || true
}

run_perf census
if [ "$SKIP_SHADER" -eq 0 ]; then run_perf shader --shader; fi
if [ "$SKIP_STYLEPACK" -eq 0 ]; then run_perf stylepack --stylepack; fi

# --- 3. RailBench (optional, host release arithmetic only) -------------------
if [ "$SKIP_BENCH" -eq 0 ]; then
  BENCH="$IOS_DIR/tools/bench"
  run_timed bench-build swift build -c release --package-path "$BENCH" --scratch-path "$WORK/bench-scratch" || true
  if [ -x "$WORK/bench-scratch/release/RailBench" ]; then
    wait_heavy || true
    "$WORK/bench-scratch/release/RailBench" routes search >"$OUT/railbench.log" 2>&1 || true
    record "PERF railbench log=$OUT/railbench.log"
    grep -E 'median' "$OUT/railbench.log" | head -20 | tee -a "$RESULTS" || true
  fi
fi

record "DONE results=$RESULTS"
echo "Results: $RESULTS"
