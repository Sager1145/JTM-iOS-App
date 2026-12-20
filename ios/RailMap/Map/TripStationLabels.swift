import Foundation
import RailCore
import RailMetal
import TransitCore

/// Trip names come from the same compiled calls and pass records as the trip
/// markers. Build and measure once per trip set, independently of network tiles.
nonisolated struct TripStationLabels: Sendable {
    enum Role: Int, Sendable { case endpoint, stop, pass }
    struct Candidate: Sendable {
        let station: Int
        let text: String
        let point: Vec2
        let role: Role
        let lines: Int
        let firstZoom: Float
    }

    private struct Measured: Sendable {
        let candidate: Candidate
        let block: TextBlock
    }
    private let names: [Measured]
    private let selected: Bool

    init(inputs: [RiddenRouteStore.PackInput], outcomes: [String: CompiledTripOutcome?],
         pack: TripPack, selectedTrainID: String?, language: TransitCore.Language,
         showTerminals: Bool = true, showStops: Bool = true, showPassThrough: Bool = true,
         measurer: any TextMeasurer = CoreTextMeasurer()) {
        let tile = language.tileLanguage
        let catalog = inputs.first?.country == "jp" ? JapaneseRailNames.shared : nil
        var unique = [Int32: Candidate]()
        func add(_ ord: Int32, role: Role, authored: String?, section: Int32, cm: Int32, x: Int32, y: Int32) {
            guard ord >= 0, unique[ord].map({ $0.role.rawValue > role.rawValue }) ?? true else { return }
            let station = Int(ord)
            let point: Vec2
            if pack.hasSection(Int(section)) {
                point = pack.alignedPoint(sec: Int(section), cm: Int(cm))
            } else if x != CompiledTripPack.noFallbackQX {
                point = pack.displayMapPoint(qx: x, qy: y)
            } else if let anchor = pack.stationAnchor(station, preferredLineIdx: nil, styleZoom: 15) {
                point = anchor
            } else { return }
            let name = pack.stationNames(ord: ord).first ?? authored ?? ""
            let native = catalog?.localizedStations[tile]?[name] ?? name
            let text = LabelNames.shown(name: native, nameEn: catalog?.stations[name] ?? "", tileLanguage: tile).text
            guard !text.isEmpty else { return }
            // Count distinct lines across levels, not multiple copies of the
            // same platform. Earlier map visibility breaks equally connected ties.
            var lines = Set<LineIndex>()
            var first = Float.greatestFiniteMagnitude
            for record in pack.stationRecords(station) {
                lines.formUnion(pack.lines(of: record))
                first = min(first, record.minZ)
            }
            unique[ord] = Candidate(station: station, text: text, point: point, role: role,
                                    lines: lines.count, firstZoom: first)
        }
        for input in inputs where selectedTrainID == nil || input.train.id == selectedTrainID {
            guard case .trip(let trip)?? = outcomes[input.train.id] else { continue }
            let authored = input.train.stops.filter { $0.stopType != "pass_through" }
            for (i, stop) in trip.stops.enumerated() {
                let terminal = i == 0 || i == trip.stops.count - 1
                guard terminal ? (showTerminals || selectedTrainID != nil) : showStops else { continue }
                let outgoing = trip.refs.indices.contains(Int(stop.legOutRef))
                let index = Int(outgoing ? stop.legOutRef : stop.legInRef)
                let ref = trip.refs.indices.contains(index) ? trip.refs[index] : nil
                add(stop.station, role: terminal ? .endpoint : .stop,
                    authored: authored.indices.contains(i) ? authored[i].name : nil,
                    section: ref?.sec ?? -1, cm: (outgoing ? ref?.startCm : ref?.endCm) ?? 0,
                    x: stop.fallbackQx, y: stop.fallbackQy)
            }
            if showPassThrough {
                var authoredPasses = [Int32: String]()
                for stop in input.train.stops where stop.stopType == "pass_through" {
                    if let code = stop.n02StationCode, let station = pack.stationSlot(forN02Code: code) {
                        authoredPasses[station] = stop.name
                    }
                }
                for pass in trip.passes {
                    add(pass.station, role: .pass, authored: authoredPasses[pass.station], section: pass.sec, cm: pass.cm,
                        x: pass.fallbackQx, y: pass.fallbackQy)
                }
            }
        }
        self.init(candidates: Array(unique.values), selected: selectedTrainID != nil, measurer: measurer)
    }

    init(candidates: [Candidate], selected: Bool, measurer: any TextMeasurer) {
        self.selected = selected
        names = candidates.sorted {
            if $0.role != $1.role { return $0.role.rawValue < $1.role.rawValue }
            if $0.lines != $1.lines { return $0.lines > $1.lines }
            if $0.firstZoom != $1.firstZoom { return $0.firstZoom < $1.firstZoom }
            return $0.station < $1.station
        }.map { item in
            let font = Self.font(item.role)
            // Break long names at natural word boundaries. Keep a hard
            // width bound for long unbroken station names on small phones.
            let wrapped = TextWrap.lines(item.text, maxChars: 18, mode: .latin, sets: .latin)
            var lines = [String]()
            for line in wrapped {
                if measurer.line(line, font: font, trackingPt: 0).width <= 204 {
                    lines.append(line)
                } else {
                    var rest = line[...]
                    while !rest.isEmpty {
                        let count = min(rest.count, 12)
                        lines.append(String(rest.prefix(count)))
                        rest = rest.dropFirst(count)
                    }
                }
            }
            let metrics = lines.map { measurer.line($0, font: font, trackingPt: 0) }
            return Measured(candidate: item, block: TextBlock(lines: lines, metrics: metrics,
                fontSize: font.size, lineHeight: 1.15, alignment: .centre))
        }
    }

    private static func font(_ role: Role) -> TextFont {
        TextFont(key: FontKey(role == .endpoint ? "%$semibold" : "%$medium")!,
                 size: role == .endpoint ? 15 : role == .stop ? 13 : 12)
    }

    private static func style(_ role: Role, dark: Bool) -> ResolvedTextStyle {
        let ink = RGBA8(r: 22, g: 36, b: 52, a: 255)
        let paper = RGBA8(r: 255, g: 255, b: 255, a: 255)
        return ResolvedTextStyle(elementId: "trip", recordId: role.rawValue, font: font(role),
            sizeInterpolated: false, textColor: dark ? paper : ink, haloColor: dark ? ink : paper,
            haloWidthPt: 1.5, opacity: 1, colorSource: 0, layoutStyle: 0, showsText: true, visible: true,
            textSource: 3, trackingPt: 0, wrapMaxChars: 18, margins: .init(top: 0, left: 0, bottom: 0, right: 0),
            lineHeight: 1.15, secondaryGapPt: 0, haloMaxDistancePt: 5)
    }

    func layout(camera: CameraState, dark: Bool, visibleRect: CGRect? = nil) -> LabelLayoutResult {
        let viewport = CGRect(x: 0, y: 0, width: camera.viewportPt.x, height: camera.viewportPt.y)
        let area = visibleRect.map { viewport.intersection($0) } ?? viewport
        guard area.width > 0, area.height > 0 else { return .init() }
        let styles = [Role.endpoint, .stop, .pass].map { Self.style($0, dark: dark) }
        var result = LabelLayoutResult()
        let limit = max(2, min(64, Int(area.width * area.height / 8_000)))
        var occupied: [Occupied] = []
        occupied.reserveCapacity(limit)
        for name in names {
            let item = name.candidate
            let point = camera.view(item.point)
            let protected = selected && item.role == .endpoint
            guard protected || area.contains(CGPoint(x: point.x, y: point.y)) else { continue }
            result.candidates += 1
            let block = name.block
            var label = StationLabelPlacement(key: "trip:\(item.station)", station: item.station, text: item.text,
                lines: block.lines, anchorMapPoint: item.point, anchor: .right, screenOffset: .zero, size: block.size,
                textStyle: styles[item.role.rawValue], minZoomRank: protected ? -1 : Float(item.role.rawValue),
                box: OrientedBox(center: point, halfExtents: block.size / 2 + Vec2(4, 3)),
                outcome: .success, trigger: .placed)
            if Self.place(&label, point: point, area: area, placed: occupied) {
                occupied.append(Occupied(label, point: point))
                result.stations.append(label)
            } else { result.rejected += 1 }
            if result.stations.count >= limit || result.candidates >= 384 { break }
        }
        return result
    }

    // Keep strings, glyph data and style objects out of the per-anchor
    // collision scan. The point remains the station, even for pinned names.
    private struct Occupied {
        let point: Vec2
        let center: Vec2
        let halfExtents: Vec2

        init(_ label: StationLabelPlacement, point: Vec2) {
            self.point = point
            center = label.box.center
            halfExtents = label.box.halfExtents
        }
    }

    private static func place(_ label: inout StationLabelPlacement, point: Vec2,
                              area: CGRect, placed: [Occupied]) -> Bool {
        let half = label.box.halfExtents
        let dx = half.x + 6, dy = half.y + 6
        let pinned = label.minZoomRank < 0
        // Sharing a few pixels of track does not make two station names
        // distinguishable, even with room to fan their labels out. Preserve
        // the higher-priority anchor until the pinch separates them.
        if !pinned {
            let spacing: Double = label.minZoomRank == Float(Role.pass.rawValue) ? 30 : 20
            for other in placed {
                let delta = point - other.point
                if delta.x * delta.x + delta.y * delta.y < spacing * spacing { return false }
            }
        }
        let x0 = area.minX + half.x, x1 = area.maxX - half.x
        let y0 = area.minY + half.y, y1 = area.maxY - half.y
        guard x1 >= x0, y1 >= y0 else { return false }
        func free(_ center: Vec2) -> Bool {
            !placed.contains { other in
                let gap = center - other.center
                let extent = half + other.halfExtents
                return abs(gap.x) < extent.x && abs(gap.y) < extent.y
            }
        }
        for anchor in LabelAnchor.allCases {
            let offset: Vec2
            switch anchor {
            case .right: offset = Vec2(dx, 0)
            case .left: offset = Vec2(-dx, 0)
            case .top: offset = Vec2(0, -dy)
            case .bottom: offset = Vec2(0, dy)
            case .upperRight: offset = Vec2(dx, -dy)
            case .upperLeft: offset = Vec2(-dx, -dy)
            case .lowerLeft: offset = Vec2(-dx, dy)
            case .lowerRight: offset = Vec2(dx, dy)
            }
            var center = point + offset
            if pinned {
                center = Vec2(min(x1, max(x0, center.x)), min(y1, max(y0, center.y)))
            } else if center.x < x0 || center.x > x1 || center.y < y0 || center.y > y1 { continue }
            guard free(center) else { continue }
            label.anchor = anchor
            label.screenOffset = center - point
            label.box.center = center
            return true
        }
        // Two close terminals at a viewport edge may have identical clamped
        // anchors. Stack the second one directly above or below the first.
        if pinned, let first = placed.first {
            let separation = first.halfExtents.y + half.y + 1
            let y = first.center.y
            let x = min(x1, max(x0, point.x))
            let horizontal = first.halfExtents.x + half.x + 1
            let candidates = [Vec2(x, y + separation), Vec2(x, y - separation),
                              Vec2(first.center.x + horizontal, y), Vec2(first.center.x - horizontal, y)]
            for center in candidates where center.x >= x0 && center.x <= x1
                && center.y >= y0 && center.y <= y1 && free(center) {
                label.box.center = center
                label.screenOffset = center - point
                return true
            }
        }
        return false
    }

    /// Recheck already-measured labels only, keeping the higher-priority name
    /// when a zoom-out closes the gap before the next background pass arrives.
    static func reproject(_ result: LabelLayoutResult, camera: CameraState,
                          visibleRect: CGRect? = nil) -> LabelLayoutResult {
        let viewport = CGRect(x: 0, y: 0, width: camera.viewportPt.x, height: camera.viewportPt.y)
        let area = visibleRect.map { viewport.intersection($0) } ?? viewport
        guard area.width > 0, area.height > 0 else { return .init() }
        var updated = LabelLayoutResult()
        var occupied: [Occupied] = []
        occupied.reserveCapacity(result.stations.count)
        updated.stations.reserveCapacity(result.stations.count)
        for var label in result.stations {
            let point = camera.view(label.anchorMapPoint)
            guard label.minZoomRank < 0 || area.contains(CGPoint(x: point.x, y: point.y)) else { continue }
            if place(&label, point: point, area: area, placed: occupied) {
                occupied.append(Occupied(label, point: point))
                updated.stations.append(label)
            }
        }
        return updated
    }
}
