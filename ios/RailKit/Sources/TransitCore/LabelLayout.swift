import Foundation
import simd

// U9 owns this file (CONTRACT §1.1, §2.9; STATIONS-LABELS §2.2; HB ch28 §28.4–28.6; Amendment 1 E-2…E-7, F-3, F-4,
// P-3 / H-15, §2 "Label events", "Name carrier", "Line-label composite").
// One pass = station markers → station names → line names (composite name + logos), one collision set.
// Keys never contain a tile key (F-4): "st:<record id>", "sn:<record id>", "ll:<label line key>:<class>:<block>:<slot>".

/// Fixed-advance measurer for tests: every glyph `advanceEm` × font size wide plus the tracking per glyph index; ink
/// from 0.9 × size above the baseline to 0.3 × size below it (1.2 × size tall), any font key.
public struct FixedAdvanceMeasurer: TextMeasurer {
    public var advanceEm: Double
    public init(advanceEm: Double = 0.6) { self.advanceEm = advanceEm }
    public func line(_ text: String, font: TextFont, trackingPt: Double) -> TextLineMetrics {
        let n = Double(text.count)
        return TextLineMetrics(width: n * font.size * advanceEm + max(0, n - 1) * trackingPt, inkTop: 0.9 * font.size,
                               inkBottom: -0.3 * font.size, firstGlyphTop: 0.9 * font.size, lastGlyphTop: 0.9 * font.size)
    }
    public func advances(of text: String, font: TextFont) -> [(String, Double)] { text.map { (String($0), font.size * advanceEm) } }
}

extension LineLabelPlacement {
    /// Name glyphs in map space for the current scale (HB ch28 §28.5.2: world-bound, re-projected every frame). RoadHiker
    /// walk from `startOffset` (advance·0.5, sample, advance·0.5), backwards when `reversed`; each glyph is displaced by
    /// `lateralOffsetPt` like a ribbon with that offset (E-3), and rotated to its reading direction.
    public func glyphs(mapPointsPerPoint mpp: Double) -> [PlacedGlyph] {
        LabelLayout.glyphs(path: path, cumulative: pathCumulative, from: startOffset, reversed: reversed,
                           advances: advances, lateralPt: lateralOffsetPt, mpp: mpp)
    }
}

public final class LabelLayout: @unchecked Sendable {
    /// Placement flag of the 14 pt guard (HB ch28 §28.5: 12 pt always, 14 pt unless allowShort); source not traced,
    /// default false (STATIONS-LABELS §2.2).
    public var allowShort = false
    /// Display state of a key (the coordinator wires `LabelAnimator.state`). Read for the two display-dependent rules:
    /// a band label that is not hidden keeps its last placement in the collision pass (F-3), and labels not placed this
    /// pass are reported as ghosts while not hidden. Default: every key hidden.
    public var displayState: (String) -> DisplayState = { _ in .hidden }

    private var lastStations: [String: StationLabelPlacement] = [:]     // last placement per station-name key
    private var lastLines: [String: LineLabelPlacement] = [:]           // display placement per line-label key (ping-pong)
    private var lineOwner: [String: String] = [:]                       // line-label key → label line key
    private var previousMarkerKeys: Set<String> = []
    private var previousNameKeys: Set<String> = []
    private var previousLineKeys: Set<String> = []
    private var previousAnchor: [String: LabelAnchor] = [:]           // list position (map-fixed) held per name key (R-41 §3)
    private var levelCache: [String: [UInt8]] = [:]
    private var levelCacheGraph: UInt64?                                // RailGraph.instanceID the cache belongs to (K-3)
    private var overviewCache: (graphID: UInt64, ranked: [StationIndex])?
    private var carrierCache: (graphID: UInt64, carriers: Set<StationIndex>)?
    /// Line-label position maps, one per label feature, kept while the feature is in the pass (R-50, LinePlacer.swift).
    private var placers: [LinePlacerKey: LinePlacer] = [:]

    private let catalog: LabelNames.Catalog?
    public init(catalog: LabelNames.Catalog? = nil) { self.catalog = catalog }

    // MARK: Pass

    public func layout(camera: CameraState, zoom: StyleZoom, lines: [LabelLine], markers: [StationMarker], graph: RailGraph,
                       labelStyle: (LineIndex) -> LineLabelStyle?,       // nil = the line has no style record → no label
                       textStyles: LabelTextStyles, tileLanguage: String, profile: HostLabelProfile,
                       measurer: TextMeasurer, mergedLineNames: Bool = false) -> LabelLayoutResult {
        var result = LabelLayoutResult()
        var events: [(key: String, trigger: LabelTrigger)] = []
        let mpp = camera.mapPointsPerPoint
        let z = zoom.floor
        let viewport = Rect2(minX: 0, minY: 0, maxX: camera.viewportPt.x, maxY: camera.viewportPt.y)
        let pad = profile.collisionPadding / 2
        var occupied = BoxCollider()                                    // grid collider (PERF-014, §18)
        func free(_ boxes: [OrientedBox]) -> Bool { occupied.isFree(boxes) }
        func onScreen(_ boxes: [OrientedBox]) -> Bool {
            boxes.reduce(Rect2.null) { $0.union($1.bounds) }.intersects(viewport)
        }

        // 1. Markers ("st:"): window zone only (Amendment §2 "Label events"); drawn icons are obstacles for every label
        //    (FALLBACK, STATIONS-LABELS §2.2 "marker obstacles").
        var markerKeys = Set<String>()
        for m in markers {
            // Ordinary dots are animated synchronously when their geometry is published.
            // They still reserve collision space for captions.
            if !profile.stationDotsOnly {
                markerKeys.insert(m.key)
                switch m.zone {
                case .inside: events.append((m.key, .placed))
                case .band: events.append((m.key, .zoomBand))
                case .outside: events.append((m.key, .zoomOutside))
                }
            }
            if m.icon != .none {
                let r = Double(m.radiusPx) / camera.contentScale
                occupied.insert(OrientedBox(center: camera.view(Self.iconCentre(m, camera: camera)), halfExtents: Vec2(r, r)))
            }
        }
        for k in previousMarkerKeys.subtracting(markerKeys).sorted() { events.append((k, .zoomOutside)) }
        previousMarkerKeys = markerKeys

        // 2. Station names ("sn:"), name carriers only (H-15); ranked by minZoomRank, then record index (FALLBACK order,
        //    LABEL-008). Band → zoomBand; inside and placed → placed; inside and not placed → unstaged; gone → zoomOutside.
        let carriers = nameCarriers(graph)
        let headingByte = StationLabelSides.headingByte(axisX: camera.axisX)     // R-41 §2.4
        // Phone overviews need names before the desktop icon window opens.
        // Source those captions from the loaded graph and keep the dot pass unchanged.
        let overview = profile.phoneStationLabels && zoom.z < 13
        let overviewStyle = overview ? Self.overviewStyle(period: textStyles.period) : nil
        let budget = max(4, Int(camera.viewportPt.x * camera.viewportPt.y / (z < 8 ? 44000 : z < 11 ? 23000 : 11500)))
        let named: [(StationIndex, StationMarker?)]
        if overview {
            let indexed = Dictionary(markers.map { ($0.station, $0) }, uniquingKeysWith: { a, _ in a })
            // Keep the sort off subsequent pinch frames for this merged tile graph.
            if overviewCache?.graphID != graph.instanceID {
                let ranked = carriers.filter { i in
                    let r = graph.stations[i]
                    return !r.labelSuppressed && r.ownLabel && !r.name.isEmpty
                        && (!r.lines.isEmpty || !r.children.isEmpty)
                }.sorted { i, j in
                    let a = graph.stations[i], b = graph.stations[j]
                    if a.minZoomRank != b.minZoomRank { return a.minZoomRank < b.minZoomRank }
                    let lhs = a.lines.count + a.children.count, rhs = b.lines.count + b.children.count
                    return lhs == rhs ? a.id < b.id : lhs > rhs
                }
                overviewCache = (graph.instanceID, ranked)
            }
            var candidates: [(StationIndex, StationMarker?)] = []
            for i in overviewCache?.ranked ?? [] {
                let r = graph.stations[i]
                guard (r.maxZoomRank == 0 || zoom.z < Double(r.maxZoomRank)),
                      viewport.contains(camera.view(r.point)) else { continue }
                candidates.append((i, indexed[i]))
                if candidates.count >= budget * 12 { break }
            }
            named = candidates
        } else {
            named = markers.filter { carriers.contains($0.station) && $0.zone != .outside }
                .sorted { (graph.stations[$0.station].minZoomRank, $0.station) < (graph.stations[$1.station].minZoomRank, $1.station) }
                .map { ($0.station, $0) }
        }
        var overviewNames = Set<String>()
        var nameKeys = Set<String>()
        var keptStations: [String: StationLabelPlacement] = [:]
        var drawnStationKeys = Set<String>()
        for (station, marker) in named {
            if overview && result.stations.count >= budget { break }
            let record = graph.stations[station]
            let anchorMap = marker.map { Self.iconCentre($0, camera: camera) } ?? record.point
            let iconHalf = Double(marker?.radiusPx ?? 0) / camera.contentScale
            let key = "sn:" + record.id
            nameKeys.insert(key)
            // The caption and the station's own icon are one composite label (`CaptionedIconLabelPart`, R-39a §1.3):
            // the caption is tested against every other box, never against its own icon.
            let ownIcon: Rect2? = marker.flatMap { m in
                guard m.icon != .none else { return nil }
                let c = camera.view(anchorMap), r = iconHalf
                return Rect2(minX: c.x - r, minY: c.y - r, maxX: c.x + r, maxY: c.y + r)
            }
            func captionFree(_ box: OrientedBox) -> Bool { free(ownIcon.map { Self.outside(box, $0) } ?? [box]) }
            if !overview && marker?.zone == .band {
                events.append((key, .zoomBand))
                if displayState(key) != .hidden, var last = lastStations[key] {
                    last.box = Self.stationBox(last, camera: camera, pad: pad)
                    if captionFree(last.box) { occupied.insert(last.box) }
                    last.trigger = .zoomBand
                    result.ghostStations.append(last)
                    keptStations[key] = last
                    drawnStationKeys.insert(key)
                }
                continue
            }
            // Layout style 0xa9 without text (Icon), text visibility 0x7b = 0, no element for the exact attribute set, or a
            // complex child without a placement list (R-41 §2.2, no label of its own): no text, no collision box, no
            // ghost; the name key keeps the icon and dots it draws (D-11): placed on screen, unstaged off screen.
            guard let sides = StationLabelSides.sides(record, tileZoom: graph.tileZoom),
                  let style = overviewStyle ?? marker.flatMap(textStyles.station), style.showsText, style.visible else {
                let onView = viewport.contains(camera.view(anchorMap))
                events.append((key, onView ? .placed : .unstaged))
                if onView { drawnStationKeys.insert(key) } else { result.rejected += 1 }
                continue
            }
            result.candidates += 1
            // Name (R-39b), wrapped lines (R-39a §2), their metrics with tracking 0x77 (R-39a §0).
            let translated = catalog.map { names in
                tileLanguage == "en" || tileLanguage.hasPrefix("en-") ? names.stations[record.name] ?? "" : ""
            } ?? record.nameEn
            let native = catalog?.localizedStations[tileLanguage]?[record.name] ?? record.name
            let shown = LabelNames.shown(name: native, nameEn: translated, tileLanguage: tileLanguage)
            if overview && overviewNames.contains(shown.text) {
                events.append((key, .zoomOutside))
                continue
            }
            let mode = BreakMode(languageTag: shown.languageTag)
            let texts = TextWrap.lines(shown.text, maxChars: style.wrapMaxChars, mode: mode,
                                       sets: textStyles.breakSets[mode] ?? .latin)
            let metrics = texts.map { measurer.line($0, font: style.font, trackingPt: style.trackingPt) }
            let anchorView = camera.view(anchorMap)
            let widest = metrics.map(\.width).max() ?? 0
            let reach = iconHalf + max(style.margins.left, style.margins.right) + widest + style.font.size * Double(texts.count + 1)
            guard viewport.insetBy(-reach).contains(anchorView) else {          // off screen: unstaged
                events.append((key, .unstaged)); result.rejected += 1; continue
            }
            // Positions (R-41): the node's list in this level's tile (default, alternates), first fit wins, none → not
            // drawn; a label at an alternate retries the default alone first. List directions are map-fixed and turn
            // with the map (`anchor` = screen position); the style-mask path is not rotated.
            let order = StationLabelSides.candidates(sides.positions, current: previousAnchor[key])
            var placed: StationLabelPlacement?
            var placedListPosition: LabelAnchor?
            for listPosition in order {
                let a = sides.mapFixed ? StationLabelSides.screenPosition(listPosition, headingByte: headingByte) : listPosition
                let block = TextBlock(lines: texts, metrics: metrics, fontSize: style.font.size, lineHeight: style.lineHeight,
                                      alignment: StationTextOrigin.alignment(a))
                let offset = StationTextOrigin.offset(position: a, iconHalf: iconHalf, margins: style.margins, block: block)
                let box = OrientedBox(center: anchorView + offset, halfExtents: block.size / 2 + Vec2(pad, pad))
                let bounds = box.bounds
                if overview && (bounds.minX < 0 || bounds.minY < 0 || bounds.maxX > viewport.maxX || bounds.maxY > viewport.maxY) { continue }
                if onScreen([box]) && captionFree(box) {
                    placed = StationLabelPlacement(key: key, station: station, text: shown.text, lines: block.lines,
                                                   anchorMapPoint: anchorMap, anchor: a, screenOffset: offset,
                                                   size: block.size, textStyle: style, minZoomRank: record.minZoomRank,
                                                   box: box, outcome: .success, trigger: .placed)
                    placedListPosition = listPosition
                    break
                }
            }
            if let p = placed {
                occupied.insert(p.box)
                events.append((key, .placed))
                result.stations.append(p)
                if overview { overviewNames.insert(shown.text) }
                keptStations[key] = p
                drawnStationKeys.insert(key)
                previousAnchor[key] = placedListPosition
            } else {
                events.append((key, .unstaged))
                result.rejected += 1
            }
        }
        for k in previousNameKeys.subtracting(nameKeys).sorted() { events.append((k, .zoomOutside)) }
        previousNameKeys = nameKeys
        for (key, var last) in lastStations where keptStations[key] == nil && !drawnStationKeys.contains(key)
            && displayState(key) != .hidden {
            last.box = Self.stationBox(last, camera: camera, pad: pad)
            if overview {
                guard free([last.box]), !overviewNames.contains(last.text) else { continue }
                occupied.insert(last.box)
            }
            last.trigger = nameKeys.contains(key) ? .unstaged : .zoomOutside
            result.ghostStations.append(last)
            keptStations[key] = last
        }
        result.ghostStations.sort { $0.key < $1.key }
        lastStations = keptStations
        previousAnchor = previousAnchor.filter { nameKeys.contains($0.key) }

        // 3. Line names ("ll:"): roadMetricsForZ → populateBlocks → updatePlacements → dedupe in the feature's position
        //    map (R-50, LinePlacer.swift) → placementsForRect → staging → collision (HB ch28 §28.5.4).
        let visible = camera.visibleMapRect
        let world = 1 / Geo.worldMapPoints                                             // world per mp
        var lineKeys = Set<String>()
        var keptLines: [String: LineLabelPlacement] = [:]
        /// Candidates of one run (label line × class × text) with `text`: the staged placements, the staging events and
        /// every candidate key. A MOD-1 run exists twice (its own map each), and only one version is committed.
        typealias Run = (staged: [(sort: LineSort, placement: LineLabelPlacement)],
                         events: [(key: String, trigger: LabelTrigger)], keys: [String], owner: String)
        func runSpec(line: LabelLine, ci: Int, cls: LabelClass, style: LineLabelStyle, textStyle: ResolvedTextStyle,
                     text: String, mod1: Bool, cumulative: [Double], blocks: [ClosedRange<Double>],
                     blocked: [Double]) -> LineRunSpec {
            let font = textStyle.font
            let advances = measurer.advances(of: text, font: font).map { ($0.0, $0.1 + textStyle.trackingPt) }
            let nameMetrics = measurer.line(text, font: font, trackingPt: textStyle.trackingPt)
            var logos: [(line: LineIndex, text: String, size: Vec2, style: LogoStyle)] = []
            if !profile.stationDotsOnly && style.shields && z >= style.shieldMinZoom {                             // E-4
                var seen = Set<String>()
                for l in cls.lines {
                    guard let badge = graph.lines[l].badge, let logo = textStyles.logo(l),
                          seen.insert(badge).inserted else { continue }
                    // R-44 §4 (C5): the pack variant of the badge's character count; a stretched variant is
                    // round(advance + 2·padding) px wide, a fixed one its image.
                    let size = logo.sizePt(text: badge, advancePx: measurer.logoAdvancePx(badge, font: logo.font.key,
                                                                                     fontPx: logo.fontPx))
                    logos.append((l, badge, size, logo))
                }
            }
            let u = LabelLines.worldPerLabelPoint(z: z)
            let spacing = LabelLines.roadMetrics(z: z, viewportPt: camera.viewportPt, spacingPt: style.spacing)
            let wName = advances.reduce(0) { $0 + $1.1 }
            let probe = Self.composite(nameWidth: wName, shieldWidths: logos.map(\.size.x),
                                       nameShieldGap: Double(style.nameShieldGap), shieldGap: Double(style.shieldGap),
                                       justification: .centre)
            return LineRunSpec(line: line, ci: ci, cls: cls, style: style, textStyle: textStyle, text: text, mod1: mod1,
                               cumulative: cumulative, blocks: blocks, blocked: blocked, advances: advances,
                               nameHeight: nameMetrics.inkTop - nameMetrics.inkBottom, logos: logos, wName: wName,
                               total: probe.total, spacing: spacing,
                               pitch: spacing + probe.total * u,                       // I-20: foot = composite length
                               margin: 10 * u,                                         // m = 10 pt (EXACT)
                               u: u, placer: LinePlacerKey(feature: line.featureKey, members: cls.nameMembers, mod1: mod1))
        }
        /// The run's proposals in `updatePlacements` order (block → start, end, k = 1…M−1), before any view test.
        func proposals(_ s: LineRunSpec) -> [LinePositionCandidate] {
            var out: [LinePositionCandidate] = []
            let compositeWorld = s.total * s.u
            // R-50 §8.2: transit names are RoadPositionType 2 (shieldWithText) when shields are visible with text
            // (type-3 records at z ≥ 13, 0xd2 = 4), and RoadPositionType 1 (text) otherwise.
            let positionType: RoadPositionType = s.logos.isEmpty ? .text : .shieldWithText
            let textIndex = s.cls.lines.first ?? -1
            for (bi, b) in s.blocks.enumerated() {
                let len = b.upperBound - b.lowerBound
                if len < compositeWorld { continue }                                   // e+0x40 → composite length (I-20)
                // Lattice gate, phase 0 at the label line's start (I-20).
                if !(b.lowerBound <= 0 && 0 <= b.upperBound),
                   Int(b.lowerBound / s.spacing) == Int(b.upperBound / s.spacing) { continue }
                for c in LabelLines.lattice(blockLength: len, pitch: s.pitch, endMargin: s.margin) {
                    let d = (b.lowerBound + c.distance) / world                        // mp along the path
                    out.append(LinePositionCandidate(
                        key: "ll:\(s.line.key):\(s.ci):\(bi):" + Self.slotName(c) + (s.mod1 ? ":m1" : ""),
                        line: s.line.key, path: s.line.points, cumulative: s.cumulative, blocked: s.blocked, distance: d,
                        point: Polyline.sample(s.line.points, cumulative: s.cumulative, at: d).point,
                        positionType: positionType, textIndex: textIndex,
                        justification: c.justification, rank: c.rank, span: len, blockIndex: bi, k: c.k, m: c.m,
                        proposerClass: s.ci))
                }
            }
            return out
        }
        /// Stages one accepted position with the text of run `s` (view test = `placementsForRect`).
        func stagePosition(_ p: LinePlacer.Position, _ s: LineRunSpec, into run: inout Run) {
            let reach = Rect2(minX: visible.minX - s.total * mpp, minY: visible.minY - s.total * mpp,
                              maxX: visible.maxX + s.total * mpp, maxY: visible.maxY + s.total * mpp)
            guard reach.contains(p.point) else { return }
            run.keys.append(p.key)
            let parts = Self.composite(nameWidth: s.wName, shieldWidths: s.logos.map(\.size.x),
                                       nameShieldGap: Double(s.style.nameShieldGap), shieldGap: Double(s.style.shieldGap),
                                       justification: p.justification)
            let st = Self.stage(path: p.path, cumulative: p.cumulative, anchor: p.distance, advances: s.advances.map(\.1),
                                nameStart: parts.nameStart, total: parts.total, camera: camera,
                                blocked: p.blocked, allowShort: allowShort)
            switch st.outcome {
            case .success:
                let geo = Self.geometry(path: p.path, cumulative: p.cumulative, anchor: p.distance, reversed: st.reversed,
                                        nameStart: parts.nameStart, advances: s.advances, nameHeight: s.nameHeight,
                                        shieldsStart: parts.shieldsStart, logos: s.logos,
                                        shieldGap: Double(s.style.shieldGap), cls: s.cls, camera: camera, pad: pad)
                var placement = LineLabelPlacement(
                    key: p.key, feature: s.line.featureKey, classLines: s.cls.lines, text: s.text, textStyle: s.textStyle,
                    path: p.path, pathCumulative: p.cumulative, startOffset: geo.startOffset,
                    lateralOffsetPt: s.cls.lateralOffsetPt, advances: s.advances, reversed: st.reversed,
                    blockIndex: p.blockIndex, k: p.k, m: p.m, rank: p.rank, justification: p.justification,
                    boxes: geo.boxes, shields: geo.shields, outcome: .success, trigger: .placed)
                placement.mod1 = s.mod1
                run.staged.append((LineSort(rank: p.rank, line: p.line, cls: s.ci, block: p.blockIndex,
                                            distance: p.distance), placement))
            case .stagingFailed, .hikerFail:                                   // K-1: hide now, no earlier placement is reused
                run.events.append((p.key, .layoutFailed))
            case .glyphBend, .other0x13:
                run.events.append((p.key, .bendRejected))
            }
        }
        var specs: [LineRunSpec] = []
        for line in lines where line.points.count >= 2 {
            let cumulative = Polyline.cumulative(line.points)                          // mp
            let levels = curvatureLevels(line, graph: graph)
            let blocks = LabelLines.blocks(cumulative: cumulative.map { $0 * world }, levels: levels, z: z,
                                           minLength: 0.01 * pow(2.0, -Double(z)))     // (double)0.01f in the engine
            let blocked = levels.indices.filter { Int(levels[$0]) > z }.map { cumulative[$0] }
            for (ci, cls) in line.classes.enumerated() {
                // Text style of the exact key: the name line's attributes + its per-link attributes (R-40); 0x7b = 0
                // hides the name (and its logos with it, the composite is one label).
                guard let nameLine = cls.lines.first, let style = labelStyle(nameLine), z >= style.nameMinZoom,
                      let textStyle = textStyles.line(nameLine, cls.linkAttributes), textStyle.visible else { continue }
                // L1: the text names only rail lines; a run whose merge group holds none has no line label.
                guard let textLine = cls.nameLine else { continue }
                let gl = graph.lines[textLine]
                let appleText = LabelNames.line(gl, tileLanguage: tileLanguage, catalog: catalog)
                let merged = mergedLineNames
                    ? LabelNames.merged(cls.nameMembers.map { graph.lines[$0] }, tileLanguage: tileLanguage, catalog: catalog) : nil
                specs.append(runSpec(line: line, ci: ci, cls: cls, style: style, textStyle: textStyle,
                                     text: merged ?? appleText, mod1: merged != nil,
                                     cumulative: cumulative, blocks: blocks, blocked: blocked))
            }
        }
        // One position map per label feature (R-50): proposals of all its runs in run order, then the map's dedupe.
        var order: [LinePlacerKey] = []
        var byPlacer: [LinePlacerKey: (specs: [Int], candidates: [LinePositionCandidate])] = [:]
        for (i, s) in specs.enumerated() {
            if byPlacer[s.placer] == nil { order.append(s.placer); byPlacer[s.placer] = ([], []) }
            byPlacer[s.placer]!.specs.append(i)
            byPlacer[s.placer]!.candidates += proposals(s)
        }
        var built = [Run](repeating: ([], [], [], ""), count: specs.count)
        for (i, s) in specs.enumerated() { built[i].owner = s.line.key }
        var livePlacers: [LinePlacerKey: LinePlacer] = [:]
        struct RunKey: Hashable { var line: String; var cls: Int }
        for key in order {
            let group = byPlacer[key]!
            let first = specs[group.specs[0]]
            var paths: [String: (path: [Vec2], cumulative: [Double], blocked: [Double])] = [:]
            var specOfRun: [RunKey: Int] = [:]
            for i in group.specs {
                paths[specs[i].line.key] = (specs[i].line.points, specs[i].cumulative, specs[i].blocked)
                let rk = RunKey(line: specs[i].line.key, cls: specs[i].ci)
                if specOfRun[rk] == nil { specOfRun[rk] = i }
            }
            let placer = placers[key] ?? LinePlacer()
            livePlacers[key] = placer
            let accepted = placer.update(z: z, lines: paths, candidates: group.candidates,
                                         mergeRadius: 15 * first.u / world,             // RoadMetricsEntry+0x30 = u·15
                                         spacingRadius: first.spacing / world)          // RoadMetricsEntry+0x00 = S
            for p in accepted {
                let si = specOfRun[RunKey(line: p.proposer, cls: p.proposerClass)] ?? group.specs[0]
                stagePosition(p, specs[si], into: &built[si])
            }
        }
        placers = livePlacers                                   // a feature absent from the pass releases its map
        // A shared run has one complete name. Collision must never silently
        // turn it into a different single-line label.
        for chosen in built {
            for k in chosen.keys { lineKeys.insert(k); lineOwner[k] = chosen.owner }
            result.candidates += chosen.keys.count
            events += chosen.events
        }
        var drawnLineKeys = Set<String>()
        for (_, var p) in built.flatMap({ $0.staged }).sorted(by: { $0.sort < $1.sort }) {
            let boxes = p.boxes + p.shields.map(\.box)
            let placed = onScreen(boxes) && occupied.isFree(boxes)
            if placed {
                occupied.insert(boxes)
                p.trigger = .placed
            }
            if placed {
                events.append((p.key, .placed))
                result.lineLabels.append(p)
                drawnLineKeys.insert(p.key)
                keptLines[p.key] = p
            } else {
                events.append((p.key, .unstaged))
                result.rejected += 1
            }
        }
        let presentLines = Set(lines.map(\.key))
        for k in previousLineKeys.subtracting(lineKeys).sorted() {
            events.append((k, lineOwner[k].map(presentLines.contains) == true ? .unstaged : .layoutFailed))
        }
        previousLineKeys = lineKeys
        // Ghosts: a label that is not drawn this pass but is not yet hidden keeps its last drawn placement (K-1).
        for (key, var last) in lastLines where !drawnLineKeys.contains(key) && displayState(key) != .hidden {
            if lineKeys.contains(key) { last.trigger = .unstaged }
            result.ghostLineLabels.append(last)
            keptLines[key] = last
        }
        result.ghostLineLabels.sort { $0.key < $1.key }
        lastLines = keptLines
        lineOwner = lineOwner.filter { lastLines[$0.key] != nil || lineKeys.contains($0.key) }

        result.events = events
        return result
    }

    private static func overviewStyle(period: Period) -> ResolvedTextStyle {
        let ink = RGBA8(r: 35, g: 44, b: 58, a: 255)
        let paper = RGBA8(r: 255, g: 255, b: 255, a: 255)
        return ResolvedTextStyle(elementId: "phoneStation", recordId: 0,
            font: TextFont(key: FontKey("%$medium")!, size: 12), sizeInterpolated: false,
            textColor: period == .dark ? paper : ink, haloColor: period == .dark ? ink : paper,
            haloWidthPt: 1.5, opacity: 1, colorSource: 0, layoutStyle: 1, showsText: true, visible: true,
            textSource: 3, trackingPt: 0, wrapMaxChars: 15,
            margins: LabelMargins(top: 4, left: 4, bottom: 4, right: 4), lineHeight: 1.2,
            secondaryGapPt: 0, haloMaxDistancePt: 5)
    }

    // MARK: Name carrier (H-15)

    private func nameCarriers(_ graph: RailGraph) -> Set<StationIndex> {
        let id = graph.instanceID
        if let c = carrierCache, c.graphID == id { return c.carriers }
        let c = StationLayout.nameCarriers(graph: graph)
        carrierCache = (id, c)
        return c
    }

    // MARK: Line-label composite (Amendment §2, E-4; EXACT `LineTextWithAuxLabelPart::updateLayoutOffsets`)

    /// Reading-direction offsets (pt) from the placement anchor: `total = wName + (logos ? gap + wAux : 0)`,
    /// `wAux = Σ wLogo + (n − 1)·shieldGap`; anchor `start → 0`, `centre → −total/2`, `end → −total`; the name first,
    /// the logos at `nameStart + wName + gap`.
    static func composite(nameWidth: Double, shieldWidths: [Double], nameShieldGap: Double, shieldGap: Double,
                          justification: Justification) -> (total: Double, nameStart: Double, shieldsStart: Double, wAux: Double) {
        let wAux = shieldWidths.isEmpty ? 0 : shieldWidths.reduce(0, +) + Double(shieldWidths.count - 1) * shieldGap
        let total = nameWidth + (shieldWidths.isEmpty ? 0 : nameShieldGap + wAux)
        let start: Double
        switch justification {
        case .start: start = 0
        case .centre: start = -total / 2
        case .end: start = -total
        }
        return (total, start, start + nameWidth + nameShieldGap, wAux)
    }

    // MARK: Staging (`placeGlyphsOnRoadPath`, HB ch28 §28.5, §28.5.1, §28.5.3 step 4; E-6)

    /// `path` / `cumulative` / `anchor` in mp; `advances`, `nameStart`, `total` in pt (reading direction).
    /// Guards, each giving `.stagingFailed` (K-1: the engine's code is not lifted, so the trigger is `layoutFailed`, action 2;
    /// 0x65 / 0x66 are alternate-placement codes, not modelled, D-26): remaining path `< 12` pt, `< 14` pt without
    /// allowShort, zero mean direction, a glyph past the path end. Reversed iff the advance-weighted mean reading
    /// direction has `dot(·, screen +x) < 0` (E-6, I-22); a vertex with curvature byte `> z` inside the span → 0x0d (hiker invalid);
    /// glyph-to-glyph bend → 0x12; else 0x25.
    static func stage(path: [Vec2], cumulative: [Double], anchor d: Double, advances: [Double], nameStart: Double,
                      total: Double, camera: CameraState, blocked: [Double], allowShort: Bool)
        -> (outcome: LabelOutcome, reversed: Bool) {
        let mpp = camera.mapPointsPerPoint
        let length = cumulative.last ?? 0
        let start = d + nameStart * mpp                                               // forward reading start
        let remaining = (length - max(0, start)) / mpp
        if remaining < 12 { return (.stagingFailed, false) }
        if remaining < 14 && !allowShort { return (.stagingFailed, false) }
        var mean = Vec2(0, 0), s = start
        for a in advances {
            let t = Polyline.sample(path, cumulative: cumulative, at: s + a * mpp / 2).tangent
            mean += viewDirection(t, camera) * a
            s += a * mpp
        }
        if mean.length < 1e-9 { return (.stagingFailed, false) }
        let reversed = mean.x < 0
        let a0 = reversed ? d - (nameStart + total) * mpp : d + nameStart * mpp       // composite span in path order
        let a1 = a0 + total * mpp
        if a0 < 0 || a1 > length { return (.stagingFailed, reversed) }
        if blocked.contains(where: { $0 > a0 && $0 < a1 }) { return (.hikerFail, reversed) }
        let glyphs = Self.glyphs(path: path, cumulative: cumulative,
                                 from: reversed ? d - nameStart * mpp : d + nameStart * mpp, reversed: reversed,
                                 advances: advances.map { ("", $0) }, lateralPt: 0, mpp: mpp)
        let dirs = glyphs.map { viewDirection(Vec2(cos($0.mapAngle), sin($0.mapAngle)), camera) }
        return (bendOutcome(dirs), reversed)
    }

    /// Finished-run bend check (EXACT, HB ch28 §28.5.3 step 4): `minDot = max(0, min dot(dir_i, dir_i+1))`,
    /// `thr = count < 4 ? 0.8 : 0.6`; `minDot < thr` → 0x12. Directions are unit vectors.
    static func bendOutcome(_ directions: [Vec2]) -> LabelOutcome {
        guard directions.count >= 2 else { return .success }
        var minDot = Double.infinity
        for i in 1..<directions.count { minDot = min(minDot, simd_dot(directions[i - 1], directions[i])) }
        let thr: Float = directions.count < 4 ? 0.8 : 0.6
        return Float(max(0, minDot)) < thr ? .glyphBend : .success
    }

    /// RoadHiker walk (advance·0.5, sample, advance·0.5) from path distance `s0` (mp), backwards when `reversed`; each
    /// glyph displaced by `lateralPt` along the right of the path direction (ribbon sign convention, E-3) and rotated to
    /// its reading direction (map space).
    static func glyphs(path: [Vec2], cumulative: [Double], from s0: Double, reversed: Bool, advances: [(String, Double)],
                       lateralPt: Double, mpp: Double) -> [PlacedGlyph] {
        var s = s0
        let sign = reversed ? -1.0 : 1.0
        return advances.map { g, a in
            s += sign * a * 0.5 * mpp
            let (p, t) = Polyline.sample(path, cumulative: cumulative, at: s)
            s += sign * a * 0.5 * mpp
            let read = t * sign
            return PlacedGlyph(text: g, mapPoint: p + t.perpendicular * (lateralPt * mpp), mapAngle: atan2(read.y, read.x))
        }
    }

    /// Glyph and logo footprints of a staged composite (view pt) and the world-bound logo placements; each logo sits at
    /// its own line's offset (STATIONS-LABELS §2.2 `ShieldPlacement`, `LabelManager+0xd0` taken as 1).
    private static func geometry(path: [Vec2], cumulative: [Double], anchor d: Double, reversed: Bool, nameStart: Double,
                                 advances: [(String, Double)], nameHeight: Double, shieldsStart: Double,
                                 logos: [(line: LineIndex, text: String, size: Vec2, style: LogoStyle)], shieldGap: Double, cls: LabelClass,
                                 camera: CameraState, pad: Double)
        -> (startOffset: Double, boxes: [OrientedBox], shields: [ShieldPlacement]) {
        let mpp = camera.mapPointsPerPoint
        let sign = reversed ? -1.0 : 1.0
        let startOffset = d + sign * nameStart * mpp
        let glyphs = Self.glyphs(path: path, cumulative: cumulative, from: startOffset, reversed: reversed,
                                 advances: advances, lateralPt: cls.lateralOffsetPt, mpp: mpp)
        let boxes = zip(glyphs, advances).map { g, a in glyphBox(g, width: a.1, height: nameHeight, camera: camera, pad: pad) }
        var shields: [ShieldPlacement] = []
        var r = shieldsStart
        for logo in logos {
            let (p, t) = Polyline.sample(path, cumulative: cumulative, at: d + sign * (r + logo.size.x / 2) * mpp)
            let read = t * sign
            let centre = p + t.perpendicular * ((cls.shieldOffsetsPt[logo.line] ?? cls.lateralOffsetPt) * mpp)
            let angle = atan2(read.y, read.x)
            let half = logo.size / 2
            let v = viewDirection(read, camera)
            shields.append(ShieldPlacement(line: logo.line, text: logo.text, centerMapPoint: centre, mapAngle: angle,
                                           halfExtents: half, box: OrientedBox(center: camera.view(centre),
                                                                               halfExtents: half + Vec2(pad, pad),
                                                                               angle: atan2(v.y, v.x)),
                                           style: logo.style))
            r += logo.size.x + shieldGap
        }
        return (startOffset, boxes, shields)
    }

    private static func glyphBox(_ g: PlacedGlyph, width: Double, height: Double, camera: CameraState, pad: Double) -> OrientedBox {
        let v = viewDirection(Vec2(cos(g.mapAngle), sin(g.mapAngle)), camera)
        return OrientedBox(center: camera.view(g.mapPoint), halfExtents: Vec2(width / 2, height / 2) + Vec2(pad, pad),
                           angle: atan2(v.y, v.x))
    }

    // MARK: Helpers

    /// View-space direction of a map-space direction.
    static func viewDirection(_ t: Vec2, _ camera: CameraState) -> Vec2 {
        camera.axisX * t.x + Vec2(-camera.axisX.y, camera.axisX.x) * t.y
    }

    /// Icon centre in mp: anchor + centerDirection·centerPx (px → pt → mp).
    static func iconCentre(_ m: StationMarker, camera: CameraState) -> Vec2 {
        let d = Vec2(Double(m.centerDirection.x), Double(m.centerDirection.y))
        return m.anchor + d * (Double(m.centerPx) / camera.contentScale * camera.mapPointsPerPoint)
    }

    /// The parts of an axis-aligned caption box outside its own icon rectangle `icon` (≤ 4 boxes, kept 1e-6 pt clear of
    /// the icon so the inclusive collider test does not touch it); the box itself when it does not meet the icon. Other
    /// boxes lying wholly inside the own icon's area are therefore not seen (only a co-located icon can be there).
    static func outside(_ b: OrientedBox, _ icon: Rect2) -> [OrientedBox] {
        let r = b.bounds
        guard b.angle == 0, r.intersects(icon) else { return [b] }
        let e = 1e-6
        func box(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> OrientedBox? {
            x1 > x0 && y1 > y0 ? OrientedBox(center: Vec2((x0 + x1) / 2, (y0 + y1) / 2), halfExtents: Vec2((x1 - x0) / 2, (y1 - y0) / 2)) : nil
        }
        let mx0 = max(r.minX, icon.minX - e), mx1 = min(r.maxX, icon.maxX + e)
        return [box(r.minX, r.minY, icon.minX - e, r.maxY), box(icon.maxX + e, r.minY, r.maxX, r.maxY),
                box(mx0, r.minY, mx1, icon.minY - e), box(mx0, icon.maxY + e, mx1, r.maxY)].compactMap { $0 }
    }

    private static func stationBox(_ p: StationLabelPlacement, camera: CameraState, pad: Double) -> OrientedBox {
        OrientedBox(center: camera.view(p.anchorMapPoint) + p.screenOffset, halfExtents: p.size / 2 + Vec2(pad, pad))
    }

    /// Key part of a lattice slot: "s" / "e" for the justified candidates, the reduced fraction k/M for a centre, so a
    /// name keeps its key while the subdivision deepens with zoom (F-4).
    private static func slotName(_ c: LabelLines.LatticeCandidate) -> String {
        switch c.justification {
        case .start: return "s"
        case .end: return "e"
        case .centre:
            var a = c.k, b = c.m
            while b != 0 { (a, b) = (b, a % b) }
            return "\(c.k / a)/\(c.m / a)"
        }
    }

    /// Curvature bytes of a label line, per link (K-3: the level's polyline; points relative to the link's first point in
    /// units of 2⁻¹⁵ world, the unit of `curvatureLevels` at every level; each link's endpoints are 0, as each
    /// `createLists` call forces them), joined like `LabelLine.points`.
    func curvatureLevels(_ line: LabelLine, graph: RailGraph) -> [UInt8] {
        let id = graph.instanceID
        if levelCacheGraph != id { levelCache = [:]; levelCacheGraph = id }
        let cacheKey = line.key + "#\(line.links.count)#\(line.points.count)"
        if let c = levelCache[cacheKey] { return c }
        var out: [UInt8] = []
        let unit = TileKey.size(zoom: 15)
        for k in line.links {
            let pts = graph.links[k].mapPoints
            let levels = LabelLines.curvatureLevels(pts.map { ($0 - pts[0]) / unit })
            out += out.isEmpty ? levels : Array(levels.dropFirst())
        }
        if out.count != line.points.count { out = [UInt8](repeating: 0, count: line.points.count) }
        levelCache[cacheKey] = out
        return out
    }
}

/// What one run (label line × class × text) needs to propose and stage names: text metrics, logos, lattice pitch, and
/// the position map it feeds. Lengths: `spacing`, `margin`, `u` in world units; `total`, `wName` in pt.
struct LineRunSpec {
    var line: LabelLine
    var ci: Int
    var cls: LabelClass
    var style: LineLabelStyle
    var textStyle: ResolvedTextStyle
    var text: String
    var mod1: Bool
    var cumulative: [Double]
    var blocks: [ClosedRange<Double>]
    var blocked: [Double]
    var advances: [(String, Double)]
    var nameHeight: Double
    var logos: [(line: LineIndex, text: String, size: Vec2, style: LogoStyle)]
    var wName: Double
    var total: Double
    var spacing: Double
    var pitch: Double
    var margin: Double
    var u: Double
    var placer: LinePlacerKey
}

/// Collision order of line-label candidates: ascending rank, then deterministic host tie-breaks (FALLBACK).
struct LineSort: Comparable {
    var rank: Int, line: String, cls: Int, block: Int, distance: Double
    static func < (a: LineSort, b: LineSort) -> Bool {
        (a.rank, a.line, a.cls, a.block, a.distance) < (b.rank, b.line, b.cls, b.block, b.distance)
    }
}
