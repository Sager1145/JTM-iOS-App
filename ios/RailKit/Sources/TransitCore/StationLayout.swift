import Foundation
import simd

// U8 owns this file (CONTRACT §1.1, §2.9; Amendment 1 D-1…D-5, B-5, F-3, D-11, H-15). `StationLayout.Inputs` is declared
// in Types.swift. Engine routines: TransitTileData::createNodes (STAT-008 W12), TransitConnectedNode ctor / createDots /
// initializeExternalIcon / updateExternalIcon / updateMaxLinkOffset (STAT-004/005/006, ch24 §24.6),
// TransitNodeExternalIcon::updateRadius (W28), Label::layoutForStaging / layoutForDisplay (F-3).

extension LabelWindow {
    /// D-3: minZ = max(0, q(minZoomRank)) (I-10); maxZ = maxZoomRank == 0 ? 254 : q(maxZoomRank) (PointPosition ctor).
    public init(minZoomRank: Float, maxZoomRank: Float) {
        self.init(minZ: max(0, Self.q(minZoomRank)), maxZ: maxZoomRank == 0 ? 254 : Self.q(maxZoomRank))
    }

    /// z: `frinta(10·x)·0.1f` (`0x3dcccccd`, Label::layoutForStaging).
    static func q(_ x: Float) -> Float { (x * 10).rounded() * 0.1 }

    /// F-3 (EXACT, layoutForDisplay): < minZ − 0.4 outside; < minZ band; < maxZ inside; ≤ maxZ + 0.4 band; else outside.
    public func zone(zL: Float) -> LabelZone {
        let band: Float = 0.4                                  // 0x3ecccccd
        if zL < minZ - band { return .outside }
        if zL < minZ { return .band }
        if zL < maxZ { return .inside }
        if zL <= maxZ + band { return .band }
        return .outside
    }
}

public final class StationLayout: @unchecked Sendable {
    /// Precomputed station-to-junction topology of one `(graph, tiles, layout)` — invariant across `0.01` `zL` marker refreshes.
    public struct PreparedTopology: @unchecked Sendable {
        let nodes: [(NodeKind, NodeIndex?)]
        let carriers: Set<StationIndex>
        let linedNodes: Set<NodeIndex>
    }

    public static func prepareTopology(graph: RailGraph, tiles: TileNetwork, layout: LayoutResult) -> PreparedTopology {
        PreparedTopology(
            nodes: createNodes(graph: graph, tiles: tiles, layout: layout),
            carriers: nameCarriers(graph: graph),
            linedNodes: Set(graph.stations.compactMap { $0.lines.isEmpty ? nil : $0.node })
        )
    }

    /// Node mode byte (`node+0x3c`) of the previous pass, per record; dropped when the record has no marker, so a
    /// re-created icon re-decides with the initial ≥ 3 test (initializeExternalIcon).
    /// Keyed by record id, so per-tile passes (TILE-DESIGN §4.3) share one memory across tile index spaces.
    private var previousMode: [String: MarkerMode] = [:]
    private let normalForLinkPair: (PieceIndex, PieceIndex, NodeIndex, TileNetwork) -> Vec2f?

    /// N-1 (EXACT, I-27): dot colour of a dot without a segment (the centred dummy, an orphan without lines); VectorKit
    /// `__TEXT.__const` @`0x1cbfdb508` = `36 36 36 ff`.
    static let defaultDotColor = RGBA8(r: 0x36, g: 0x36, b: 0x36, a: 0xff)
    static let white = RGBA8(r: 255, g: 255, b: 255, a: 255)

    /// `normalForLinkPair` is injectable for tests; the engine path is `JunctionLayout.normalForLinkPair`.
    /// Keeps the mode memory of `ids` only (the records marked by the last set of per-tile passes).
    public func retainModes(_ ids: Set<String>) { previousMode = previousMode.filter { ids.contains($0.key) } }

    public init(normalForLinkPair: @escaping (PieceIndex, PieceIndex, NodeIndex, TileNetwork) -> Vec2f?
                    = { JunctionLayout.normalForLinkPair($0, $1, at: $2, tiles: $3) }) {
        self.normalForLinkPair = normalForLinkPair
    }

    /// Only records whose zone is inside or band (F-3); keeps mode hysteresis state. `only` (a tile slice's home
    /// records, TILE-DESIGN §4.3): markers only for those; the mode memory of the other records is left alone, and
    /// `retainModes(_:)` drops the records no pass marked.
    public func layout(graph: RailGraph, tiles: TileNetwork, layout: LayoutResult, iconStyles: StationIconStyleTable,
                       inputs: Inputs, only: Set<StationIndex>? = nil,
                       prepared: PreparedTopology? = nil) -> [StationMarker] {
        let topo = prepared ?? Self.prepareTopology(graph: graph, tiles: tiles, layout: layout)
        let nodes = topo.nodes
        let carriers = topo.carriers
        let linedNodes = topo.linedNodes
        let cs = inputs.contentScale
        var markers: [StationMarker] = []
        var modes: [String: MarkerMode] = [:]
        // A record without lines on a node that a record with lines also uses would be an orphan marker outranking
        // the real one (which then loses its dots, D-11); such siblings are skipped (data from other sources).
        let candidateIndices: [StationIndex] = only.map { $0.sorted() } ?? Array(graph.stations.indices)
        for s in candidateIndices where s >= 0 && s < graph.stations.count {
            let record = graph.stations[s]
            guard !record.labelSuppressed,
                  !(record.lines.isEmpty && record.node.map(linedNodes.contains) == true) else { continue }
            let zone = LabelWindow(minZoomRank: record.minZoomRank, maxZoomRank: record.maxZoomRank).zone(zL: inputs.zL)
            var iconQuery = inputs.iconQuery(s)
            guard zone != .outside else { continue }
            var style = iconStyles.style(iconQuery, zoom: inputs.styleFloor)
            if style == nil, inputs.stationDotsOnly, !record.lines.isEmpty {
                // PHASE U cross-ref (Keikyu Shinagawa terminus): the exact attribute-set match has no row
                // for some single-line child records at any zoom, which dropped their ordinary dot (and
                // marker) entirely under stationDotsOnly. Borrow the nearest ancestor record's resolved
                // style (same station complex) so the dot draws; iconQuery follows the borrowed row, so
                // the Phase S size freeze resolves from it too. The faithful path still drops nil styles.
                var ancestor = record.parent
                var hops = 0
                while style == nil, let a = ancestor, hops < 8, graph.stations.indices.contains(a) {
                    let aq = inputs.iconQuery(a)
                    if let ast = iconStyles.style(aq, zoom: inputs.styleFloor) { style = ast; iconQuery = aq; break }
                    ancestor = graph.stations[a].parent
                    hops += 1
                }
                if style == nil {
                    // No ancestor row either (JP z15 canonical census: 44 lined nil-style records, 10
                    // parent-rescuable): synthesize the default ordinary-dot style (group 4 art, period
                    // shield/ring, imageScale 1) so the station still draws its dot. recordId −1 = no row;
                    // no Phase S freeze fields exist for it, so its size is constant across zoom.
                    let browse = iconQuery.state == .browse
                    style = StationIconStyle(recordId: -1, iconStyle: 6, sizeModifier: 0,
                                             shieldVariant: iconQuery.period == .dark ? 2 : 0,
                                             ring: iconQuery.period == .dark ? RGBA8(r: 0x03, g: 0x05, b: 0x0b, a: 0xff) : Self.white,
                                             fillOverride: RGBA8(r: 0x12, g: 0x14, b: 0x19, a: 0xff),
                                             fillMode: browse ? 0 : 2, brightness: browse ? 1 : 1.5, imageScale: 1)
                }
            }
            guard let style else { continue }
            let (kind, junction) = nodes[s]
            // stationDotsOnly (all-lines display, MOD): every actual station record draws the same ordinary
            // transitPill dot at every zoom — no MultiPOI operator logos, no capsule/overlay, no icon switching
            // as iconStyle changes with zoom. Evidence for an actual station record: it serves lines, or it is a
            // collapse parent of connected children (fixtures: every decoded station record serves lines, incl.
            // the parent whose iconStyle is 0 below z8). A line-less orphan record draws no art under stationDotsOnly
            // (never a logo), so POI/exit placeholders from other sources cannot flood the display.
            let isStationRecord = !record.lines.isEmpty || kind == .parent
            let ordinaryDot = inputs.stationDotsOnly && isStationRecord
            // PHASE S (stationDotsOnly only, per-attribute): with logos removed, an ordinary dot's SIZE
            // fields (sizeModifier/shieldVariant/imageScale) freeze at this row's own logo threshold−1
            // (first iconStyle-7 zoom minus one), so zooming
            // into the logo level keeps the previous zoom level's dot size — no new size. dotStyle is
            // identical to style when not ordinaryDot, so the faithful path below is untouched.
            var dotStyle = style
            if ordinaryDot, let f = iconStyles.ordinaryDotSizeFields(iconQuery, zoom: inputs.styleFloor) {
                dotStyle.sizeModifier = f.sizeModifier
                dotStyle.shieldVariant = f.shieldVariant
                dotStyle.imageScale = f.imageScale
            }
            var icon: StationIconKind
            if ordinaryDot {
                icon = .transitPill
            } else if inputs.stationDotsOnly {
                icon = .none
            } else {
                icon = style.iconStyle == 6 ? .transitPill : style.iconStyle == 7 ? .multiPOI : .none
            }
            let accepted = Set(record.lines)
            // The node's junctions: Apple's one, or for a MOD-2 parent (switch on) its children's (MOD2-APP).
            let junctions = junction.map { n in
                inputs.separateStations && kind == .parent ? Self.mod2Junctions(parent: s, anchor: n, graph: graph, nodes: nodes) : [n]
            }
            let ends = junctions.map { Self.junctionEnds($0, tiles: tiles) }

            // Mode (ctor / initializeExternalIcon / updateExternalIcon) and the link-pair normal (flagged nodes only).
            // Under ordinaryDot (stationDotsOnly), mode is always .separateDots and neither pairNormal nor maxLinkOffset is used.
            var mode: MarkerMode
            var pairNormal: Vec2f?
            var maxLinkOffset: Float = 0
            if ordinaryDot {
                mode = .separateDots
            } else if let ends {
                maxLinkOffset = Self.maxLinkOffset(ends, tiles: tiles, layout: layout)
                if let junctions, junctions.count > 1 {
                    maxLinkOffset = max(maxLinkOffset, Self.combinedMaxLinkOffset(junctions, tiles: tiles, layout: layout))
                }
                if record.specialFlag {
                    // Indices into `ends`; a pair is formed at one junction only.
                    let inc = ends.indices.filter { ends[$0].incoming }, out = ends.indices.filter { !ends[$0].incoming }
                    pairNormal = Self.pairSearch(incoming: inc, outgoing: out,
                                                 segmentCount: { layout.links[tiles.pieces[ends[$0].piece].link].records.count },
                                                 normal: { a, b in ends[a].node == ends[b].node
                                                     ? normalForLinkPair(ends[a].piece, ends[b].piece, ends[a].node, tiles) : nil },
                                                 endNormal: { Self.endNormal(ends[$0].piece, at: ends[$0].node, tiles: tiles) })
                }
                mode = Self.decideMode(special: record.specialFlag, pairUsable: pairNormal != nil,
                                       maxLinkOffset: maxLinkOffset, previous: previousMode[record.id])
            } else {
                mode = record.specialFlag ? .singleWhite : .separateDots      // TransitOrphanNode: mode byte = rec+0x138
            }
            modes[record.id] = mode

            let atlasKey = StationArtwork.atlasKey(shieldVariant: dotStyle.shieldVariant)
            // Under stationDotsOnly the resolved group may ship no value-0 art (groups 0/1, either shield);
            // use the nearest shipped ordinary-dot group instead of dropping the station's dot (A7 guard below
            // then passes with the effective group, which is also the marker's, so the atlas rect exists).
            // PHASE S: the group is resolved from the frozen fields above, so the fallback picks the same
            // group above the logo threshold as below it (no reintroduced jump).
            let sizeGroup = ordinaryDot
                ? StationArtwork.ordinaryDotSizeGroup(key: atlasKey,
                                                      sizeGroup: StationArtwork.sizeGroup(sizeModifier: dotStyle.sizeModifier),
                                                      contentScale: cs)
                : StationArtwork.sizeGroup(sizeModifier: style.sizeModifier)
            let iconValue = mode.rawValue
            var dots: [StationDot] = []
            var textureSize = SIMD2<Int>(0, 0)
            var radius: Float = 0
            var centerDirection = Vec2f(0, 0), centerPx: Float = 0
            var capsule = (cap: 0, m: 0, h: 0)
            var hasOverlay = false
            var multiPOIIcons: [String] = []

            switch icon {
            case .transitPill:
                // A7: no atlas entry → `initializeExternalIcon` makes no icon → no dot (never hit with shipped data).
                guard let size = StationArtwork.size(key: atlasKey, value: iconValue, sizeGroup: sizeGroup, contentScale: cs)
                else { icon = .none; break }
                textureSize = size
                switch mode {
                case .separateDots:
                    if let ends, let n = junction {
                        dots = Self.createDots(ends, anchor: n, accepted: accepted, graph: graph, tiles: tiles, layout: layout,
                                               contentScale: cs, style: dotStyle, lineColor: inputs.lineColor,
                                               centreOnDrawnLane: ordinaryDot)
                    } else {                                                  // orphan: one dot at the record point
                        let line = record.lines.first
                        dots = [StationDot(slot: 0, line: line, direction: Vec2f(0, 0), extentPx: 0,
                                           color: Self.dotColor(line: line, style: dotStyle, lineColor: inputs.lineColor))]
                    }
                    dots = Self.drawOrder(dots, isSelected: inputs.isSelected)
                    let extents = dots.map(\.extentPx)
                    radius = Self.radiusPx(extentsPx: extents, textureWidthPx: textureSize.x)
                    if let lo = extents.min(), let hi = extents.max() { centerPx = (hi + lo) * 0.5 }
                    centerDirection = dots.first { $0.direction != Vec2f(0, 0) }?.direction ?? Vec2f(0, 0)
                case .singleWhite:                                            // the dot vector resized to 1, white tint
                    dots = [StationDot(slot: 0, line: nil, direction: Vec2f(0, 0), extentPx: 0, color: Self.white)]
                    radius = Self.radiusPx(extentsPx: [0], textureWidthPx: textureSize.x)
                case .elongated:
                    let c = Self.capsule(widthPx: textureSize.x, heightPx: textureSize.y, contentScale: cs,
                                         maxLinkOffset: maxLinkOffset)
                    capsule = (c.cap, c.m, c.h)
                    radius = c.radiusPx
                    hasOverlay = StationArtwork.size(key: atlasKey, value: 3, sizeGroup: sizeGroup, contentScale: cs) != nil
                }
            case .multiPOI:
                // TransitNodeLabelFeature::newIconPart (`0x1cbad5ec4–0x1cbad6890`): resolve each line via
                // attr 50 → attr 49 → attr 37 → TRANSIT-Fallback, deduplicate preserving order, lay out side-by-side.
                var keys: [String] = []
                var seen = Set<String>()
                for l in record.lines {
                    let attrs = graph.lines[l].attributes
                    if let k = StationArtwork.multiPOIKey(attr50: attrs[50], attr49: attrs[49],
                                                          attr37: attrs[37] ?? graph.lines[l].routeType,
                                                          sizeGroup: sizeGroup, contentScale: cs),
                       seen.insert(k).inserted {
                        keys.append(k)
                        if keys.count >= StationArtwork.multiPOIMaxIcons { break }
                    }
                }
                if keys.isEmpty,
                   let k = StationArtwork.multiPOIKey(attr50: record.attributes[50], attr49: record.attributes[49],
                                                      attr37: record.attributes[37], sizeGroup: sizeGroup, contentScale: cs) {
                    keys.append(k)
                }
                guard !keys.isEmpty else { icon = .none; break }
                let gapPx = Int((Double(StationArtwork.multiPOIGapPt) * cs).rounded())
                var totalW = 0, maxH = 0
                for (i, k) in keys.enumerated() {
                    guard let sz = StationArtwork.multiPOIArt(key: k, contentScale: cs)?.size else { continue }
                    if i > 0 { totalW += gapPx }
                    totalW += sz.x
                    maxH = max(maxH, sz.y)
                }
                guard totalW > 0, maxH > 0 else { icon = .none; break }
                multiPOIIcons = keys
                textureSize = SIMD2(totalW, maxH)
                radius = Float(totalW / 2)
            case .none:
                break
            }

            let anchor: Vec2 = junction.map { graph.nodes[$0].mapPoint } ?? record.point
            markers.append(StationMarker(
                station: s, key: "st:\(record.id)", labelKey: !ordinaryDot && carriers.contains(s) ? "sn:\(record.id)" : "st:\(record.id)",
                kind: kind, mode: mode, icon: icon, zone: zone, anchor: anchor, dots: dots, style: dotStyle,
                sizeGroup: sizeGroup, atlasKey: atlasKey, iconValue: iconValue, hasOverlay: hasOverlay,
                textureSizePx: textureSize, radiusPx: radius, centerDirection: centerDirection, centerPx: centerPx,
                pairNormal: pairNormal,
                capPx: capsule.cap, mPx: capsule.m, hPx: capsule.h, maxLinkOffset: maxLinkOffset,
                multiPOIIcons: multiPOIIcons))
        }
        if let only {
            for s in only { previousMode[graph.stations[s].id] = modes[graph.stations[s].id] }
        } else {
            previousMode = modes
        }
        return markers
    }

    // MARK: - Node construction (createNodes, STAT-008 W12)

    /// Per record: node kind and the junction whose pieces carry its dots (own for connected, the nearest connected
    /// child's for a parent, nil for an orphan).
    static func createNodes(graph: RailGraph, tiles: TileNetwork, layout: LayoutResult) -> [(NodeKind, NodeIndex?)] {
        func live(_ n: NodeIndex) -> Bool {
            (tiles.incoming[n] + tiles.outgoing[n]).contains { !layout.links[tiles.pieces[$0].link].records.isEmpty }
        }
        // Pass 1: a junction with ≥ 1 segment and ≥ 1 accepted line.
        let connected: [Bool] = graph.stations.map { r in r.node.map(live) == true && !r.lines.isEmpty }
        var result: [(NodeKind, NodeIndex?)] = graph.stations.indices.map { connected[$0] ? (.connected, graph.stations[$0].node) : (.orphan, nil) }
        // Pass 2: a record without a node collects its connected children, recursing through node-less children;
        // it takes the junction of the child nearest (squared distance of the record points) to its own point.
        for s in graph.stations.indices where !connected[s] {
            if let c = connectedChildren(of: s, graph: graph, connected: { connected[$0] }).first {
                result[s] = (.parent, graph.stations[c].node)
            }
        }
        // Pass 3: every remaining record is an orphan (already set).
        return result
    }

    /// Pass 2's child search: the connected children of `s`, recursing through node-less children, nearest first
    /// (squared distance of the record points to `s`'s point; ties → lower index).
    static func connectedChildren(of s: StationIndex, graph: RailGraph, connected: (StationIndex) -> Bool) -> [StationIndex] {
        var found: [StationIndex] = []
        var visited: Set<StationIndex> = [s]
        var stack = graph.stations[s].children
        while let c = stack.popLast() {
            guard visited.insert(c).inserted else { continue }
            if connected(c) { found.append(c) } else { stack.append(contentsOf: graph.stations[c].children) }
        }
        let p = graph.stations[s].point
        func key(_ c: StationIndex) -> (Double, StationIndex) { (simd_length_squared(graph.stations[c].point - p), c) }
        return found.sorted { key($0) < key($1) }
    }

    // MARK: - MOD-2 parent (not Apple, MOD2-APP)

    /// MOD-2 (not Apple): the junctions a MOD-2 parent's dots and mode are decided on below the hand-off. Apple borrows
    /// the nearest connected child's junction (`anchor`); after a by-line split that junction carries one child's lines
    /// only. A parent marked `mod2`, or with a `mod2` connected child, takes every distinct connected child's junction,
    /// `anchor` first, then by child distance, so the node sees the line set Apple's unsplit node had. Every other
    /// record keeps `[anchor]`.
    static func mod2Junctions(parent s: StationIndex, anchor: NodeIndex, graph: RailGraph,
                              nodes: [(NodeKind, NodeIndex?)]) -> [NodeIndex] {
        let children = connectedChildren(of: s, graph: graph, connected: { nodes[$0].0 == .connected })
        guard graph.stations[s].mod2 || children.contains(where: { graph.stations[$0].mod2 }) else { return [anchor] }
        var out = [anchor]
        for c in children { if let n = graph.stations[c].node, !out.contains(n) { out.append(n) } }
        return out
    }

    /// MOD-2 (not Apple): pt, `link+0x98` of the link Apple's unsplit node would have had: every junction's main link
    /// (C-2) laid side by side, junctions in order, a representative already placed skipped; total and gaps by the slot
    /// accumulator (`ParallelLayout.slotGap`), `total − (fill_first + fill_last)/2`. Computed only; no line moves.
    static func combinedMaxLinkOffset(_ junctions: [NodeIndex], tiles: TileNetwork, layout: LayoutResult) -> Float {
        var styles: [ResolvedLineStyle] = []
        var placed = Set<LineIndex>()
        for n in junctions {
            guard let p = JunctionLayout.mainLink(at: n, tiles: tiles, links: layout.links) else { continue }
            let lay = layout.links[tiles.pieces[p].link]
            for (rep, st) in zip(lay.slots, lay.slotStyles) where placed.insert(rep).inserted { styles.append(st) }
        }
        guard let first = styles.first, let last = styles.last else { return 0 }
        var total = first.fill
        for i in styles.indices.dropFirst() { total += ParallelLayout.slotGap(styles[i - 1], styles[i]) + styles[i].fill }
        return total - (first.fill + last.fill) / 2
    }

    /// One incident piece end of a node's junction set: incoming then outgoing pieces per junction (I-11), junctions in
    /// order. With ≥ 2 junctions (MOD-2) a piece joining two of them is inside the one station and is left out.
    struct JunctionEnd { let node: NodeIndex, piece: PieceIndex, incoming: Bool }
    static func junctionEnds(_ junctions: [NodeIndex], tiles: TileNetwork) -> [JunctionEnd] {
        let set = Set(junctions)
        func inside(_ p: PieceIndex) -> Bool {
            guard set.count > 1, case .junction(let a) = tiles.pieces[p].start, case .junction(let b) = tiles.pieces[p].end
            else { return false }
            return set.contains(a) && set.contains(b)
        }
        return junctions.flatMap { n in
            tiles.incoming[n].filter { !inside($0) }.map { JunctionEnd(node: n, piece: $0, incoming: true) }
                + tiles.outgoing[n].filter { !inside($0) }.map { JunctionEnd(node: n, piece: $0, incoming: false) }
        }
    }

    /// H-15: among records sharing a non-nil `transitId`, only the one with the most `lines` (ties → lowest index) is
    /// offered a `sn:` name; a record without `transitId` always is.
    public static func nameCarriers(graph: RailGraph) -> Set<StationIndex> {
        var best: [String: StationIndex] = [:]
        var carriers = Set<StationIndex>()
        for (s, r) in graph.stations.enumerated() {
            guard let t = r.transitId else { carriers.insert(s); continue }
            if let b = best[t], graph.stations[b].lines.count >= r.lines.count { continue }
            best[t] = s
        }
        carriers.formUnion(best.values)
        return carriers
    }

    // MARK: - Dots (createDots, updateExternalIcon mode 0, renderIcons pass order)

    /// Incoming then outgoing pieces (ascending piece index, I-11); per piece its segments in stored order; a segment of
    /// an accepted line pushes a dot unless its junction slot was already seen. None pushed → one centred dummy dot.
    /// MOD-2 (≥ 2 junctions, `mod2Junctions`): the slot test is per junction, a line already dotted at an earlier
    /// junction is skipped, and a dot of a later junction is measured from that junction (`base`), so it sits on its line.
    static func createDots(_ ends: [JunctionEnd], anchor: NodeIndex, accepted: Set<LineIndex>, graph: RailGraph, tiles: TileNetwork,
                           layout: LayoutResult, contentScale: Double, style: StationIconStyle,
                           lineColor: (LineIndex) -> RGBA8, centreOnDrawnLane: Bool = false) -> [StationDot] {
        var seen = Set<[UInt32]>()                                            // (junction, slot)
        var earlier = Set<LineIndex>(), here = Set<LineIndex>()               // lines met at earlier / this junction
        var dots: [StationDot] = []
        // A shared local approach can claim slot zero before a dedicated
        // Shinkansen platform (Akayu). Give the captured through line first
        // choice of its slot while retaining separate local lanes.
        var ordered = ends
        if centreOnDrawnLane, ends.count > 1, ends.allSatisfy({ $0.node == anchor }),
           accepted.contains(where: { graph.lines[$0].routeType == 101 }) {
            func dedicated(_ end: JunctionEnd) -> Bool {
                graph.links[tiles.pieces[end.piece].link].id.hasPrefix("hsr:")
            }
            ordered = ends.filter(dedicated) + ends.filter { !dedicated($0) }
        }
        for (i, e) in ordered.enumerated() {
            if i > 0, e.node != ordered[i - 1].node { earlier.formUnion(here); here = [] }
            let p = e.piece, table = layout.junctionSlots[e.node] ?? [:]
            let base: Vec2? = e.node == anchor ? nil : graph.nodes[e.node].mapPoint
            // A present line without a slot (zero width) cannot take slot 0 from the real slot-0 line.
            for l in layout.links[tiles.pieces[p].link].records where accepted.contains(l)
                && layout.links[tiles.pieces[p].link].slotIndex[l] != nil {
                let entry = table[SegmentKey(piece: p, line: l)]
                let slot = entry?.slot ?? 0                                   // absent → key 0
                here.insert(l)
                // Both independent links may be slot zero. Deduplicate each
                // lane across incoming/outgoing pieces, retaining both dots.
                let mini = layout.links[tiles.pieces[p].link].miniShinkansenLane
                let identity = mini ? [UInt32(e.node), slot, UInt32(l)] : [UInt32(e.node), slot]
                guard !earlier.contains(l), seen.insert(identity).inserted else { continue }
                var direction = Vec2f(0, 0)
                if let v = entry?.normal, simd_length(v) > 0.01 { direction = -simd_normalize(v) }   // 0x3c23d70a
                // D-10: a hidden-by-merge member's dot sits at extent 0.
                let isHidden = entry?.hidden ?? false
                var offsetPt: Float = entry.map { $0.hidden ? 0 : $0.offset } ?? 0
                // PHASE U (stationDotsOnly ordinary dots only; faithful path untouched): centre the dot on
                // the DRAWN lane at this junction — the representative segment's drawn (collapsed/MOD-3
                // profiled) junction offset along its drawn end normal — instead of the junction-slot entry,
                // whose absent normal (`direction` stays 0), hidden-member zeroing and pre-profile offset
                // each left the dot off its lane. Falls back to the slot entry when no drawn segment exists
                // (hand-built layouts). The hidden flag is kept, so trip resolution still sees merge-hidden.
                if centreOnDrawnLane {
                    let lay = layout.links[tiles.pieces[p].link]
                    if let slotIdx = lay.slotIndex[l], lay.slots.indices.contains(slotIdx) {
                        let seg = SegmentKey(piece: p, line: lay.slots[slotIdx])
                        if let off = layout.offsets[seg] {
                            offsetPt = e.incoming ? off.end : off.start
                            if let endsN = layout.endNormals[seg] {
                                let n: Vec2f
                                switch e.incoming ? endsN.end : endsN.start {
                                case .junction(let v), .tileEdge(let v): n = v
                                case .perpendicular:
                                    n = JunctionLayout.perp(e.incoming ? JunctionLayout.endTangent(tiles.pieces[p])
                                                                       : JunctionLayout.startTangent(tiles.pieces[p]))
                                }
                                // RibbonMesh uses the full end vector. A tile-edge or
                                // mitred normal can be longer than one unit.
                                let length = simd_length(n)
                                if length > 0.01 {
                                    direction = -n / length
                                    offsetPt *= length
                                } else {
                                    offsetPt = 0
                                }
                            }
                        }
                    }
                }
                dots.append(StationDot(slot: slot, line: l, direction: direction, extentPx: Float(contentScale) * offsetPt,
                                       hidden: isHidden, color: dotColor(line: l, style: style, lineColor: lineColor), base: base))
            }
        }
        if dots.isEmpty {
            dots = [StationDot(slot: 0, line: nil, direction: Vec2f(0, 0), extentPx: 0,
                               color: dotColor(line: nil, style: style, lineColor: lineColor))]
        }
        return dots
    }

    /// Primary colour of a mode-0 dot (ch27 §27.9 W11): `0xd4 == 2 ? 0xd3 : the line's resolved fill`.
    static func dotColor(line: LineIndex?, style: StationIconStyle, lineColor: (LineIndex) -> RGBA8) -> RGBA8 {
        if style.fillMode == 2 { return style.fillOverride }
        return line.map(lineColor) ?? defaultDotColor
    }

    /// D-4 (renderIcons, two passes on `dot+0x10 = line+0x58`): dots of unselected lines first, then selected; stable.
    static func drawOrder(_ dots: [StationDot], isSelected: (LineIndex) -> Bool) -> [StationDot] {
        let selected = dots.map { $0.line.map(isSelected) ?? false }
        return dots.indices.filter { !selected[$0] }.map { dots[$0] } + dots.indices.filter { selected[$0] }.map { dots[$0] }
    }

    // MARK: - Pair search and maxLinkOffset (ctor, updateMaxLinkOffset)

    /// STAT-005 W22 + N-2: `a ∈ incoming`, `b ∈ later incoming ∪ outgoing`; a pair with a normal scores
    /// `segments(a) + segments(b)`, kept iff strictly better. When no pair yields a normal the node takes
    /// `fallbackNormal`. The unchanged test then applies to the chosen vector: `|n| < 0.01` or NaN → nil (→ mode 1,
    /// also for a pair that exists), else the unit normal.
    static func pairSearch(incoming: [PieceIndex], outgoing: [PieceIndex], segmentCount: (PieceIndex) -> Int,
                           normal: (PieceIndex, PieceIndex) -> Vec2f?,
                           endNormal: (PieceIndex) -> Vec2f?) -> Vec2f? {
        var best = -1
        var chosen: Vec2f?
        for (i, a) in incoming.enumerated() {
            for b in incoming[(i + 1)...] + outgoing {
                guard let n = normal(a, b) else { continue }
                let score = segmentCount(a) + segmentCount(b)
                if score > best { best = score; chosen = n }
            }
        }
        if chosen == nil {
            chosen = fallbackNormal(incoming: incoming, outgoing: outgoing, segmentCount: segmentCount, endNormal: endNormal)
        }
        guard let n = chosen, simd_length(n) >= 0.01 else { return nil }
        return simd_normalize(n)
    }

    /// N-2 (ctor `0x1cb8c8a88–0x1cb8c8b9c`, I-28): the end normal of the single link with the most segments — the first
    /// strict maximum over incoming then outgoing pieces (I-11 order); nil when no piece is incident or it has no normal.
    static func fallbackNormal(incoming: [PieceIndex], outgoing: [PieceIndex], segmentCount: (PieceIndex) -> Int,
                               endNormal: (PieceIndex) -> Vec2f?) -> Vec2f? {
        var best = -1
        var chosen: PieceIndex?
        for p in incoming + outgoing where segmentCount(p) > best {
            best = segmentCount(p)
            chosen = p
        }
        return chosen.flatMap(endNormal)
    }

    /// `n(t)` of the piece's tangent at `node`, the tangent oriented to run towards the node (as in
    /// `JunctionLayout.normalForLinkPair`); nil when the piece is not attached there.
    static func endNormal(_ p: PieceIndex, at node: NodeIndex, tiles: TileNetwork) -> Vec2f? {
        JunctionLayout.towardNode(p, node, tiles).map(JunctionLayout.perp)
    }

    /// B-5: pt, max of `link+0x98` over every piece at the junction (incoming and outgoing; MOD-2: at its junctions).
    static func maxLinkOffset(_ ends: [JunctionEnd], tiles: TileNetwork, layout: LayoutResult) -> Float {
        ends.map { layout.links[tiles.pieces[$0.piece].link].maxLinkOffset }.max() ?? 0
    }

    // MARK: - Mode, radius, capsule

    /// STAT-005/006: flag clear → 0; no usable pair → 1; initial `mlo ≥ 3.0 ? 2 : 1`; 1 → 2 iff `mlo > 4.0`; 2 → 1 iff `mlo < 2.0`.
    public static func decideMode(special: Bool, pairUsable: Bool, maxLinkOffset: Float, previous: MarkerMode?) -> MarkerMode {
        guard special else { return .separateDots }
        guard pairUsable else { return .singleWhite }
        switch previous {
        case .singleWhite?: return maxLinkOffset > 4.0 ? .elongated : .singleWhite
        case .elongated?: return maxLinkOffset < 2.0 ? .singleWhite : .elongated
        default: return maxLinkOffset >= 3.0 ? .elongated : .singleWhite
        }
    }

    /// px, modes 0/1 (updateRadius, D-4): `(max − min)·0.5 + Float(W / 2)`; no extents → `Float(W / 2)`.
    public static func radiusPx(extentsPx: [Float], textureWidthPx: Int) -> Float {
        let half = Float(textureWidthPx / 2)
        guard let lo = extentsPx.min(), let hi = extentsPx.max() else { return half }
        return (hi - lo) * 0.5 + half
    }

    /// px, mode 2 (W28): `s = Int(cs)`, `cap = (W − s)/2`, `m = Int(Float(cs)·mlo)`, `h = m/2`, radius `cap + h`;
    /// 3-slice columns `{−(cap+h), −h, m − h, m − h + cap}`, rows `{−(H/2), H − H/2}` (all truncating).
    public static func capsule(widthPx W: Int, heightPx H: Int, contentScale: Double, maxLinkOffset: Float)
        -> (cap: Int, m: Int, h: Int, radiusPx: Float, xs: [Int], ys: [Int]) {
        let cap = (W - Int(contentScale)) / 2
        let m = Int(Float(contentScale) * maxLinkOffset)
        let h = m / 2
        return (cap, m, h, Float(cap + h), [-(cap + h), -h, m - h, m - h + cap], [-(H / 2), H - H / 2])
    }

}
