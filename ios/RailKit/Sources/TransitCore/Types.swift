import Foundation
import simd

// Types.swift — every cross-module type of docs/rebuild-spec/CONTRACT.md §2.
// FROZEN after U0 (CONTRACT §6, D-8): a unit that needs a change here stops and asks the coordinator.
// Stored properties and public memberwise inits only, plus the trivial computed values CONTRACT §2 shows
// with their body. Functions, other initialisers and computed values are extensions in the owning unit's file.
// Classes (RailStyleTable, StationIconStyleTable, RailGraph, StationLayout, LabelAnimator, LabelLayout,
// RenderCoordinator; RailMetal's renderer/view) are declared in their owning files because Swift allows
// designated initialisers and stored state only in the class body; their nested public types live here.
// Units (CONTRACT §0.3): pt, px, mp, tu, m, z — stated on every field.

// MARK: - §2.1 Identity, camera, zoom

public typealias Vec2 = SIMD2<Double>
public typealias Vec2f = SIMD2<Float>
public typealias NodeIndex = Int
public typealias LinkIndex = Int
public typealias LineIndex = Int
public typealias StationIndex = Int
public typealias PieceIndex = Int

/// sRGB-encoded bytes.
public struct RGBA8: Hashable, Sendable, Codable {
    public var r: UInt8, g: UInt8, b: UInt8, a: UInt8
    public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8) { self.r = r; self.g = g; self.b = b; self.a = a }
}

/// A tile of one package level (D-21). Ordering (z, y, x).
public struct TileKey: Hashable, Comparable, Sendable {
    public var x: Int32, y: Int32                  // floor(mp / size)
    public var z: UInt8                            // z: tile zoom of the level
    public init(x: Int32, y: Int32, z: UInt8) { self.x = x; self.y = y; self.z = z }
    /// mp = 2^(28 − zoom); the only place this formula exists.
    public static func size(zoom: Int) -> Double { Double(1 << (28 - zoom)) }
    /// mp
    public var size: Double { TileKey.size(zoom: Int(z)) }
    /// mp, north-west corner of the tile.
    public var origin: Vec2 { Vec2(Double(x), Double(y)) * size }
    public static func < (a: TileKey, b: TileKey) -> Bool { (a.z, a.y, a.x) < (b.z, b.y, b.x) }
}

public struct SegmentKey: Hashable, Sendable {
    public var piece: PieceIndex
    public var line: LineIndex
    public init(piece: PieceIndex, line: LineIndex) { self.piece = piece; self.line = line }
}

/// Derived values (viewportPx, styleZoom, centerZoomLevel, tilePerPoint, collapseScale, view, map, visibleMapRect,
/// tileToClip) are extensions in Geometry.swift (U2) — the only place those formulas exist.
public struct CameraState: Equatable, Sendable {
    public var center: Vec2                // mp under the viewport centre
    public var mapPointsPerPoint: Double   // mp / pt
    public var axisX: Vec2                 // unit vector: view-space direction of map +x (view space: origin top-left, y down)
    public var viewportPt: Vec2            // pt
    public var contentScale: Double        // px / pt
    public var styleZoomBias: Double       // z; debug-only extra shift, default 0; the offset is computed, R-36 (U11b)
    public init(center: Vec2, mapPointsPerPoint: Double, axisX: Vec2 = Vec2(1, 0), viewportPt: Vec2,
                contentScale: Double, styleZoomBias: Double = 0) {
        self.center = center; self.mapPointsPerPoint = mapPointsPerPoint; self.axisX = axisX
        self.viewportPt = viewportPt; self.contentScale = contentScale; self.styleZoomBias = styleZoomBias
    }
}

/// FID-002 layout-context fields (+0xc / +0xd / +0x10).
public struct StyleZoom: Equatable, Sendable {
    public var z: Double                   // z: camera.styleZoom
    public init(z: Double) { self.z = z }
    /// z: the integer zoom every style value is read at.
    public var floor: Int { min(Int(z), 23) }
}

// MARK: - §2.2 Geometry helpers (functions in Geometry.swift, U2)

/// Namespace: worldMapPoints, mapPoint, worldUnitsPerMetre, tile(of:) — Geometry.swift (U2).
public enum Geo {}

// MARK: - §2.3 Line style (RailStyleTable.swift, U3)

public enum Period: Int, Sendable, CaseIterable, Codable { case light = 0, dark = 1 }               // attr 65537 (0x10001), EXACT light / dark = window appearance (VectorKit "day" / "night")
public enum ApplicationState: Int, Sendable, Codable { case browse = 0, featureSelection = 4 }     // attr 65550 (0x1000e), EXACT names

public struct LineStyleQuery: Hashable, Sendable {
    public var routeType: Int           // attr 37, GTFS extended route type (A-1)
    public var period: Period
    public var state: ApplicationState
    public var selected: Bool?          // attr 65538; nil in .browse, line == selectedLine in .featureSelection
    public var attr10: Int?             // attr 10 (14 rail, 2 subway); nil → "default" branch only
    public var attr57: Int?             // line attr 57; label conditional only (E-4)
    public var mergeType: UInt8         // attr 0x10015, 0…3 (no shipped record names it → wildcard)
    public var increaseContrast: Bool   // attr 65671: the record's Increase Contrast conditional rows apply (A6, STYL-014)
    public init(routeType: Int, period: Period, state: ApplicationState, selected: Bool?, attr10: Int?, attr57: Int?,
                mergeType: UInt8, increaseContrast: Bool = false) {
        self.routeType = routeType; self.period = period; self.state = state; self.selected = selected
        self.attr10 = attr10; self.attr57 = attr57; self.mergeType = mergeType; self.increaseContrast = increaseContrast
    }
}

public enum RenderPass: UInt8, Sendable { case casing = 1, fill = 2, patterned = 3 }

/// Every field read at the integer zoom (A-2).
public struct ResolvedLineStyle: Equatable, Sendable {
    public var recordId: Int
    public var fill: Float              // pt   0x5e
    public var stroke: Float            // pt   0x61 per side
    public var outer: Float             // pt   = fill + 2·stroke (recomputed, `fmadd` @0x1cb376410)
    public var spacing: Float           // pt   0x108
    public var sortKey: UInt32          // 0x68, snapped at floor
    public var sameSysColor: Bool       // 0x109     \
    public var sysThresh: UInt32        // 0x10b      |  merge quad, snapped at floor (shipping 1/10/1/1)
    public var group: Bool              // 0x10c      |
    public var groupThresh: UInt32      // 0x10d     /
    public var batchLayer: UInt8        // 0x155, default 1 (absent from the export)
    public var visible: Bool            // 0x5b, default true, snapped
    // Colours are LINEAR bytes as the style texel holds them (§20, ColorSpace.swift): trunc(255·v) of the linear value.
    public var fillColor: RGBA8         // 0x5c raw as linear, else the feature RGBA linearised; × fillBrightness 0x114 in linear
    public var casingColor: RGBA8       // 0x5d raw as linear; × strokeBrightness 0x115
    public var accentColor: RGBA8       // 0x97 raw as linear: colour of the pass-3 stripe, default #000000FF
    public var dash: [Float]            // pt, raw 0x12c pattern, empty = solid
    public var dashInset: Float         // pt, 0x146, default 0 (A-5)
    public init(recordId: Int, fill: Float, stroke: Float, outer: Float, spacing: Float, sortKey: UInt32,
                sameSysColor: Bool, sysThresh: UInt32, group: Bool, groupThresh: UInt32, batchLayer: UInt8,
                visible: Bool, fillColor: RGBA8, casingColor: RGBA8, accentColor: RGBA8, dash: [Float],
                dashInset: Float) {
        self.recordId = recordId; self.fill = fill; self.stroke = stroke; self.outer = outer; self.spacing = spacing
        self.sortKey = sortKey; self.sameSysColor = sameSysColor; self.sysThresh = sysThresh; self.group = group
        self.groupThresh = groupThresh; self.batchLayer = batchLayer; self.visible = visible; self.fillColor = fillColor
        self.casingColor = casingColor; self.accentColor = accentColor; self.dash = dash
        self.dashInset = dashInset
    }
    public var mergeVisible: Bool { fill > 0 && outer > 0 }
    /// pt: stripe width of the pass-3 overlay (A-5).
    public var patternWidth: Float { max(fill - dashInset, 0) }
    public func drawKey(_ pass: RenderPass) -> UInt64 { UInt64(sortKey) << 2 | UInt64(pass.rawValue) }
}

/// Line-label keys of a line's style record (E-1, E-4, E-5); `RailStyleTable.labelStyle`.
public struct LineLabelStyle: Equatable, Sendable {
    public var nameMinZoom: Int         // z, 0x78
    public var shieldMinZoom: Int       // z, 0x79
    public var shields: Bool            // 0x80 after the attr-57 conditional
    public var nameShieldGap: Float     // pt, 0xe4
    public var shieldGap: Float         // pt, 0xe3
    public var spacing: Float           // pt, 0x7a; 250 when unset
    public init(nameMinZoom: Int, shieldMinZoom: Int, shields: Bool, nameShieldGap: Float, shieldGap: Float, spacing: Float) {
        self.nameMinZoom = nameMinZoom; self.shieldMinZoom = shieldMinZoom; self.shields = shields
        self.nameShieldGap = nameShieldGap; self.shieldGap = shieldGap; self.spacing = spacing
    }
}

// MARK: - §2.4 Station icon style (StationIconStyle.swift, U3)

public struct StationIconQuery: Hashable, Sendable {
    public var attributes: [Int: Int]    // node style attributes, key → value (D-2)
    public var period: Period
    public var state: ApplicationState
    public var selected: Bool?           // attr 65538; nil in .browse
    public init(attributes: [Int: Int], period: Period, state: ApplicationState, selected: Bool?) {
        self.attributes = attributes; self.period = period; self.state = state; self.selected = selected
    }
}

/// Values at one integer zoom, all snapped (colour reads use intZoom).
public struct StationIconStyle: Equatable, Sendable {
    public var recordId: Int
    public var iconStyle: UInt8          // 0xaa: 6 TransitPill, 7 MultiPOI, 0 Basic …
    public var sizeModifier: UInt8       // 0xbd
    public var shieldVariant: UInt8      // 0x113: 0 → atlas key 0x10016, 2 → 0x1004a
    public var ring: RGBA8               // 0xac  (secondary colour)
    public var fillOverride: RGBA8       // 0xd3
    public var fillMode: UInt8           // 0xd4: 2 ⇒ primary = fillOverride, else per-dot line colour
    public var brightness: Float         // 0x112
    public var imageScale: Float         // 0x1db LabelImageScale: quad scale of modes 0/1 (icon+0x14, R-43 A1); Retina Z14 0.8984375
    public init(recordId: Int, iconStyle: UInt8, sizeModifier: UInt8, shieldVariant: UInt8, ring: RGBA8,
                fillOverride: RGBA8, fillMode: UInt8, brightness: Float, imageScale: Float = 1) {
        self.recordId = recordId; self.iconStyle = iconStyle; self.sizeModifier = sizeModifier
        self.shieldVariant = shieldVariant; self.ring = ring; self.fillOverride = fillOverride
        self.fillMode = fillMode; self.brightness = brightness; self.imageScale = imageScale
    }
}

/// Namespace: sizeGroup, atlasKey, art, size, multiPOI, anchor — StationIconStyle.swift (U3, R-43).
public enum StationArtwork {}

// MARK: - §2.5 Graph (RailGraph.swift, U2)

public struct GraphLine: Sendable {
    public var id: String, name: String, nameEn: String
    public var badge: String?            // shield text; nil when Apple's links never select the line (P-10)
    public var system: Int               // index into package `systems` = tile system record (attr-49 id, validated D6)
    public var rgba: RGBA8               // tile RGBA (feature colour; pass-1 key via MergeGrouping.colorKey)
    public var group53: Int32            // style attribute 53, −1 when absent
    public var attr10: Int?              // style attribute 10 → LineStyleQuery.attr10
    public var attr57: Int?              // style attribute 57 → LineStyleQuery.attr57
    public var routeType: Int            // attr 37; 100 when the line has no decoded attributes (H-5)
    public var minZoom: Float            // z: native minZoom, else 7 (H-7); gate inside a level (I-25)
    public var attributes: [Int: Int]    // the line's style attributes verbatim (5 = 1, 10, 37, 49, 53, 54, 57, 58, 1000): text-style key
    /// MOD-1 (not Apple): the line's N02 name per language ("ja", "en", "zh-Hans", "zh-Hant"; package `x.names`, only
    /// the languages that have one). Empty when the package carries none.
    public var names: [String: String] = [:]
    /// L1 (not Apple): the line is a service record (express / train name, bare operator), never named in label text.
    public var isService: Bool = false
    public init(id: String, name: String, nameEn: String, badge: String?, system: Int, rgba: RGBA8, group53: Int32,
                attr10: Int?, attr57: Int?, routeType: Int, minZoom: Float, attributeSource: String = "",
                attributes: [Int: Int] = [:], names: [String: String] = [:], isService: Bool = false) {
        let _ = attributeSource
        self.id = id; self.name = name; self.nameEn = nameEn; self.badge = badge; self.system = system; self.rgba = rgba
        self.group53 = group53; self.attr10 = attr10; self.attr57 = attr57; self.routeType = routeType; self.minZoom = minZoom
        self.attributes = attributes; self.names = names; self.isService = isService
    }
}

/// Junction.
public struct GraphNode: Sendable {
    public var id: String                // first of the level node's ids
    public var mapPoint: Vec2            // mp
    public var incoming: [LinkIndex]     // links whose `to` is this node   (TransitJunction::addLink, self-loops in neither)
    public var outgoing: [LinkIndex]     // links whose `from` is this node
    public init(id: String, mapPoint: Vec2, incoming: [LinkIndex] = [], outgoing: [LinkIndex] = []) {
        self.id = id; self.mapPoint = mapPoint; self.incoming = incoming; self.outgoing = outgoing
    }
}

public struct GraphLink: Sendable {
    public var id: String
    public var from: NodeIndex, to: NodeIndex
    public var mapPoints: [Vec2]         // mp, the level's polyline: clipped, decimated and on the level grid (Z-4)
    public var relations: [LineIndex]    // STORED ORDER = TransitLink+0x50 = lateral slot order. Never re-sorted at runtime.
    /// L1 (not Apple): the link's lines in Apple's stored order (captured links, pairwise majority; [] = none). Only the
    /// name of a label run reads it: the first rail line of the run's merge group in this order.
    public var appleOrder: [LineIndex]
    public init(id: String, from: NodeIndex, to: NodeIndex, mapPoints: [Vec2], relations: [LineIndex], appleOrder: [LineIndex] = []) {
        self.id = id; self.from = from; self.to = to; self.mapPoints = mapPoints; self.relations = relations
        self.appleOrder = appleOrder
    }
}

/// One Apple node record = one station label = one dot carrier.
public struct StationRecord: Sendable {
    public var id: String                // stable app id (selection, label key "st:<id>")
    public var transitId: String?        // decoded node id; nil when unmatched
    public var name: String, nameEn: String
    public var point: Vec2               // mp (rec+0x58)
    public var node: NodeIndex?          // junction in this level; nil for a collapse parent, a junction-less record, or when the level has no link there
    public var lines: [LineIndex]        // accepted (stopping) lines
    public var parent: StationIndex?     // collapse target (rec+0x100)
    public var children: [StationIndex]
    public var attributes: [Int: Int]    // node style attributes → StationIconQuery.attributes
    public var minZoomRank: Float        // z: rec+0x44
    public var maxZoomRank: Float        // z: rec+0xa4; 0 = none (engine 254)
    public var specialFlag: Bool         // rec+0x138
    public var labelSuppressed: Bool     // rec+0x13a (rec+0x139 "not home tile" is always false: one record per station)
    /// R-41 placement list per tile zoom: map-fixed directions, entry 0 the default, the rest the alternates in order
    /// (package `labelPlacements.levels`); a tile zoom without a list is absent (→ style-mask path, `StationLabelSides`).
    public var labelPlacements: [Int: [LabelAnchor]]
    /// False for a complex child node without a list in any tile: Maps draws no label of its own for it (R-41 §2.2).
    public var ownLabel: Bool
    /// MOD-2 (not Apple): the record keeps a physically separate station that Apple shows as one node (package
    /// `x.mod2`). Read only by the MOD-2 parent rule in `StationLayout` (MOD2-APP).
    public var mod2: Bool
    public init(id: String, transitId: String?, name: String, nameEn: String, point: Vec2, node: NodeIndex?,
                lines: [LineIndex], parent: StationIndex?, children: [StationIndex], attributes: [Int: Int],
                minZoomRank: Float, maxZoomRank: Float, specialFlag: Bool, labelSuppressed: Bool, rankSource: String = "",
                labelPlacements: [Int: [LabelAnchor]] = [:], ownLabel: Bool = true, mod2: Bool = false) {
        let _ = rankSource
        self.id = id; self.transitId = transitId; self.name = name; self.nameEn = nameEn; self.point = point
        self.node = node; self.lines = lines
        self.parent = parent; self.children = children; self.attributes = attributes; self.minZoomRank = minZoomRank
        self.maxZoomRank = maxZoomRank; self.specialFlag = specialFlag; self.labelSuppressed = labelSuppressed
        self.labelPlacements = labelPlacements; self.ownLabel = ownLabel; self.mod2 = mod2
    }
}

// MARK: - §2.6 Tile network (TileNetwork.swift, U2)

public enum PieceEnd: Equatable, Sendable {
    case junction(NodeIndex)
    case tileEdge(UInt8)                 // 0 x-min (west), 1 y-min (north), 2 x-max, 3 y-max   — type-2 terminus
}

public struct OffsetBreakpoints: Equatable, Sendable {
    public var p0: Float, p1: Float, p2: Float, p3: Float     // tu (tile units of the level's tile), piece-local centreline distance (TransitLink+0xd8…+0xe4)
    public init(p0: Float, p1: Float, p2: Float, p3: Float) { self.p0 = p0; self.p1 = p1; self.p2 = p2; self.p3 = p3 }
    public static let unset = OffsetBreakpoints(p0: -.greatestFiniteMagnitude, p1: -.greatestFiniteMagnitude,
                                                p2: .greatestFiniteMagnitude, p3: .greatestFiniteMagnitude)
}

/// The analogue of one tile-local TransitLink with one section.
public struct LinkPiece: Sendable {
    public var link: LinkIndex
    public var tile: TileKey
    public var points: [Vec2f]           // tu (tile units of the level's tile), tile-local, in link direction, cleaned
    public var length: Float             // tu (TransitLink+0xe8)
    public var start: PieceEnd, end: PieceEnd
    public var sharedRun: SIMD2<Float>   // tu at start / end (TransitLink+0xec / +0xf0); 0 at a tile edge
    public var breakpoints: OffsetBreakpoints
    public init(link: LinkIndex, tile: TileKey, points: [Vec2f], length: Float, start: PieceEnd, end: PieceEnd,
                sharedRun: SIMD2<Float>, breakpoints: OffsetBreakpoints) {
        self.link = link; self.tile = tile; self.points = points; self.length = length; self.start = start
        self.end = end; self.sharedRun = sharedRun; self.breakpoints = breakpoints
    }
}

/// `init(graph:)`, `clip`, `sharedRun`, `linkBreakpoints` — TileNetwork.swift (U2).
public struct TileNetwork: Sendable {
    public var pieces: [LinkPiece]
    public var piecesOfLink: [[PieceIndex]]                 // in link direction
    public var incoming: [[PieceIndex]]                     // per node: pieces ending at it, ascending piece index
    public var outgoing: [[PieceIndex]]                     // per node: pieces starting at it
    public var piecesInTile: [TileKey: [PieceIndex]]
    public init(pieces: [LinkPiece], piecesOfLink: [[PieceIndex]], incoming: [[PieceIndex]], outgoing: [[PieceIndex]],
                piecesInTile: [TileKey: [PieceIndex]]) {
        self.pieces = pieces; self.piecesOfLink = piecesOfLink; self.incoming = incoming; self.outgoing = outgoing
        self.piecesInTile = piecesInTile
    }
}

// MARK: - §2.7 Merge and layout (RailMerge.swift, JunctionLayout.swift, U6)

public struct MergeDisableMask: OptionSet, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let sameSysColor = MergeDisableMask(rawValue: 1), sysThresh = MergeDisableMask(rawValue: 2),
                      group = MergeDisableMask(rawValue: 4)
}

public struct MergeLineInputs: Sendable {
    public var system: Int                         // tile system record
    public var rgba: RGBA8                         // MergeGrouping.colorKey(tile RGBA)
    public var group53: Int32
    public var selected: Bool
    public var visible: Bool                       // present ∧ style(line, 0).mergeVisible
    public var sameSysColor: Bool                  // from style(line, 0)
    public var sysThresh: UInt32
    public var group: Bool
    public var groupThresh: UInt32
    public var isShinkansen: Bool
    public var separateLane: Bool              // Phase V: never merged by any pass (own slot); default false = Apple passes unchanged
    public init(system: Int, rgba: RGBA8, group53: Int32, selected: Bool, visible: Bool, sameSysColor: Bool,
                sysThresh: UInt32, group: Bool, groupThresh: UInt32, separateLane: Bool = false, isShinkansen: Bool = false) {
        self.system = system; self.rgba = rgba; self.group53 = group53; self.selected = selected; self.visible = visible
        self.sameSysColor = sameSysColor; self.sysThresh = sysThresh; self.group = group; self.groupThresh = groupThresh
        self.isShinkansen = isShinkansen
        self.separateLane = separateLane
    }
}

public struct SegmentMergeState: Equatable, Sendable {
    public var mergeType: UInt8                    // 0 none, 1 SameSys+Color, 2 SysThresh, 3 Group   (segment+0x34)
    public var hidden: Bool                        // segment+0x37
    public var representative: LineIndex?          // final drawn line of its slot; nil when not visible
    public init(mergeType: UInt8, hidden: Bool, representative: LineIndex?) {
        self.mergeType = mergeType; self.hidden = hidden; self.representative = representative
    }
}

/// Namespace: compute(order:inputs:disable:) — RailMerge.swift (U6).
public enum MergeGrouping {}

/// Per graph link, shared by all its pieces.
public struct LinkLayout: Sendable {
    public var miniShinkansenLane = false
    public var records: [LineIndex]                // present lines in stored relation order
    public var merge: LineMap<SegmentMergeState>
    public var slots: [LineIndex]                  // drawn lines in slot order (= TransitLink+0x68)
    public var slotStyles: [ResolvedLineStyle]     // per slot: style(representative, its mergeType) — sizes the slot AND the style pixel
    public var slotIndex: LineMap<Int>         // segment+0x28 for every visible record incl. hidden members
    public var slotOffset: LineMap<Float>      // pt, centre − total/2 (TransitLink+0x88); hidden members = their slot's value
    public var totalWidth: Float                   // pt
    public var maxLinkOffset: Float                // pt (TransitLink+0x98) = total − (fill_first + fill_last)/2
    public init(records: [LineIndex], merge: LineMap<SegmentMergeState>, slots: [LineIndex],
                slotStyles: [ResolvedLineStyle], slotIndex: LineMap<Int>, slotOffset: LineMap<Float>,
                totalWidth: Float, maxLinkOffset: Float) {
        self.records = records; self.merge = merge; self.slots = slots; self.slotStyles = slotStyles
        self.slotIndex = slotIndex; self.slotOffset = slotOffset; self.totalWidth = totalWidth
        self.maxLinkOffset = maxLinkOffset
    }
}

public struct SegmentOffsets: Equatable, Sendable {
    public var start: Float, middle: Float, end: Float   // pt, after collapse → style-pixel channels G, A, B
    public var junctionStart: Float, junctionEnd: Float  // pt, before collapse (station dots read these)
    public var collapsed: Bool
    /// MOD-3 (not Apple, docs/rebuild-spec/MOD-3-SMOOTH-CORRIDOR-JOINS.md): the lane offset along the piece; `start`,
    /// `middle`, `end` then encode it for the vertex stage. nil = exactly Apple (GEOM-014 / GEOM-015).
    public var profile: LaneProfile?
    public init(start: Float, middle: Float, end: Float, junctionStart: Float, junctionEnd: Float, collapsed: Bool,
                profile: LaneProfile? = nil) {
        self.start = start; self.middle = middle; self.end = end; self.junctionStart = junctionStart
        self.junctionEnd = junctionEnd; self.collapsed = collapsed; self.profile = profile
    }
}

/// MOD-3 lane profile of one segment: offset `v[i]` (pt) at piece-local distance `d[i]` (tu of the level's tile,
/// ascending, `d.first == 0`, `d.last == length`), linear in between (every sample is a mesh vertex). `turn` is the index
/// of the sample encoded as `middle`: samples `0…turn` run start → middle (mix factor 0…1), `turn…` middle → end (1…2).
public struct LaneProfile: Equatable, Sendable {
    public var d: [Float], v: [Float]
    public var turn: Int
    public init(d: [Float], v: [Float], turn: Int) { self.d = d; self.v = v; self.turn = turn }

    /// Offset at distance `t` (clamped to the piece).
    public func value(at t: Float) -> Float {
        guard let last = d.indices.last else { return 0 }
        if t <= d[0] { return v[0] }
        if t >= d[last] { return v[last] }
        var lo = 0, hi = last
        while hi - lo > 1 { let m = (lo + hi) / 2; if d[m] <= t { lo = m } else { hi = m } }
        let w = d[hi] - d[lo]
        return w > 0 ? v[lo] + (v[hi] - v[lo]) * ((t - d[lo]) / w) : v[hi]
    }
}

/// MOD-3 inputs of one layout (`JunctionLayout.compute(…, smoothJoins:)`); nil there = exactly Apple.
public struct SmoothJoins: Equatable, Sendable {
    /// tu per pt of the layout camera for the slice's tile zoom (`CameraState.tilePerPoint(zoom:)`).
    public var tilePerPoint: Float
    /// Shortest eased ramp on screen, pt.
    public var minRampPt: Float
    /// Ramp length per pt of lane offset change: ℓ ≥ 1.5·|Δ| / tan(maxSlope), the smoothstep peak slope.
    public var rampPerOffsetPt: Float
    /// Longest lane change, pt, and in tile units (a ramp may run across several pieces; it never reaches further than
    /// `maxRampTu` from its node, which is within the tile context the packer writes, `TilePackWriter.contextRadius`).
    public var maxRampPt: Float
    public var maxRampTu: Float
    public init(tilePerPoint: Float, minRampPt: Float = SmoothJoins.defaultMinRampPt,
                rampPerOffsetPt: Float = SmoothJoins.defaultRampPerOffsetPt,
                maxRampPt: Float = SmoothJoins.defaultMaxRampPt, maxRampTu: Float = SmoothJoins.defaultMaxRampTu) {
        self.tilePerPoint = tilePerPoint; self.minRampPt = minRampPt; self.rampPerOffsetPt = rampPerOffsetPt
        self.maxRampPt = maxRampPt; self.maxRampTu = maxRampTu
    }
    public static let defaultMaxRampPt: Float = 48
    /// 0.09 tu ≥ 48 pt at the coarsest scale a level is drawn at (tu/pt = 2^L / (256·2^Z256) < 1/(256·2^0.995), Z-12).
    public static let defaultMaxRampTu: Float = 0.09
    /// Peak slope of one eased lane change, degrees (Apple's own ramp at z15 2× is ≈ 6–7°: 2–3 pt over 25.9 pt); 6° leaves
    /// room for overlapping changes (two events within one ramp length) under the 8° test bound.
    public static let maxSlopeDegrees: Float = 6
    public static let defaultRampPerOffsetPt: Float = 1.5 / tan(maxSlopeDegrees * .pi / 180)   // ≈ 12.2
    public static let defaultMinRampPt: Float = 8
}

/// Map/tile space (y south), unit unless stated.
public enum EndNormal: Equatable, Sendable {
    case perpendicular                             // isolated end: the segment's own normal
    case junction(Vec2f)                           // normalForLineSegment, unscaled, already oriented to the piece's +n side
    case tileEdge(Vec2f)                           // edge vector × (1/d) when d > 0 ∧ 1/d < 4 (else .perpendicular)
}

/// junction+0xa8 entry.
public struct JunctionSlot: Equatable, Sendable {
    public var slot: UInt32                        // slot index on the junction's main link, or the segment's own (C-2)
    public var offset: Float                       // pt, pre-collapse
    public var hidden: Bool
    public var normal: Vec2f?                      // normalForLineSegment(segment) (nil = none), same orientation as EndNormal.junction
    public init(slot: UInt32, offset: Float, hidden: Bool, normal: Vec2f?) {
        self.slot = slot; self.offset = offset; self.hidden = hidden; self.normal = normal
    }
}

public struct LayoutResult: Sendable {
    public var links: [LinkLayout]                                            // by LinkIndex
    public var offsets: SegmentTable<SegmentOffsets>                          // every visible record on every piece, incl. hidden members
    public var endNormals: SegmentTable<(start: EndNormal, end: EndNormal)>   // drawn segments only
    public var junctionSlots: IndexMap<SmallMap<SegmentKey, JunctionSlot>>   // by NodeIndex
    public var collapsedPieces: Set<PieceIndex>
    public init(links: [LinkLayout], offsets: SegmentTable<SegmentOffsets>,
                endNormals: SegmentTable<(start: EndNormal, end: EndNormal)>,
                junctionSlots: IndexMap<SmallMap<SegmentKey, JunctionSlot>>, collapsedPieces: Set<PieceIndex>) {
        self.links = links; self.offsets = offsets; self.endNormals = endNormals; self.junctionSlots = junctionSlots
        self.collapsedPieces = collapsedPieces
    }
}

/// Namespace: layout(records:merge:style:) — JunctionLayout.swift (U6).
public enum ParallelLayout {}
/// Namespace: compute(graph:tiles:present:style:mergeInputs:disable:collapseScale:), normalForLinkPair — JunctionLayout.swift (U6).
public enum JunctionLayout {}

// MARK: - §2.8 Mesh (U7), style texture and procedural textures (U4)

/// 40 bytes = Apple DefaultVbo (stride 0x28, offsets 0/4/8/0x10/0x18/0x1c/0x20).
public struct RibbonVertex: Equatable, Sendable {
    public var position: SIMD2<UInt16>  // unorm over widened range [−1, 2] tu: UInt16((clamp(p, −1, 2)+1)·21845); decode = code/65535·3−1 (RibbonMesh.encodePosition; headroom for GCJ-shifted tile-locals)
    public var normal: SIMD2<Int16>     // snorm: Int16(n·8191.875 − 0.5) → shader receives n/4 (|n| ≤ 4)
    public var texCoord: SIMD2<Int16>   // snorm: Int16(t·32767.5 − 0.5); body (0, ∓1); caps (1, ∓1) are never emitted (GEOM-003)
    var _pad0: UInt32 = 0
    public var styleCoord: Vec2f        // (0.25, (row + 0.5)/rowCount)
    public var mixFactor: Float         // writeVertex f ∈ [−2, 2]
    public var distance: Float          // tu, piece-local centreline distance (base distance 0)
    public var elevation: Float         // 0
    var _pad1: UInt32 = 0
    public init(position: SIMD2<UInt16>, normal: SIMD2<Int16>, texCoord: SIMD2<Int16>, styleCoord: Vec2f,
                mixFactor: Float, distance: Float, elevation: Float = 0) {
        self.position = position; self.normal = normal; self.texCoord = texCoord; self.styleCoord = styleCoord
        self.mixFactor = mixFactor; self.distance = distance; self.elevation = elevation
    }
}

/// One RibbonBatch of a TransitSublayerBatch.
public struct RibbonBatch: Sendable {
    public var layer: UInt8             // 0x155 selector (0 with shipping data)
    public var sortKey: UInt32          // style(drawn line, mergeType 0).sortKey
    public var patterned: Bool          // pass-3 overlay batch of one dashed line; its segments are also in a solid batch
    public var line: LineIndex?         // non-nil exactly for a patterned batch
    public var segments: [SegmentKey]   // insertion order: pieces ascending, then slot order
    public var indexRange: Range<Int>   // into TileMesh.indices
    public init(layer: UInt8, sortKey: UInt32, patterned: Bool, line: LineIndex?, segments: [SegmentKey],
                indexRange: Range<Int>) {
        self.layer = layer; self.sortKey = sortKey; self.patterned = patterned; self.line = line; self.segments = segments
        self.indexRange = indexRange
    }
}

/// Uniform of one pass-3 item (A-5).
public struct PatternStyle: Equatable, Sendable {
    public var color: RGBA8             // 0x97
    public var halfWidth: Float         // pt: patternWidth/2, not inflated, not quantised
    public var dash: [Float]            // pt, raw pattern
    public init(color: RGBA8, halfWidth: Float, dash: [Float]) { self.color = color; self.halfWidth = halfWidth; self.dash = dash }
}

public struct TileMesh: Sendable {
    public var tile: TileKey
    public var meshKey: UInt64          // hash of everything the buffers depend on (CONTRACT §2.8 rules)
    public var vertices: [RibbonVertex]
    public var indices: [UInt16]        // sections never exceed 65 535 vertices (GEOM-008)
    public var sections: [(baseVertex: Int, indexRange: Range<Int>)]
    public var batches: [RibbonBatch]   // ordered (layer, sortKey, patterned)
    public var rowOf: SegmentTable<Int> // style-texture row
    public init(tile: TileKey, meshKey: UInt64, vertices: [RibbonVertex], indices: [UInt16],
                sections: [(baseVertex: Int, indexRange: Range<Int>)], batches: [RibbonBatch], rowOf: SegmentTable<Int>) {
        self.tile = tile; self.meshKey = meshKey; self.vertices = vertices; self.indices = indices
        self.sections = sections; self.batches = batches; self.rowOf = rowOf
    }
}

/// Namespace: mixFactor, bendPieces, onePieceMiterScale, splitDistances, build, meshKey — RibbonMesh.swift (U7).
public enum RibbonMesh {}

public struct StylePixel: Equatable, Sendable {
    public var halfWidth: Float                 // pt: fill·0.5 (fill texture) or outer·0.5 (casing texture)
    public var start: Float, end: Float, middle: Float   // pt, after collapse
    public var color: RGBA8
    public init(halfWidth: Float, start: Float, end: Float, middle: Float, color: RGBA8) {
        self.halfWidth = halfWidth; self.start = start; self.end = end; self.middle = middle; self.color = color
    }
}

/// `decoded(row:)`, `build(_:)` — StyleTexture.swift (U4).
public struct TileStyleTexture: Sendable {
    public var pixels: [StylePixel]             // row order = TileMesh.rowOf
    public var hwMin: Float, hwExt: Float, offMin: Float, offExt: Float   // pt
    public var bytes: [UInt8]                   // width 2 × height rows, RGBA8: texel 0 = (R hw, G start, B end, A middle), texel 1 = colour
    public var halfWidthRange: Vec2f            // pt: (hwMin, hwMin + hwExt) × 2.5
    public var normalOffsetRange: Vec2f         // pt: (offMin, offMin + offExt), never scaled
    public init(pixels: [StylePixel], hwMin: Float, hwExt: Float, offMin: Float, offExt: Float, bytes: [UInt8],
                halfWidthRange: Vec2f, normalOffsetRange: Vec2f) {
        self.pixels = pixels; self.hwMin = hwMin; self.hwExt = hwExt; self.offMin = offMin; self.offExt = offExt
        self.bytes = bytes; self.halfWidthRange = halfWidthRange; self.normalOffsetRange = normalOffsetRange
    }
}

/// Namespace: CPU mirror of transitLine_vertex (position, centre) — RibbonMesh.swift (U7).
public enum RibbonVertexStage {}
/// Namespace: isoAlphaAtlas, dashTexture, dashDistanceMultiplier — ProceduralTextures.swift (U4).
public enum ProceduralTextures {}

// MARK: - §2.9 Stations (U8)

public enum LabelZone: UInt8, Sendable { case inside, band, outside }

/// Label::layoutForStaging gate, EXACT. `init(minZoomRank:maxZoomRank:)`, `zone(zL:)` — StationLayout.swift (U8).
public struct LabelWindow: Equatable, Sendable {
    public var minZ: Float                 // z: max(0, q(minZoomRank))   (I-10); q(x) = (x·10).rounded()·0.1
    public var maxZ: Float                 // z: maxZoomRank == 0 ? 254 : q(maxZoomRank)
    public init(minZ: Float, maxZ: Float) { self.minZ = minZ; self.maxZ = maxZ }
}

public enum NodeKind: UInt8, Sendable { case connected = 0, parent = 1, orphan = 2 }
public enum MarkerMode: UInt8, Sendable { case separateDots = 0, singleWhite = 1, elongated = 2 }
public enum StationIconKind: UInt8, Sendable { case transitPill, multiPOI, none }   // 0xaa == 6 / == 7 / other

public struct StationDot: Equatable, Sendable {
    public var slot: UInt32
    public var line: LineIndex?
    public var direction: Vec2f           // map space: n̂ = −normalize(JunctionSlot.normal) when |normal| > 0.01, else (0,0)
    public var extentPx: Float            // px: contentScale·offset(pt); 0 when the segment is nil or hidden-by-merge
    public var hidden: Bool               // D-10: true iff the accepted line's segment is a merge-hidden non-representative member
    public var color: RGBA8               // primary: fillMode == 2 ? fillOverride : line fillColor; mode 1 → #FFFFFF; no segment → #363636FF (N-1)
    /// mp: the junction the dot's extent is measured from; nil = the marker anchor (always nil except for a MOD-2
    /// parent's dots from its other children's junctions, MOD2-APP).
    public var base: Vec2?
    public init(slot: UInt32, line: LineIndex?, direction: Vec2f, extentPx: Float, hidden: Bool = false, color: RGBA8, base: Vec2? = nil) {
        self.slot = slot; self.line = line; self.direction = direction; self.extentPx = extentPx; self.hidden = hidden
        self.color = color; self.base = base
    }
}

public struct StationMarker: Sendable {
    public var station: StationIndex
    public var key: String                // "st:<record id>"
    public var labelKey: String           // Ordinary dots use their own key. Captioned icons use the name key (D-11).
    public var kind: NodeKind
    public var mode: MarkerMode
    public var icon: StationIconKind
    public var zone: LabelZone            // inside or band (F-3)
    public var anchor: Vec2               // mp: own junction / nearest child's junction / record point
    public var dots: [StationDot]         // draw order: unselected lines first (D-4)
    public var style: StationIconStyle
    public var sizeGroup: Int
    public var atlasKey: UInt32
    public var iconValue: UInt8
    public var hasOverlay: Bool           // mode 2 ∧ StationArtwork.size(key, 3, group) != nil
    public var textureSizePx: SIMD2<Int>  // px
    public var radiusPx: Float            // px: modes 0/1: (max − min)/2 + Float(W/2); mode 2: cap + h
    public var centerDirection: Vec2f     // map space; icon centre = anchor + centerDirection·(max + min)/2  (mode 0)
    public var centerPx: Float            // px
    public var pairNormal: Vec2f?         // map space, modes 1/2: link-pair normal, or the end normal of the link with the most segments (N-2)
    public var capPx: Int, mPx: Int, hPx: Int   // px; mode 2: cap = (W − Int(cs))/2, m = Int(Float(cs)·maxLinkOffset), h = m/2
    public var maxLinkOffset: Float       // pt
    /// Resolved MultiPOI artwork keys (`k50/<v>/<sg>`, `k49/<v>/<sg>`, `k37/<v>/<sg>`, `TRANSIT-Fallback/<sg>`) in
    /// deduplicated display order for `icon == .multiPOI` (`TransitNodeLabelFeature::newIconPart`, R-43 / S3-B).
    public var multiPOIIcons: [String]
    public init(station: StationIndex, key: String, labelKey: String, kind: NodeKind, mode: MarkerMode,
                icon: StationIconKind, zone: LabelZone, anchor: Vec2,
                dots: [StationDot], style: StationIconStyle, sizeGroup: Int, atlasKey: UInt32, iconValue: UInt8,
                hasOverlay: Bool, textureSizePx: SIMD2<Int>, radiusPx: Float, centerDirection: Vec2f, centerPx: Float,
                pairNormal: Vec2f?, capPx: Int, mPx: Int, hPx: Int, maxLinkOffset: Float,
                multiPOIIcons: [String] = []) {
        self.station = station; self.key = key; self.labelKey = labelKey; self.kind = kind; self.mode = mode
        self.icon = icon; self.zone = zone; self.anchor = anchor
        self.dots = dots; self.style = style; self.sizeGroup = sizeGroup; self.atlasKey = atlasKey; self.iconValue = iconValue
        self.hasOverlay = hasOverlay; self.textureSizePx = textureSizePx; self.radiusPx = radiusPx
        self.centerDirection = centerDirection; self.centerPx = centerPx; self.pairNormal = pairNormal
        self.capPx = capPx; self.mPx = mPx; self.hPx = hPx; self.maxLinkOffset = maxLinkOffset
        self.multiPOIIcons = multiPOIIcons
    }
}

extension StationLayout {
    public struct Inputs {
        public var zL: Float                                // z: camera.styleZoom (I-1)
        public var styleFloor: Int                          // z
        public var contentScale: Double                     // px / pt
        public var iconQuery: (StationIndex) -> StationIconQuery
        public var lineColor: (LineIndex) -> RGBA8          // resolved fillColor of the line's own style
        public var isSelected: (LineIndex) -> Bool          // dot pass order (D-4)
        /// MOD-2 switch (`RenderSettings.separateStations`); false = exactly Apple.
        public var separateStations: Bool
        public var stationDotsOnly: Bool = false
        public init(zL: Float, styleFloor: Int, contentScale: Double, iconQuery: @escaping (StationIndex) -> StationIconQuery,
                    lineColor: @escaping (LineIndex) -> RGBA8, isSelected: @escaping (LineIndex) -> Bool,
                    separateStations: Bool = true) {
            self.zL = zL; self.styleFloor = styleFloor; self.contentScale = contentScale
            self.iconQuery = iconQuery; self.lineColor = lineColor; self.isSelected = isSelected
            self.separateStations = separateStations
        }
    }
}

// MARK: - §2.9 Label lifecycle (LabelAnimator.swift, U9) — F-1, F-2

public enum LabelTrigger: UInt8, Sendable, CaseIterable {
    case placed                 // in window, staged, outcome 0x25
    case bendRejected           // outcome 0x12 / 0x13
    case layoutFailed           // any other outcome (0x0d hiker, curvature gate, path gone)
    case unstaged               // in window but not staged this pass (collision lost, off screen, feature dropped; 0x1e)
    case zoomBand               // LabelZone.band
    case zoomOutside            // LabelZone.outside (engine action 8)
}

public enum StateAction: UInt8, Sendable { case hideNow = 2, hideFade = 3, showFade = 4, showNow = 5, fadeFinished = 7 }
public enum DisplayState: UInt8, Sendable { case hidden = 0, fadingIn = 1, fadingOut = 2, shown = 3 }

// MARK: - §2.9 Label layout types (LabelLine.swift, LabelLayout.swift, U9) — STATIONS-LABELS §2.2

/// One laid-out text line, pt, y up from the baseline: advance width (tracking included), ink top / bottom of the line,
/// and the ink tops of its first and last glyph (R-39a §2.4 insets).
public struct TextLineMetrics: Equatable, Sendable {
    public var width: Double, inkTop: Double, inkBottom: Double, firstGlyphTop: Double, lastGlyphTop: Double
    public init(width: Double, inkTop: Double, inkBottom: Double, firstGlyphTop: Double, lastGlyphTop: Double) {
        self.width = width; self.inkTop = inkTop; self.inkBottom = inkBottom
        self.firstGlyphTop = firstGlyphTop; self.lastGlyphTop = lastGlyphTop
    }
}

/// Text measurement with the resolved font (key 0x72; the glyphs of the 18 pt layout font scaled to the size, R-40):
/// CoreText in the app, a fixed-advance stub in tests.
public protocol TextMeasurer {
    /// One line with `trackingPt` added per glyph index (`x_i = pos_i·scale + i·tracking`, R-39a §0 key 0x77).
    func line(_ text: String, font: TextFont, trackingPt: Double) -> TextLineMetrics
    /// Per-glyph (cluster) advances in pt for curved placement.
    func advances(of text: String, font: TextFont) -> [(String, Double)]
    /// C6 (`setupTextLayerRenderer` @0x1cbe754a8): typographic advance in px of a logo's text with the CTFont created at
    /// the pack's font size `fontPx` (not the 18-pt layout font), so the optical size is the pack's.
    func logoAdvancePx(_ text: String, font: FontKey, fontPx: Double) -> Double
}

extension TextMeasurer {
    /// Measurers without real fonts (tests): the layout-font advance scaled to `fontPx`.
    public func logoAdvancePx(_ text: String, font: FontKey, fontPx: Double) -> Double {
        line(text, font: TextFont(key: font, size: fontPx), trackingPt: 0).width
    }
}

/// Station label positions, `gss::LabelPosition` order R, TR, T, TL, L, BL, B, BR (R-39a §1.3).
public enum LabelAnchor: String, CaseIterable, Sendable, Codable {
    case right = "R", upperRight = "TR", top = "T", upperLeft = "TL", left = "L", lowerLeft = "BL", bottom = "B",
         lowerRight = "BR"
}

/// One line of a laid-out text block: its text, the line's left edge and baseline relative to the block centre (view pt,
/// y down). The label view draws these positions as given.
public struct TextLineLayout: Hashable, Sendable {
    public var text: String
    public var x: Double
    public var baseline: Double
    public init(text: String, x: Double, baseline: Double) { self.text = text; self.x = x; self.baseline = baseline }
}

public enum Justification: UInt8, Sendable { case start, centre, end }

/// Layout outcomes driving the display state machine (HB ch28 §28.5.3 step 4, §28.7). `stagingFailed`: the 12 pt / 14 pt
/// guards, zero direction, a glyph past the path end; the engine's code is not lifted and is none of 0x12 / 0x13 / 0x25,
/// so the action is 2 (I-26). 0x65 / 0x66 are alternate-placement codes, not modelled (D-26).
public enum LabelOutcome: UInt8, Sendable {
    case hikerFail = 0x0d, glyphBend = 0x12, other0x13 = 0x13, success = 0x25, stagingFailed = 0xff
}

/// One label class inside a label line (W17; fallback: adjacent same-system lines in slot order).
public struct LabelClass: Sendable {
    public var lines: [LineIndex]                     // slot order
    public var lateralOffsetPt: Double                // pt: ½(off(first) + off(last)) of the class
    public var shieldOffsetsPt: [LineIndex: Double]   // pt: each line's own parallel offset
    /// Per-link attributes of the name line on its link (R-40 §2.2): 65557, 65562, 65563, 65564, 65591
    /// (`LabelLines.linkAttributes`), added to the line's own attributes for its text-style key.
    public var linkAttributes: [Int: Int]
    /// MOD-1 (not Apple): the name line's merge members on the link, the representative and its hidden members in
    /// stored lane order (`LinkLayout.records`); one entry when the name line's slot is not merged.
    public var nameMembers: [LineIndex]
    /// L1 (not Apple): the member whose own name the run shows when it is not the combined text: the first rail member
    /// in Apple's order on the link. nil when every member is a service record: no line label.
    public var nameLine: LineIndex?
    public init(lines: [LineIndex], lateralOffsetPt: Double, shieldOffsetsPt: [LineIndex: Double],
                linkAttributes: [Int: Int] = [:], nameMembers: [LineIndex] = [], nameLine: LineIndex? = nil) {
        self.nameLine = nameLine
        self.lines = lines; self.lateralOffsetPt = lateralOffsetPt; self.shieldOffsetsPt = shieldOffsetsPt
        self.linkAttributes = linkAttributes; self.nameMembers = nameMembers
    }
}

/// Chain of links with an identical ordered `records` list (W20). Path = link polylines, never ribbon vertices.
public struct LabelLine: Sendable {
    public var key: String                            // stable identity of the chain (label keys derive from it; no tile key)
    public var featureKey: [LineIndex]                // ordered line list shared by every link of the chain
    public var links: [LinkIndex]                     // in chain order
    public var points: [Vec2]                         // mp, link centreline polylines joined in chain order
    public var classes: [LabelClass]
    public init(key: String, featureKey: [LineIndex], links: [LinkIndex], points: [Vec2], classes: [LabelClass]) {
        self.key = key; self.featureKey = featureKey; self.links = links; self.points = points; self.classes = classes
    }
}

public struct PlacedGlyph: Sendable {
    public var text: String
    public var mapPoint: Vec2              // mp
    public var mapAngle: Double            // radians in map space (y south), from +x
    public init(text: String, mapPoint: Vec2, mapAngle: Double) { self.text = text; self.mapPoint = mapPoint; self.mapAngle = mapAngle }
}

/// A line logo, child of its line-name composite (TransitShieldIconLabelPart).
public struct ShieldPlacement: Sendable {
    public var line: LineIndex
    public var text: String
    public var centerMapPoint: Vec2        // mp
    public var mapAngle: Double            // radians in map space
    public var halfExtents: Vec2           // pt
    public var box: OrientedBox            // view pt at layout time
    public var style: LogoStyle            // R-39b artwork, size group and text layer
    public init(line: LineIndex, text: String, centerMapPoint: Vec2, mapAngle: Double, halfExtents: Vec2, box: OrientedBox,
                style: LogoStyle) {
        self.line = line; self.text = text; self.centerMapPoint = centerMapPoint; self.mapAngle = mapAngle
        self.halfExtents = halfExtents; self.box = box; self.style = style
    }
}

/// Curved line-name composite (name + logos) bound to world space (HB ch28 §28.5.2).
public struct LineLabelPlacement: Sendable {
    public var key: String                 // "ll:<label line key>:<block>:<k>"-style; never contains a tile key
    public var feature: [LineIndex]        // ordered line list of the link chain
    public var classLines: [LineIndex]
    public var text: String
    public var textStyle: ResolvedTextStyle // R-40 element at the pass's style zoom
    public var path: [Vec2]                // mp, label-line centreline
    public var pathCumulative: [Double]    // mp
    public var startOffset: Double         // mp along `path` (engine +0x1c)
    public var lateralOffsetPt: Double     // pt: ½(first + last slot offset of the class), ribbon sign convention, no other lift
    public var advances: [(String, Double)] // pt
    public var reversed: Bool              // direction bit
    public var blockIndex: Int, k: Int, m: Int   // lattice slot (block, k, M)
    public var rank: Int
    public var justification: Justification
    public var boxes: [OrientedBox]        // view pt at layout time (collision footprint of name + logos)
    public var shields: [ShieldPlacement]
    public var outcome: LabelOutcome
    public var trigger: LabelTrigger       // produced this pass; forwarded to LabelAnimator.apply
    /// MOD-1 (not Apple): `text` lists the merged lines' names instead of Apple's name (inspector mark "MOD-1").
    public var mod1 = false
    public init(key: String, feature: [LineIndex], classLines: [LineIndex], text: String, textStyle: ResolvedTextStyle, path: [Vec2],
                pathCumulative: [Double], startOffset: Double, lateralOffsetPt: Double, advances: [(String, Double)],
                reversed: Bool, blockIndex: Int, k: Int, m: Int, rank: Int, justification: Justification,
                boxes: [OrientedBox], shields: [ShieldPlacement], outcome: LabelOutcome, trigger: LabelTrigger) {
        self.key = key; self.feature = feature; self.classLines = classLines; self.text = text; self.textStyle = textStyle
        self.path = path; self.pathCumulative = pathCumulative; self.startOffset = startOffset
        self.lateralOffsetPt = lateralOffsetPt; self.advances = advances; self.reversed = reversed
        self.blockIndex = blockIndex; self.k = k; self.m = m; self.rank = rank; self.justification = justification
        self.boxes = boxes; self.shields = shields; self.outcome = outcome; self.trigger = trigger
    }
}

/// Upright station name ("sn:<record id>").
public struct StationLabelPlacement: Sendable {
    public var key: String                 // "sn:<record id>"
    public var station: StationIndex
    public var text: String                // the shown name (R-39b selection)
    public var lines: [TextLineLayout]     // wrapped lines (R-39a §2), positions relative to the block centre
    public var anchorMapPoint: Vec2        // mp (marker icon centre or record point)
    public var anchor: LabelAnchor
    public var screenOffset: Vec2          // pt from the anchor to the text block centre (upright, view-aligned)
    public var size: Vec2                  // pt, ink box of the block
    public var textStyle: ResolvedTextStyle // R-40 element at the pass's style zoom
    public var minZoomRank: Float          // z (rec+0x44), first collision key
    public var box: OrientedBox            // view pt at layout time
    public var outcome: LabelOutcome
    public var trigger: LabelTrigger       // produced this pass; forwarded to LabelAnimator.apply
    public init(key: String, station: StationIndex, text: String, lines: [TextLineLayout], anchorMapPoint: Vec2,
                anchor: LabelAnchor, screenOffset: Vec2, size: Vec2, textStyle: ResolvedTextStyle, minZoomRank: Float,
                box: OrientedBox, outcome: LabelOutcome, trigger: LabelTrigger) {
        self.key = key; self.station = station; self.text = text; self.lines = lines; self.anchorMapPoint = anchorMapPoint
        self.anchor = anchor; self.screenOffset = screenOffset; self.size = size; self.textStyle = textStyle
        self.minZoomRank = minZoomRank; self.box = box; self.outcome = outcome; self.trigger = trigger
    }
}

public struct LabelLayoutResult: Sendable {
    public var stations: [StationLabelPlacement]
    public var lineLabels: [LineLabelPlacement]
    /// Labels no longer placed this pass but still drawn while fading out (display state 2), last known geometry.
    public var ghostStations: [StationLabelPlacement]
    public var ghostLineLabels: [LineLabelPlacement]
    /// Every (key, trigger) produced this pass — station names, line names and marker keys ("st:") — in a
    /// deterministic order; the coordinator forwards it to `LabelAnimator.apply`.
    public var events: [(key: String, trigger: LabelTrigger)]
    public var candidates: Int
    public var rejected: Int
    public init(stations: [StationLabelPlacement] = [], lineLabels: [LineLabelPlacement] = [],
                ghostStations: [StationLabelPlacement] = [], ghostLineLabels: [LineLabelPlacement] = [],
                events: [(key: String, trigger: LabelTrigger)] = [], candidates: Int = 0, rejected: Int = 0) {
        self.stations = stations; self.lineLabels = lineLabels; self.ghostStations = ghostStations
        self.ghostLineLabels = ghostLineLabels; self.events = events; self.candidates = candidates; self.rejected = rejected
    }
}

/// The label values no RE unit recovered — the one place they live (CONTRACT-AMENDMENT-3 §17). Fonts, sizes, colours,
/// halo, tracking, margins, wrapping and placement are VectorKit's (R-40 / R-39a, `TextStyleTable`); logo metrics R-39b.
public struct HostLabelProfile: Hashable, Sendable {
    /// pt, added around every collision box (the engine's collision boxes are not lifted).
    public var collisionPadding: Double = 2
    /// Use ordinary station dots instead of operator art and omit line shields from label layout.
    public var stationDotsOnly: Bool
    /// Rank overview captions independently of the dot artwork zoom windows.
    public var phoneStationLabels: Bool
    public init(collisionPadding: Double = 2, stationDotsOnly: Bool = false, phoneStationLabels: Bool = false) {
        self.phoneStationLabels = phoneStationLabels
        self.collisionPadding = collisionPadding
        self.stationDotsOnly = stationDotsOnly
    }
}

/// Text style of each label of one pass: built by the coordinator from `RailStyleSheet.textStyles`.
public struct LabelTextStyles {
    public var period: Period = .light
    /// nil ⇒ no element for the station's attribute set or state; the name is then treated like an icon-only layout.
    public var station: (StationMarker) -> ResolvedTextStyle?
    /// (name line, the class's per-link attributes) → nil ⇒ no element for that exact key or state ⇒ no line name.
    public var line: (LineIndex, [Int: Int]) -> ResolvedTextStyle?
    /// Logo of a line at the pass's zoom (R-39b); nil ⇒ the size group has no image.
    public var logo: (LineIndex) -> LogoStyle?
    /// R-39a breaking-character sets per CJK mode.
    public var breakSets: [BreakMode: BreakSets]
    public init(station: @escaping (StationMarker) -> ResolvedTextStyle?,
                line: @escaping (LineIndex, [Int: Int]) -> ResolvedTextStyle?,
                logo: @escaping (LineIndex) -> LogoStyle? = { _ in nil },
                breakSets: [BreakMode: BreakSets] = [.latin: .latin]) {
        self.station = station; self.line = line; self.logo = logo; self.breakSets = breakSets
    }
    public static let none = LabelTextStyles(station: { _ in nil }, line: { _, _ in nil })
}

/// Namespace: build, curvatureLevels, roadMetrics, placements — LabelLine.swift (U9).
public enum LabelLines {}

// MARK: - §2.10 Coordinator (RenderCoordinator.swift, U11) and frame

/// Name language (R-39b §2.2). `automatic` = Apple's rule: the tile language is the most preferred of the transit tile
/// set's languages for the process's preferred languages (`LabelNames.tileLanguage`); `english` / `japanese` force
/// the tile language (inspector override).
public enum Language: String, Sendable, CaseIterable, Codable {
    case automatic, english, japanese, traditionalChinese, simplifiedChinese
    public var tileLanguage: String {
        switch self {
        case .automatic: return LabelNames.tileLanguage(preferredLanguages: Locale.preferredLanguages)
        case .english: return "en"
        case .japanese: return "ja"
        case .traditionalChinese: return "zh-Hant"
        case .simplifiedChinese: return "zh-Hans"
        }
    }
}

/// Apple state (CONTRACT §5.1).
public struct RenderSettings: Equatable, Sendable, Codable {
    public var period: Period = .light
    public var selectedLine: String?                       // line id; non-nil ⇒ ApplicationState.featureSelection
    public var selectedStation: String?                    // record id; inspector only: Browse has no 65538 branch (EXACT)
    public var language: Language = .automatic             // R-39b name selection; english / japanese = override
    public var increaseContrast: Bool = false              // attr 65671; text L* + 0x1e2, halo L* + 0x1e3 (R-38 §1.5)
    public var labelScaleFactor: LabelScaleFactor = .medium // macOS default (GEOMapTextSize 0, R-38 §1.3)
    /// MOD-1 (not Apple): merged sections name every merged line; false = exactly Apple.
    public var mergedLineNames: Bool = true
    /// MOD-2 (not Apple): keep separate stations separate; false = exactly Apple's station rules (the MOD-2 parent
    /// rule in `StationLayout` is off).
    public var separateStations: Bool = true
    /// MOD-3 (not Apple): where the set of lines on a corridor changes (a line joins, ends or diverges), the lines that
    /// continue change lanes along an eased ramp of at least a screen length; false = exactly Apple (GEOM-013 … 016).
    public var smoothCorridorJoins: Bool = true
    public init(period: Period = .light, selectedLine: String? = nil, selectedStation: String? = nil,
                language: Language = .automatic, increaseContrast: Bool = false, labelScaleFactor: LabelScaleFactor = .medium) {
        self.period = period; self.selectedLine = selectedLine; self.selectedStation = selectedStation; self.language = language
        self.increaseContrast = increaseContrast; self.labelScaleFactor = labelScaleFactor
    }
}

/// Shown under "Debug (not Apple)", recorded in every automation dump (CONTRACT §5.2).
public struct DebugSettings: Equatable, Sendable, Codable {
    public var mergeDisableMask: UInt8 = 0                 // TransitLineMergeDisable bits (1 pass 1, 2 pass 2, 4 pass 3)
    public var styleZoomBias: Double = 0                   // z; debug-only extra shift, default 0; the offset is computed, R-36 (U11b); shifts style rows, relation gate and VLR zoom, never the tile level (Z-10)
    public var routeTypeOverride: [String: Int] = [:]      // line id → attr 37
    public var hiddenLines: Set<String> = []               // line ids; draw filter only
    public var showRibbons: Bool = true
    public var showMarkers: Bool = true
    public var showStationLabels: Bool = true
    public var showLineLabels: Bool = true
    public var animateLabels: Bool = true                  // false → every action becomes hideNow / showNow
    public var debugTopology: Bool = false
    public var idlePrefetch: Bool = false                  // LD-5: 6×6 tiles 1 s after settle; off in Maps (J3)
    public init(mergeDisableMask: UInt8 = 0, styleZoomBias: Double = 0,
                routeTypeOverride: [String: Int] = [:], hiddenLines: Set<String> = [], showRibbons: Bool = true,
                showMarkers: Bool = true, showStationLabels: Bool = true, showLineLabels: Bool = true,
                animateLabels: Bool = true, debugTopology: Bool = false, idlePrefetch: Bool = false) {
        self.mergeDisableMask = mergeDisableMask; self.styleZoomBias = styleZoomBias
        self.routeTypeOverride = routeTypeOverride; self.hiddenLines = hiddenLines; self.showRibbons = showRibbons
        self.showMarkers = showMarkers; self.showStationLabels = showStationLabels; self.showLineLabels = showLineLabels
        self.animateLabels = animateLabels; self.debugTopology = debugTopology; self.idlePrefetch = idlePrefetch
    }
}

public struct DrawItem: Equatable, Sendable {
    public var drawKey: UInt64             // (sortKey << 2) | pass
    public var pass: RenderPass
    public var tile: TileKey
    public var batch: Int                  // index into TileMesh.batches
    public init(drawKey: UInt64, pass: RenderPass, tile: TileKey, batch: Int) {
        self.drawKey = drawKey; self.pass = pass; self.tile = tile; self.batch = batch
    }
}

public struct TileFrame: Sendable {
    public var mesh: TileMesh
    public var fill: TileStyleTexture
    public var casing: TileStyleTexture
    public var patterns: [Int: PatternStyle]               // key = index into mesh.batches, one entry per patterned batch
    public init(mesh: TileMesh, fill: TileStyleTexture, casing: TileStyleTexture, patterns: [Int: PatternStyle]) {
        self.mesh = mesh; self.fill = fill; self.casing = casing; self.patterns = patterns
    }
}

public struct TileSelection: Equatable, Sendable {
    public var selectionZoom: Double   // z: Z_256 = log2(2^28/(256·mpp))   (Z-9)
    public var requestedZoom: Int      // z: L_dl = clamp(ceil(Z_256 − 0.995) − 1, 1, 15)   (Z-12)
    public var tileZoom: Int?          // z: L_tile = resourceZoom(L_dl, levels); nil → empty frame
    public var keys: [TileKey]         // zoom-tileZoom tiles meeting the oriented viewport (positive area), nearest-centre first
    public init(selectionZoom: Double, requestedZoom: Int, tileZoom: Int?, keys: [TileKey]) {
        self.selectionZoom = selectionZoom; self.requestedZoom = requestedZoom; self.tileZoom = tileZoom; self.keys = keys
    }
}

/// J §2 metrics, cumulative since init.
public struct LoadStats: Equatable, Sendable {
    public var frames, heavyFrames, requestPasses, requested, cancelled, built, installed: Int
    public var restyles, markerRefreshes, prefetchPasses, standIns, holes: Int   // standIns / holes: in the last composed frame
    public var installMsP50, installMsP95: Double                               // ms, request → main install, last 256
    /// ms, cumulative worker time of the installed restyles / marker refreshes / tile builds (perf mode, §18).
    public var restyleMs, markersMs, tileMs: Double
    /// Label passes and their staging time in ms (label queue, PERF-020).
    public var labelPasses: Int, labelMs: Double
    public init(frames: Int = 0, heavyFrames: Int = 0, requestPasses: Int = 0, requested: Int = 0, cancelled: Int = 0,
                built: Int = 0, installed: Int = 0, restyles: Int = 0, markerRefreshes: Int = 0, prefetchPasses: Int = 0,
                standIns: Int = 0, holes: Int = 0, installMsP50: Double = 0, installMsP95: Double = 0,
                restyleMs: Double = 0, markersMs: Double = 0, tileMs: Double = 0, labelPasses: Int = 0, labelMs: Double = 0) {
        self.frames = frames; self.heavyFrames = heavyFrames; self.requestPasses = requestPasses; self.requested = requested
        self.cancelled = cancelled; self.built = built; self.installed = installed; self.restyles = restyles
        self.markerRefreshes = markerRefreshes; self.prefetchPasses = prefetchPasses; self.standIns = standIns
        self.holes = holes; self.installMsP50 = installMsP50; self.installMsP95 = installMsP95
        self.restyleMs = restyleMs; self.markersMs = markersMs; self.tileMs = tileMs
        self.labelPasses = labelPasses; self.labelMs = labelMs
    }
}

public struct StyleFrame: Sendable {
    public var revision: Int
    public var zoom: StyleZoom                              // style zoom of the last marker refresh
    public var tileZoom: Int?                               // z: level of `layout` / `markers` (the frame's restyle); nil = no level (empty frame)
    public var selection: TileSelection                     // the last selection (Z-12, Z-13)
    public var camera: CameraState                          // camera of the last restyle, used for the collapse (W-1)
    public var state: ApplicationState
    public var lineStyles: [ResolvedLineStyle?]             // per line, mergeType 0; nil = not present
    public var layout: LayoutResult
    public var tiles: [TileKey: TileFrame]                  // drawn tiles = stored selected keys with pieces, plus stand-ins whose z may differ (LD-6); a settled frame has no stand-ins
    public var drawItems: [DrawItem]                        // stable-sorted by (drawKey, tile, batch.layer)
    public var markers: [StationMarker]
    // Draw-only fallback. Its station indices belong to the preceding graph and must never
    // participate in hit testing, label layout or trip compilation against this frame.
    var heldDots: [StationMarker]?
    public var displayMarkers: [StationMarker] { heldDots ?? markers }
    public var holdingDots: Bool { heldDots != nil }
    public var buildMilliseconds: Double                    // ms
    public init(revision: Int, zoom: StyleZoom, tileZoom: Int?,
                selection: TileSelection = TileSelection(selectionZoom: 0, requestedZoom: 1, tileZoom: nil, keys: []),
                camera: CameraState, state: ApplicationState,
                lineStyles: [ResolvedLineStyle?], layout: LayoutResult, tiles: [TileKey: TileFrame],
                drawItems: [DrawItem], markers: [StationMarker], buildMilliseconds: Double) {
        self.revision = revision; self.zoom = zoom; self.tileZoom = tileZoom; self.selection = selection
        self.camera = camera; self.state = state
        self.lineStyles = lineStyles
        self.layout = layout; self.tiles = tiles; self.drawItems = drawItems; self.markers = markers
        self.buildMilliseconds = buildMilliseconds
    }
}

extension RenderCoordinator {
    public enum Hit: Equatable { case station(String), line(String) }   // record id / line id
    /// One package level in force: its graph and the tiles of `graph.tileZoom` (D-21, D-24).
    public struct Level: Sendable {
        public var graph: RailGraph
        public var tiles: TileNetwork
        public init(graph: RailGraph, tiles: TileNetwork) { self.graph = graph; self.tiles = tiles }
    }
}

// MARK: - §2.11 Draw filter (consumed by RailMetal and the app's CG fallback)

public struct DrawFilter: Sendable {
    public var ribbons = true, markers = true
    public var hiddenLines: Set<LineIndex> = []
    public init(ribbons: Bool = true, markers: Bool = true, hiddenLines: Set<LineIndex> = []) {
        self.ribbons = ribbons; self.markers = markers; self.hiddenLines = hiddenLines
    }
}
