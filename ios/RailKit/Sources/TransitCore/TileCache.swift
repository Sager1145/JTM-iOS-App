import Foundation

// TileCache.swift (unit TILE, TILE-DESIGN §3): a byte-budgeted LRU with pinning, the one cache type behind the
// decoded-tile cache (`PackTileStore`) and the GPU-buffer cache (RailMetal). Apple: decoded tiles are kept per key in
// `gdc::LayerDataStore` (PERF-035, `get@0x1cbf41bf8`); the raw `gdc::ResourceStore` LRU touches every key of the
// current selection so it is never evicted (`ResourceStore::purge@0x1cbf50ddc`); a tile standing in or drawn is never
// evicted (J T6, LD-6). Capacities are runtime fields Apple's binary does not reveal (PERF-035 "unresolved"), so the
// budgets are host values (TILE-DESIGN §3.3, H-TILE-2).

/// Counters of one cache (hit rates for the report and the inspector).
public struct TileCacheStats: Equatable, Sendable {
    public var hits = 0, misses = 0, insertions = 0, evictions = 0
    public var bytes = 0, count = 0, peakBytes = 0, pinned = 0
    public var hitRate: Double { hits + misses == 0 ? 0 : Double(hits) / Double(hits + misses) }
    public init() {}
}

public final class TileCache<Key: Hashable, Value>: @unchecked Sendable {
    public typealias Stats = TileCacheStats

    private final class Node {
        let key: Key
        var value: Value
        var cost: Int
        weak var prev: Node?
        var next: Node?
        init(key: Key, value: Value, cost: Int) { self.key = key; self.value = value; self.cost = cost }
    }

    public let budget: Int                        // bytes
    private let releaseQueue: DispatchQueue?
    private let onEvict: ((Key, Value) -> Void)?
    private let lock = NSLock()
    private var map: [Key: Node] = [:]
    private var head: Node?, tail: Node?          // head = most recently used
    private var pinnedKeys = Set<Key>()
    private var stat = Stats()

    /// `releaseQueue`: evicted values are handed to it and their last cache reference is dropped there (GPU buffers are
    /// released off the main thread); `onEvict` runs on that queue (or inline when nil), outside the lock.
    public init(budget: Int, releaseQueue: DispatchQueue? = nil, onEvict: ((Key, Value) -> Void)? = nil) {
        self.budget = budget; self.releaseQueue = releaseQueue; self.onEvict = onEvict
    }

    public var stats: Stats { lock.lock(); defer { lock.unlock() }; return stat }
    /// Counted lookup; a hit becomes most recently used.
    public func value(for key: Key) -> Value? {
        lock.lock(); defer { lock.unlock() }
        guard let n = map[key] else { stat.misses += 1; return nil }
        stat.hits += 1
        moveToFront(n)
        return n.value
    }

    /// Uncounted lookup that does not change recency (stand-in search, LD-6).
    public func peek(_ key: Key) -> Value? { lock.lock(); defer { lock.unlock() }; return map[key]?.value }
    public func contains(_ key: Key) -> Bool { lock.lock(); defer { lock.unlock() }; return map[key] != nil }

    public func insert(_ value: Value, for key: Key, cost: Int) {
        lock.lock()
        if let n = map[key] {
            stat.bytes += cost - n.cost
            n.value = value; n.cost = cost
            moveToFront(n)
        } else {
            let n = Node(key: key, value: value, cost: cost)
            map[key] = n
            pushFront(n)
            stat.bytes += cost
            stat.count += 1
        }
        stat.insertions += 1
        stat.peakBytes = max(stat.peakBytes, stat.bytes)
        let evicted = trim()
        lock.unlock()
        release(evicted)
    }

    /// The keys drawn this frame (selection + stand-ins): touched (most recently used, in the given order's reverse so
    /// the first key ends up in front) and never evicted until the next call. May leave the cache over budget.
    public func pin<S: Sequence>(_ keys: S) where S.Element == Key {
        lock.lock()
        let list = Array(keys)
        pinnedKeys = Set(list)
        for k in list.reversed() { if let n = map[k] { moveToFront(n) } }
        stat.pinned = pinnedKeys.filter { map[$0] != nil }.count
        let evicted = trim()
        lock.unlock()
        release(evicted)
    }

    public func remove(_ key: Key) {
        lock.lock()
        var evicted: [(Key, Value)] = []
        if let n = map.removeValue(forKey: key) { unlink(n); stat.bytes -= n.cost; stat.count -= 1; evicted.append((n.key, n.value)) }
        lock.unlock()
        release(evicted)
    }

    public func removeAll() {
        lock.lock()
        let evicted = map.values.map { ($0.key, $0.value) }
        map.removeAll(); head = nil; tail = nil; stat.bytes = 0; stat.count = 0; stat.pinned = 0
        lock.unlock()
        release(evicted)
    }

    /// Keys from most to least recently used (tests, inspector).
    public var keysByRecency: [Key] {
        lock.lock(); defer { lock.unlock() }
        var out: [Key] = [], n = head
        while let c = n { out.append(c.key); n = c.next }
        return out
    }

    // MARK: List

    /// Evicts least recently used unpinned entries while over budget (lock held).
    private func trim() -> [(Key, Value)] {
        var out: [(Key, Value)] = []
        var n = tail
        while stat.bytes > budget, let c = n {
            n = c.prev
            if pinnedKeys.contains(c.key) { continue }
            unlink(c)
            map[c.key] = nil
            stat.bytes -= c.cost; stat.count -= 1; stat.evictions += 1
            out.append((c.key, c.value))
        }
        return out
    }

    private func release(_ evicted: [(Key, Value)]) {
        guard !evicted.isEmpty else { return }
        if let q = releaseQueue {
            let onEvict = self.onEvict
            q.async { for (k, v) in evicted { onEvict?(k, v) } }            // last reference dropped on `q`
        } else {
            for (k, v) in evicted { onEvict?(k, v) }
        }
    }

    private func pushFront(_ n: Node) {
        n.prev = nil; n.next = head
        head?.prev = n
        head = n
        if tail == nil { tail = n }
    }
    private func unlink(_ n: Node) {
        if let p = n.prev { p.next = n.next } else { head = n.next }
        if let x = n.next { x.prev = n.prev } else { tail = n.prev }
        n.prev = nil; n.next = nil
    }
    private func moveToFront(_ n: Node) {
        guard head !== n else { return }
        unlink(n); pushFront(n)
    }
}

/// Budgets (TILE-DESIGN §3.3, host H-TILE-2). Working set from Apple's loading rules: ≤ 9 keys per view (5.2, R-11 §3),
/// stand-ins over max(z,6)−5 … z+3 (5.5, PERF-034) and no visible eviction within 10 minutes (I §A2), sized against
/// the measured decoded cost per tile (TILE-REPORT).
public enum TileCacheBudget {
    /// Decoded tiles (`PackTile`).
    public static let decodedBytes = 48 << 20
    /// Built GPU buffers (vertex/index buffers and style textures per tile, RailMetal).
    public static let gpuBytes = 96 << 20
    /// Stored tile builds (LD-7: mesh, style textures, per-tile layout) in the scheduler.
    public static let buildBytes = 64 << 20
}

/// The three tile-cache byte caps as one host-injected value (F1 tiering): the host picks the tier from the
/// device profile (TransitCore must not read RailCore's `ResourceProfile`) and passes the value to
/// `RenderCoordinator` and to the `PackTileStore` it creates. `decodedBytes` bounds `PackTileStore.decoded`,
/// `buildBytes` bounds the scheduler's stored builds, and `gpuBytes` is the cap for RailMetal's GPU-buffer
/// cache — it travels with the other two so one value describes the tier (RailMetal's `RibbonBuffers` reads
/// `TileCacheBudget.gpuBytes` today; consuming this field there is the remaining follow-up).
public struct TileCacheBudgets: Equatable, Sendable {
    public var decodedBytes: Int
    public var buildBytes: Int
    public var gpuBytes: Int

    public init(decodedBytes: Int, buildBytes: Int, gpuBytes: Int) {
        self.decodedBytes = decodedBytes
        self.buildBytes = buildBytes
        self.gpuBytes = gpuBytes
    }

    /// Sum of the three caps, for the host's memory accounting against its device budget.
    public var totalBytes: Int { decodedBytes + buildBytes + gpuBytes }

    /// The historical fixed budgets above (48 + 64 + 96 = 208 MB): the default, so a host that injects
    /// nothing (the demo) behaves exactly as before.
    public static let standard = TileCacheBudgets(
        decodedBytes: TileCacheBudget.decodedBytes,
        buildBytes: TileCacheBudget.buildBytes,
        gpuBytes: TileCacheBudget.gpuBytes)

    /// Compact-tier caps (16 + 24 + 40 = 80 MB): for devices whose per-process limit is the binding
    /// constraint, leaving the rest of the ≤300 MB peak budget for solver inputs, the graph and trips.
    public static let compact = TileCacheBudgets(
        decodedBytes: 16 << 20, buildBytes: 24 << 20, gpuBytes: 40 << 20)
}

/// Pack + decoded-tile cache: memory first, then the mapped pack (5.3 "memory, then disk"; PERF-035). Thread-safe;
/// `tile(_:)` decodes on the caller's thread (the 3-wide tile queue, W-5 / PERF-022).
public final class PackTileStore: @unchecked Sendable {
    public let pack: TilePack
    public let decoded: TileCache<TileKey, PackTile>

    public init(pack: TilePack, budget: Int = TileCacheBudget.decodedBytes) {
        self.pack = pack
        decoded = TileCache(budget: budget)
    }

    /// nil = no data in that tile (an empty tile, answered from the index without touching the cache counters).
    /// Throws only on a corrupt blob.
    public func tile(_ key: TileKey) throws -> PackTile? {
        guard pack.entry(key) != nil else { return nil }
        if let t = decoded.value(for: key) { return t }
        guard let t = try pack.decode(key) else { return nil }
        decoded.insert(t, for: key, cost: t.byteCost)
        return t
    }
}
