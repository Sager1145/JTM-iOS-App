import Foundation

// TileView.swift (unit TILE, TILE-DESIGN §4.4): the drawn tiles of the frame's level, merged into one small level
// ("the view") for the consumers that read one graph: label lines and label layout, hit tests, the inspector and the
// automation dump. Built on the layout queue from the stored tile builds; its size is bounded by the view (≤ 9 keys,
// Z-13), never by the dataset. Level order is restored from the pack's ordinals, so every order-dependent rule decides
// as it did on the whole level. Markers are made per tile (StationLayout on each slice, home records only) and remapped.
// Apple keeps per-tile TransitTileData and lays labels out per tile with dedup; this merge is the host analogue [host].

/// One stored tile build offered to the view.
struct ViewInput: @unchecked Sendable {
    var key: TileKey
    var restyleId: Int
    var slice: PackTile
    var layout: LayoutResult              // the tile's own layout (tile index space)
    var frame: TileFrame                  // its built frame (mesh rows keyed in tile index space)
    var stationTopology: StationLayout.PreparedTopology? = nil
}

/// A merged view (immutable).
final class TileView: @unchecked Sendable {
    let id: Int
    let mergeId: Int
    let restyleId: Int
    let zoom: StyleZoom                   // style zoom of the marker pass
    let level: RenderCoordinator.Level?
    let layout: LayoutResult
    let markers: [StationMarker]
    /// Shared displaced centerline cache for this view (reused across `hitTest` and `TripLayerModel`).
    let ribbonCache: RibbonCenterlines.Cache?
    /// Per tile: its frame with mesh rows keyed by view pieces, and the restyle it was built from.
    let frames: [TileKey: (restyleId: Int, frame: TileFrame)]
    /// (key, restyleId) of every input, the signature the scheduler compares.
    let signature: [Int]
    let milliseconds: Double

    init(id: Int, mergeId: Int = 0, restyleId: Int, zoom: StyleZoom, level: RenderCoordinator.Level?, layout: LayoutResult,
         markers: [StationMarker], ribbonCache: RibbonCenterlines.Cache? = nil,
         frames: [TileKey: (restyleId: Int, frame: TileFrame)], signature: [Int], milliseconds: Double) {
        self.id = id; self.mergeId = mergeId; self.restyleId = restyleId; self.zoom = zoom; self.level = level; self.layout = layout
        self.markers = markers
        self.ribbonCache = ribbonCache ?? level.map { RibbonCenterlines.Cache(level: $0, layout: layout) }
        self.frames = frames; self.signature = signature; self.milliseconds = milliseconds
    }

    static func signature(_ inputs: [(key: TileKey, restyleId: Int)]) -> [Int] {
        inputs.sorted { $0.key < $1.key }.flatMap { [Int($0.key.x), Int($0.key.y), Int($0.key.z), $0.restyleId] }
    }
}

extension LayoutResult {
    static let empty = LayoutResult(links: [], offsets: SegmentTable(), endNormals: SegmentTable(), junctionSlots: IndexMap(), collapsedPieces: [])
}

enum TileViewMerge {
    struct Result {
        var level: RenderCoordinator.Level
        var layout: LayoutResult
        var stationOf: [[StationIndex]]               // per input: tile station → view station
        var frames: [TileKey: (restyleId: Int, frame: TileFrame)]
    }

    /// Ascending union of ascending lists.
    private static func union(_ lists: [[Int]]) -> [Int] {
        var all: [Int] = []
        all.reserveCapacity(lists.reduce(0) { $0 + $1.count })
        for l in lists { all.append(contentsOf: l) }
        all.sort()
        var out: [Int] = []
        out.reserveCapacity(all.count)
        for v in all where out.last != v { out.append(v) }
        return out
    }

    /// Position in `list` of every element of `sub` (both ascending); −1 where `list` does not hold it.
    private static func positions(of sub: [Int], in list: [Int]) -> [Int] {
        var out = [Int](repeating: -1, count: sub.count)
        var j = 0
        for (i, v) in sub.enumerated() {
            while j < list.count, list[j] < v { j += 1 }
            if j < list.count, list[j] == v { out[i] = j }
        }
        return out
    }

    /// Inputs of one tile zoom, any order. Own pieces only; every node and station of every slice (context records keep
    /// the H-15 groups and the parent chains complete). Every index space is a level ordinal list in ascending order, so
    /// the maps between tile and view indices are arrays made by walking two sorted lists; nothing is hashed.
    static func merge(_ inputs: [ViewInput], lines: [GraphLine], tileZoom: Int) throws -> Result {
        let inputs = inputs.sorted { $0.key < $1.key }
        // Nodes and stations: union by level index.
        let nodeList = union(inputs.map(\.slice.nodeOrder)), stationList = union(inputs.map(\.slice.stationOrder))
        let nodeOf = inputs.map { positions(of: $0.slice.nodeOrder, in: nodeList) }          // tile node → view node
        let stationOf = inputs.map { positions(of: $0.slice.stationOrder, in: stationList) }
        // Own pieces in level order: (link index, ordinal along the link).
        struct Own { var link: Int, ordinal: Int, input: Int, local: PieceIndex }
        var own: [Own] = []
        for (n, i) in inputs.enumerated() {
            for p in i.slice.ownPieces {
                own.append(Own(link: i.slice.linkOrder[i.slice.network.pieces[p].link], ordinal: i.slice.pieceOrdinal[p], input: n, local: p))
            }
        }
        own.sort { ($0.link, $0.ordinal) < ($1.link, $1.ordinal) }
        var linkList: [Int] = []
        for o in own where linkList.last != o.link { linkList.append(o.link) }
        let linkOf = inputs.map { positions(of: $0.slice.linkOrder, in: linkList) }          // tile link → view link, −1 = no own piece
        var pieceOf: [[PieceIndex]] = inputs.map { [PieceIndex](repeating: -1, count: $0.slice.network.pieces.count) }
        for (v, o) in own.enumerated() { pieceOf[o.input][o.local] = v }

        // Graph: nodes, links (polyline = its view pieces in order), stations.
        var nodes = [GraphNode?](repeating: nil, count: nodeList.count)
        for (n, i) in inputs.enumerated() {
            for k in i.slice.nodeOrder.indices where nodes[nodeOf[n][k]] == nil {
                nodes[nodeOf[n][k]] = GraphNode(id: i.slice.graph.nodes[k].id, mapPoint: i.slice.graph.nodes[k].mapPoint)
            }
        }
        var linkSource = [(input: Int, local: LinkIndex)?](repeating: nil, count: linkList.count)
        var polylines = [[Vec2]](repeating: [], count: linkList.count)
        for o in own {
            let p = inputs[o.input].slice.network.pieces[o.local], t = p.tile
            let v = linkOf[o.input][p.link]
            if linkSource[v] == nil { linkSource[v] = (o.input, p.link) }
            for q in p.points {
                let m = t.origin + Vec2(Double(q.x), Double(q.y)) * t.size
                if polylines[v].last != m { polylines[v].append(m) }
            }
        }
        let links: [GraphLink] = linkSource.enumerated().map { v, src in
            let n = src!.input, s = inputs[n].slice, l = s.graph.links[src!.local]
            return GraphLink(id: l.id, from: nodeOf[n][l.from], to: nodeOf[n][l.to],
                             mapPoints: polylines[v], relations: l.relations, appleOrder: l.appleOrder)
        }
        var stations = [StationRecord?](repeating: nil, count: stationList.count)
        for (n, i) in inputs.enumerated() {
            let s = i.slice
            for k in s.stationOrder.indices where stations[stationOf[n][k]] == nil {
                var r = s.graph.stations[k]
                r.node = r.node.map { nodeOf[n][$0] }
                r.parent = r.parent.map { stationOf[n][$0] }
                r.children = []
                stations[stationOf[n][k]] = r
            }
        }
        var records = stations.map { $0! }
        for k in records.indices { if let p = records[k].parent { records[p].children.append(k) } }
        let graph = RailGraph(uncheckedLines: lines, nodes: nodes.map { $0! }, links: links, stations: records, tileZoom: tileZoom)

        // Network and layout: per link from its first tile (identical in every tile); per own piece appended in view order.
        var pieces: [LinkPiece] = []
        pieces.reserveCapacity(own.count)
        var piecesOfLink: [[PieceIndex]] = Array(repeating: [], count: links.count)
        var incoming: [[PieceIndex]] = Array(repeating: [], count: nodeList.count)
        var outgoing: [[PieceIndex]] = Array(repeating: [], count: nodeList.count)
        var piecesInTile: [TileKey: [PieceIndex]] = [:]
        var offsets = SegmentTable<SegmentOffsets>()
        var endNormals = SegmentTable<(start: EndNormal, end: EndNormal)>()
        var junctionSlots = IndexMap<SmallMap<SegmentKey, JunctionSlot>>(count: nodeList.count)
        var collapsed = Set<PieceIndex>()
        let linkLayouts: [LinkLayout] = linkSource.map { inputs[$0!.input].layout.links[$0!.local] }
        offsets.reserveCapacity(pieces: own.count, segments: inputs.reduce(0) { $0 + $1.layout.offsets.count })
        endNormals.reserveCapacity(pieces: own.count, segments: inputs.reduce(0) { $0 + $1.layout.endNormals.count })
        for (v, o) in own.enumerated() {
            let i = inputs[o.input], s = i.slice, lay = i.layout
            let local = s.network.pieces[o.local]
            var p = local
            func end(_ e: PieceEnd) -> PieceEnd {
                if case .junction(let n) = e { return .junction(nodeOf[o.input][n]) }
                return e
            }
            p.link = linkOf[o.input][local.link]; p.start = end(local.start); p.end = end(local.end)
            pieces.append(p)
            piecesOfLink[p.link].append(v)
            piecesInTile[p.tile, default: []].append(v)
            if p.start != p.end {
                if case .junction(let n) = p.start { outgoing[n].append(v) }
                if case .junction(let n) = p.end { incoming[n].append(v) }
            }
            if lay.collapsedPieces.contains(o.local) { collapsed.insert(v) }
            offsets.appendPiece(v, from: lay.offsets, piece: o.local)
            endNormals.appendPiece(v, from: lay.endNormals, piece: o.local)
            for e in [local.start, local.end] {
                guard case .junction(let n) = e, let table = lay.junctionSlots[n] else { continue }
                for (seg, slot) in table where seg.piece == o.local {
                    junctionSlots[nodeOf[o.input][n], default: SmallMap()][SegmentKey(piece: v, line: seg.line)] = slot
                }
            }
        }
        let network = TileNetwork(pieces: pieces, piecesOfLink: piecesOfLink, incoming: incoming, outgoing: outgoing,
                                  piecesInTile: piecesInTile)
        let layout = LayoutResult(links: linkLayouts, offsets: offsets, endNormals: endNormals, junctionSlots: junctionSlots,
                                  collapsedPieces: collapsed)

        // Frames with view-keyed mesh rows and batch segments (hit test, inspector, dump); the GPU data is untouched.
        var frames: [TileKey: (restyleId: Int, frame: TileFrame)] = [:]
        for (n, i) in inputs.enumerated() {
            var f = i.frame
            var rows: [(piece: PieceIndex, line: LineIndex, row: Int)] = []
            rows.reserveCapacity(f.mesh.rowOf.count)
            for (seg, row) in f.mesh.rowOf where pieceOf[n][seg.piece] >= 0 { rows.append((pieceOf[n][seg.piece], seg.line, row)) }
            rows.sort { $0.piece < $1.piece }
            var rowOf = SegmentTable<Int>()
            rowOf.reserveCapacity(pieces: own.count, segments: rows.count)
            for r in rows { rowOf[SegmentKey(piece: r.piece, line: r.line)] = r.row }
            f.mesh.rowOf = rowOf
            for b in f.mesh.batches.indices {
                f.mesh.batches[b].segments = f.mesh.batches[b].segments.map { seg in
                    SegmentKey(piece: pieceOf[n][seg.piece], line: seg.line)
                }
            }
            frames[i.key] = (i.restyleId, f)
        }
        return Result(level: RenderCoordinator.Level(graph: graph, tiles: network), layout: layout, stationOf: stationOf,
                      frames: frames)
    }
}
