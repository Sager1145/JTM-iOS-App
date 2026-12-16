import Foundation

// RailGraph.swift (U2c, CONTRACT §1.1, §2.5; Amendment 2 §2.2, P-7): one tile level of a railpack, or a graph built
// programmatically for tests. No services, no continuation: slot order is `links[k].relations` as stored (D-6).
// Every level shares the same `lines` and the same `stations` order; only `StationRecord.node` differs per level.

public enum RailGraphError: Error, CustomStringConvertible, Equatable {
    case unsupportedFormat(String)
    case invalidPackage(String)       // a CONTRACT §3.2 validation failure
    case invalidGraph(String)         // an index / geometry failure of `RailGraph.init`

    public var description: String {
        switch self {
        case .unsupportedFormat(let f): return "unsupported package format \(f) (expected transit-style-test.native-package.v3)"
        case .invalidPackage(let m): return "invalid native package: \(m)"
        case .invalidGraph(let m): return "invalid rail graph: \(m)"
        }
    }
}

public final class RailGraph: @unchecked Sendable {
    private static let instanceIDLock = NSLock()
    private static var nextInstanceID: UInt64 = 0
    private static func allocateInstanceID() -> UInt64 {
        instanceIDLock.lock()
        defer { instanceIDLock.unlock() }
        nextInstanceID &+= 1
        return nextInstanceID
    }

    /// Monotonic per-instance identity, never reused even when a new `RailGraph` is allocated at a freed address.
    public let instanceID: UInt64
    public let lines: [GraphLine]
    public let nodes: [GraphNode]
    public let links: [GraphLink]
    public let stations: [StationRecord]
    public let systemCount: Int
    public let bounds: Rect2                                   // mp
    public let tileZoom: Int                                   // z: the level this graph is (D-21)

    /// Validates indices, builds incoming/outgoing (any values passed in `nodes` are replaced); used by tests.
    /// `TransitJunction::addLink`: a link is added to `incoming` of its `to` node and `outgoing` of its `from` node;
    /// a self-loop (`from == to`) is in neither.
    public init(lines: [GraphLine], nodes: [GraphNode], links: [GraphLink], stations: [StationRecord], tileZoom: Int) throws {
        func fail(_ m: String) -> RailGraphError { .invalidGraph(m) }
        if let bad = lines.first(where: { $0.system < 0 }) { throw fail("line \(bad.id) has negative system") }
        var built = nodes.map { GraphNode(id: $0.id, mapPoint: $0.mapPoint) }
        var box = Rect2.null
        for n in nodes { box = box.union(n.mapPoint) }
        for (k, l) in links.enumerated() {
            guard nodes.indices.contains(l.from), nodes.indices.contains(l.to) else { throw fail("link \(l.id) node out of range") }
            guard l.mapPoints.count >= 2 else { throw fail("link \(l.id) has \(l.mapPoints.count) points") }
            var seen = Set<LineIndex>()
            for r in l.relations {
                guard lines.indices.contains(r) else { throw fail("link \(l.id) relation \(r) out of range") }
                guard seen.insert(r).inserted else { throw fail("link \(l.id) duplicate relation \(r)") }
            }
            if l.from != l.to {
                built[l.from].outgoing.append(k)
                built[l.to].incoming.append(k)
            }
            for p in l.mapPoints { box = box.union(p) }
        }
        for s in stations {
            if let n = s.node, !nodes.indices.contains(n) { throw fail("station \(s.id) node \(n) out of range") }
            if let p = s.parent, !stations.indices.contains(p) { throw fail("station \(s.id) parent \(p) out of range") }
            if let c = s.children.first(where: { !stations.indices.contains($0) }) { throw fail("station \(s.id) child \(c) out of range") }
            if let l = s.lines.first(where: { !lines.indices.contains($0) }) { throw fail("station \(s.id) line \(l) out of range") }
            box = box.union(s.point)
        }
        self.instanceID = Self.allocateInstanceID()
        self.lines = lines
        self.nodes = built
        self.links = links
        self.stations = stations
        self.systemCount = (lines.map(\.system).max() ?? -1) + 1
        self.bounds = box
        self.tileZoom = tileZoom
    }

    /// Fast internal constructor for pre-validated `TilePack` / `TileViewMerge` graphs (skips redundant per-relation Set
    /// allocations and bounds checks that `RailPack` already verified offline).
    init(uncheckedLines lines: [GraphLine], nodes: [GraphNode], links: [GraphLink], stations: [StationRecord], tileZoom: Int) {
        var built = nodes.map { GraphNode(id: $0.id, mapPoint: $0.mapPoint) }
        var box = Rect2.null
        for n in built { box = box.union(n.mapPoint) }
        for (k, l) in links.enumerated() {
            if l.from != l.to {
                built[l.from].outgoing.append(k)
                built[l.to].incoming.append(k)
            }
            for p in l.mapPoints { box = box.union(p) }
        }
        for s in stations { box = box.union(s.point) }
        self.instanceID = Self.allocateInstanceID()
        self.lines = lines
        self.nodes = built
        self.links = links
        self.stations = stations
        self.systemCount = (lines.map(\.system).max() ?? -1) + 1
        self.bounds = box
        self.tileZoom = tileZoom
    }

}
