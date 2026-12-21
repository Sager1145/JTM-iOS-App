import Foundation
import simd

// Apple Maps RE GPU-driven trip ribbon & station-marker style (rules: docs/RULES.md, docs/rebuild-spec/GEOMETRY.md,
// docs/rebuild-spec/RENDER-APP.md).
//
// Lines use Apple Maps RE GEOM-005/006 ribbon cross-sections (`RibbonMesh.bendPieces` + `RibbonMesh.onePieceMiterScale`)
// with indexed triangle strips (2 vertices/section + 6 UInt32 indices/quad = 3× smaller VB vs unindexed lists).
// Width extrusion, smoothstep edge AA, and §24.7/§24.8 cubic dash coverage are evaluated per 60 Hz frame on the GPU.
//
// Station markers use GPU-instanced pixel-snapped screen-space quads with analytic SDF geometry and smooth zoom-tier
// alpha fades (§28.7).

public enum TripStyle {
    // MARK: Continuous Apple Maps RE ch.27 fractional-zoom stop tables (z = 4 ... 18)

    private static let minStopZoom = 4
    private static let maxStopZoom = 18

    /// Unselected user-trip ribbon full width in screen points at integer zoom stops z = 4 ... 18.
    private static let unselectedWidthStops: [Double] = [
        1.10, // z=4
        1.30, // z=5
        1.55, // z=6
        1.85, // z=7
        2.15, // z=8
        2.40, // z=9
        2.70, // z=10
        3.00, // z=11
        3.35, // z=12
        3.70, // z=13
        4.10, // z=14
        4.50, // z=15
        4.90, // z=16
        5.30, // z=17
        5.60, // z=18
    ]

    /// Base station marker (call / pass) radius in screen points at integer zoom stops z = 4 ... 18.
    private static let stationRadiusStops: [Double] = [
        1.80, // z=4
        1.95, // z=5
        2.10, // z=6
        2.30, // z=7
        2.50, // z=8
        2.70, // z=9
        2.95, // z=10
        3.20, // z=11
        3.45, // z=12
        3.75, // z=13
        4.05, // z=14
        4.35, // z=15
        4.65, // z=16
        4.95, // z=17
        5.20, // z=18
    ]

    /// Piecewise-linear interpolation per Apple Maps RE §27.2 (clamp outside [4, 18]).
    public static func sampleStops(_ stops: [Double], atZoom z: Double) -> Double {
        let clamped = min(max(z, Double(minStopZoom)), Double(maxStopZoom))
        let lo = Int(floor(clamped))
        let hi = min(lo + 1, maxStopZoom)
        let frac = clamped - Double(lo)
        let a = stops[lo - minStopZoom]
        let b = stops[hi - minStopZoom]
        return a + (b - a) * frac
    }

    public struct FrameMetrics: Sendable, Equatable {
        public var halfWidthUnselectedPt: Float
        public var halfWidthSelectedCorePt: Float
        public var halfWidthSelectedCasingPt: Float
        public var crossDayPeriodPt: Float
        public var crossDayDuty: Float
        public var unprovenPeriodPt: Float
        public var unprovenDuty: Float
        public var passRadiusPt: Float
        public var terminalRadiusUnselectedPt: Float
        public var terminalRadiusSelectedPt: Float
        public var ringWidthPt: Float
        public var callRadiusPt: Float
    }

    public static func frameMetrics(atZoom z: Double) -> FrameMetrics {
        let baseW = sampleStops(unselectedWidthStops, atZoom: z)
        // Equal cores let a newer trip fully cover an older selected trip.
        let selCoreW = baseW
        let casingEdge = 0.70 + 0.35 * min(max((z - 8.0) / 8.0, 0.0), 1.0)
        let selCasingW = selCoreW + 2.0 * casingEdge

        let cdOn = 1.65 * baseW
        let cdOff = 1.35 * baseW
        let upOn = 0.55 * baseW
        let upOff = 1.25 * baseW

        let radius = sampleStops(stationRadiusStops, atZoom: z)
        // One solid face and one outline. Keep the white centre legible
        // on the overview and distinguish endpoints by size alone.
        let callR = max(2.35, radius * 1.15)
        let termUnsel = max(3.05, callR * 1.27)
        let termSel = termUnsel + 0.60
        let ringW = max(0.95, radius * 0.27)

        return FrameMetrics(
            halfWidthUnselectedPt: Float(baseW * 0.5),
            halfWidthSelectedCorePt: Float(selCoreW * 0.5),
            halfWidthSelectedCasingPt: Float(selCasingW * 0.5),
            crossDayPeriodPt: Float(cdOn + cdOff),
            crossDayDuty: Float(cdOn / (cdOn + cdOff)),
            unprovenPeriodPt: Float(upOn + upOff),
            unprovenDuty: Float(upOn / (upOn + upOff)),
            passRadiusPt: Float(max(2.10, callR * 0.81)),
            terminalRadiusUnselectedPt: Float(termUnsel),
            terminalRadiusSelectedPt: Float(termSel),
            ringWidthPt: Float(ringW),
            callRadiusPt: Float(callR)
        )
    }

    // MARK: Colours & alpha

    public static let fallbackColour = "#d9364f"
    public static func casingHex(dark: Bool) -> String { dark ? "#F5EEE9" : "#1A1A1A" }
    public static let casingAlpha = 0.92
    public static let riddenOpacity = 1.0
    public static let selectDim: Float = 0.25
    public static let networkDim: Float = 0.10

    public enum Kind: Int, Comparable, Sendable {
        case solid = 0, crossDay = 1, unproven = 2
        public static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
        public var dashCode: Float { Float(rawValue) }
    }

    public enum WidthKind: Float, Sendable {
        case unselectedCore = 0
        case selectedCore = 2
    }

    public static func linear(hex: String) -> SIMD3<Float> {
        var s = Substring(hex); if s.hasPrefix("#") { s = s.dropFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return linear(hex: fallbackColour) }
        return linear(r: Double(v >> 16 & 255), g: Double(v >> 8 & 255), b: Double(v & 255))
    }

    public static func linear(r: Double, g: Double, b: Double) -> SIMD3<Float> {
        SIMD3(ColorSpace.linear(Float(r / 255)), ColorSpace.linear(Float(g / 255)), ColorSpace.linear(Float(b / 255)))
    }
}

/// Zoom-independent Apple Maps RE ribbon vertex (48 bytes, 16-byte aligned).
public struct TripVertex: Sendable, Equatable {
    public var x: Float, y: Float
    public var nx: Float, ny: Float
    public var side: Float, distance: Float
    // Two 16-bit fields preserve the 48-byte Metal vertex stride.
    private var widthCode: UInt16
    public var deckOffset: Int16 = 0
    public var widthKind: Float { Float(widthCode) }
    public var dashKind: Float
    public var r: Float, g: Float, b: Float, a: Float

    public init(center p: SIMD2<Float>, normal n: SIMD2<Float>, side: Float, distance: Float,
                widthKind: TripStyle.WidthKind, dashKind: TripStyle.Kind, color c: SIMD4<Float>) {
        self.x = p.x; self.y = p.y
        self.nx = n.x; self.ny = n.y
        self.side = side; self.distance = distance
        self.widthCode = UInt16(widthKind.rawValue); self.dashKind = dashKind.dashCode
        self.r = c.x; self.g = c.y; self.b = c.z; self.a = c.w
    }
}

/// GPU-instanced station marker (32 bytes, aligned), modeled on Apple Maps RE `TransitNode.metal`.
public struct TripMarkerInstance: Sendable, Equatable {
    public static let roleTerminal: UInt32 = 0
    public static let roleCall: UInt32 = 1
    public static let rolePass: UInt32 = 2
    public static let roleDayBreak: UInt32 = 3

    public var ax: Float, ay: Float
    public var role: UInt32
    public var isSelected: UInt32
    public var minZoom: Float
    public var baseAlpha: Float
    public var _pad0: Float = 0
    public var _pad1: Float = 0

    public init(anchor: SIMD2<Float>, role: UInt32, isSelected: Bool, minZoom: Float, baseAlpha: Float) {
        self.ax = anchor.x; self.ay = anchor.y
        self.role = role; self.isSelected = isSelected ? 1 : 0
        self.minZoom = minZoom; self.baseAlpha = baseAlpha
    }
}

/// Immutable zoom-independent GPU buffers of one trip-layer scene: indexed Apple Maps RE ribbons + instanced markers.
/// The selected trip is tessellated once into `selectedIndexRange` and drawn in two GPU passes (casing then core),
/// matching All-Lines' 1-mesh / 2-pass architecture.
public final class TripMesh: @unchecked Sendable {
    public let vertices: [TripVertex]
    public let indices: [UInt32]
    public let hasSelection: Bool
    public let selectedMarkerStart: Int
    public let selectedIndexRange: Range<Int>
    public let selectedCasingColor: SIMD4<Float>
    public let markers: [TripMarkerInstance]
    public let originMp: Vec2

    public init(_ v: [TripVertex], indices: [UInt32] = [],
                hasSelection: Bool = false, selectedIndexRange: Range<Int> = 0..<0,
                selectedCasingColor: SIMD4<Float> = SIMD4(1, 1, 1, 1),
                markers: [TripMarkerInstance] = [], originMp: Vec2 = .zero) {
        self.vertices = v
        self.indices = indices
        // Selected markers form a suffix, independent of the ribbon ordering.
        self.hasSelection = hasSelection || !selectedIndexRange.isEmpty
        self.selectedMarkerStart = self.hasSelection ? markers.firstIndex { $0.isSelected != 0 } ?? markers.count : markers.count
        self.selectedIndexRange = selectedIndexRange
        self.selectedCasingColor = selectedCasingColor
        self.markers = markers
        self.originMp = originMp
    }

    public var isEmpty: Bool { indices.isEmpty && markers.isEmpty }
}

/// Apple Maps RE GEOM-005/006 indexed ribbon cross-section builder for user trips.
/// Delegates directly to `RibbonMesh.stripCrossSections` (single shared implementation with All-Lines).
public enum TripTess {
    public typealias P = SIMD2<Float>

    /// Emits an indexed Apple Maps RE zoom-independent ribbon strip along `pts`
    /// (2 vertices per cross-section + 6 UInt32 indices per quad).
    public static func ribbon(
        _ pts: [P],
        widthKind: TripStyle.WidthKind,
        dashKind: TripStyle.Kind,
        color: SIMD4<Float>,
        into outVerts: inout [TripVertex],
        indices outIndices: inout [UInt32]
    ) {
        guard pts.count >= 2, color.w > 0 else { return }

        // GEOM-002: filter consecutive duplicate/degenerate points.
        var clean: [P] = []
        clean.reserveCapacity(pts.count)
        for p in pts {
            if clean.last.map({ simd_length_squared(p - $0) > 1e-6 }) ?? true {
                clean.append(p)
            }
        }
        guard clean.count >= 2 else { return }

        let sections = RibbonMesh.stripCrossSections(points: clean)
        guard sections.count >= 2 else { return }

        let base = UInt32(outVerts.count)
        outVerts.reserveCapacity(outVerts.count + sections.count * 2)
        outIndices.reserveCapacity(outIndices.count + (sections.count - 1) * 6)
        for s in sections {
            outVerts.append(TripVertex(center: s.point, normal: s.normal, side: +1, distance: s.distance,
                                       widthKind: widthKind, dashKind: dashKind, color: color))
            outVerts.append(TripVertex(center: s.point, normal: s.normal, side: -1, distance: s.distance,
                                       widthKind: widthKind, dashKind: dashKind, color: color))
        }
        for i in 0..<(sections.count - 1) {
            let v0L = base + UInt32(i * 2)
            let v0R = v0L + 1
            let v1L = v0L + 2
            let v1R = v0L + 3
            outIndices.append(v0L); outIndices.append(v0R); outIndices.append(v1R)
            outIndices.append(v0L); outIndices.append(v1R); outIndices.append(v1L)
        }
    }
}
