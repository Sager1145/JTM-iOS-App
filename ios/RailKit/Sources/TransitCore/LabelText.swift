import Foundation

// LabelText.swift (unit TXT2, CONTRACT-AMENDMENT-3 §17; RE analysis/recon2/TEXT-SPEC.md §2, §6–§9, R-39a, R-39b, R-40).
// Pure functions: which name a label shows (R-39b), wrapping (R-39a §2.2–§2.3), the text block (§2.4), the station
// text origin (§1.3, collapsed table) and the per-link line attributes (R-40 §2.2).

// MARK: - Names (R-39b §2)

public enum LabelNames {
    /// Languages of the transit tile set (`GEOActiveTileSet.supportedLanguages`, tile set 37, R-39b names.inputs).
    public static let tileSetLanguages = [
        "ar", "bg", "bn", "ca", "cs", "da", "de", "el", "en", "en-AU", "en-GB", "es", "es-MX", "es-US", "et", "fi", "fr",
        "fr-CA", "gu", "he", "hi", "hr", "hu", "id", "it", "ja", "kk", "kn", "ko", "lt", "lv", "mi", "ml", "mr", "ms", "nb",
        "nl", "or", "pa", "pl", "pt", "pt-PT", "ro", "ru", "sk", "sl", "sv", "ta", "te", "th", "tr", "uk", "ur", "vi",
        "zh-Hans", "zh-Hant", "zh-HK"]
    /// Languages the tiles' one English variant (`en-Latn-US`) is listed for (R-39b §2.1, 46 languages; not ja, ko,
    /// zh-Hans, zh-Hant, zh-HK, ru, uk, ar, kk, et, lv).
    public static let englishVariantLanguages: Set<String> = [
        "bg", "bn", "ca", "cs", "da", "de", "el", "en", "es", "fi", "fr", "he", "hi", "hr", "hu", "id", "it", "lt", "ms",
        "nb", "nl", "pl", "pt", "pt-PT", "ro", "sk", "sl", "sv", "ta", "th", "tr", "ur", "vi", "pa", "or", "kn", "mr", "ml",
        "gu", "te", "en-GB", "en-AU", "es-MX", "fr-CA", "es-US", "mi"]

    /// `+[NSLocale mostPreferredLanguageOf:<tile set languages> withPreferredLanguages:<preferred>]`
    /// (`-[GEOActiveTileSet bestLanguageWithOverrideLocale:]` @0x1a90ac790), Foundation's same matching through
    /// `Bundle.preferredLocalizations(from:forPreferences:)`. This Mac (en-US, zh-Hant-US, zh-Hans-US, ja-US) → "en";
    /// ja-JP → "ja".
    public static func tileLanguage(preferredLanguages: [String]) -> String {
        Bundle.preferredLocalizations(from: tileSetLanguages, forPreferences: preferredLanguages).first ?? "en"
    }

    /// The string a label shows with localise-labels on (GEOConfig MapLocalizeLabels = 1 on this Mac): the first variant
    /// whose language list holds the tile language — the English variant, whose list is `englishVariantLanguages`
    /// (the app's `nameEn` stands for it) — else the native name. The language tag goes with it (`en-Latn-US` or the
    /// native `ja-JP`); it selects the CJK break mode, not the font (no `kCTLanguageAttributeName`, R-39b §2.3).
    public static func shown(name: String, nameEn: String, tileLanguage: String) -> (text: String, languageTag: String) {
        if englishVariantLanguages.contains(tileLanguage), !nameEn.isEmpty { return (nameEn, "en-Latn-US") }
        return (name, "ja-JP")
    }
}

// MARK: - Merged line names (MOD-1, not Apple; docs/rebuild-spec/MOD-1-MERGED-LINE-NAMES.md)

extension LabelNames {
    /// Native names remain visible when a publisher spelling or reading is absent.
    public struct Catalog: Sendable {
        let localizedStations: [String: [String: String]]
        let stations: [String: String]
        let lines: [String: String]
        let lineNames: [String: String]

        public init(stations: [String: String], localizedStations: [String: [String: String]], lines: [String: String], lineNames: [String: String]) {
            self.stations = stations
            self.localizedStations = localizedStations
            self.lines = lines
            self.lineNames = lineNames
        }
    }

    static func line(_ member: GraphLine, tileLanguage: String, catalog: Catalog?) -> String {
        let native = member.names["ja"].flatMap { $0.isEmpty ? nil : $0 } ?? member.name
        if let catalog {
            guard tileLanguage == "en" || tileLanguage.hasPrefix("en-") else { return native }
            if member.id.hasPrefix("jp-") { return catalog.lines[member.id] ?? native }
            return catalog.lineNames[native] ?? catalog.lineNames[member.name] ?? native
        }
        let key = englishVariantLanguages.contains(tileLanguage) ? "en" : tileLanguage
        if let value = member.names[key], !value.isEmpty { return value }
        return shown(name: native, nameEn: member.nameEn, tileLanguage: tileLanguage).text
    }

    public static func merged(_ members: [GraphLine], tileLanguage: String, catalog: Catalog? = nil) -> String? {
        let members = members.filter { !$0.isService }
        guard members.count >= 2 else { return nil }
        let latin = englishVariantLanguages.contains(tileLanguage)
        var seen = Set<String>(), names: [String] = []
        for m in members {
            let n = line(m, tileLanguage: tileLanguage, catalog: catalog).trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty, seen.insert(n).inserted { names.append(n) }
        }
        return names.isEmpty ? nil : names.joined(separator: latin ? " \u{00B7} " : "\u{30FB}")
    }
}

extension LabelNames {
    /// L1 (not Apple): the line whose own name a run shows when it is not the combined text: the first rail member of
    /// the run's merge group in Apple's stored line order on the link (`appleOrder`; members it does not list follow in
    /// the given order). nil when the group holds only service records: such a run gets no line label.
    public static func nameLine(of members: [LineIndex], appleOrder: [LineIndex], lines: [GraphLine]) -> LineIndex? {
        let rail = members.filter { !lines[$0].isService }
        return appleOrder.first { rail.contains($0) } ?? rail.first
    }
}

// MARK: - Wrapping (R-39a §2.2–§2.3, `HorizontalTextLabelPart::breakLine` @0x1cbd2a984)

public enum TextWrap {
    private struct Flags { var notB: Bool, notA: Bool, cjk: Bool, space: Bool }

    /// Lines of `text` for `maxChars` glyphs per line (key 0x70; 1 → 18 Latin / 8 CJK; 0 → one line). Glyph = grapheme
    /// cluster. Paragraphs at U+000A break independently.
    /// 1. words at spaces (U+0020, U+2000…U+200B), spaces stripped;
    /// 2. a word whose first glyph is in A (no break before) joins the previous word;
    /// 3. inside a word, break after a glyph in A, and (CJK modes) between j and j+1 when j+1 is not in A, either of the
    ///    two is above U+007F, and j is not in B;
    /// 4. greedy: a line takes the next piece while its glyph span (spaces included) stays ≤ maxChars, and always while
    ///    it has 1–3 glyphs (`mergeWordsToLines` @0x1cbd2a80c);
    /// 5. with ≥ 2 lines and maxChars ≥ 4: the smallest width w ∈ [3, maxChars − 1] whose greedy result has no more
    ///    lines (binary search), balanced lines.
    public static func lines(_ text: String, maxChars raw: Int, mode: BreakMode, sets: BreakSets) -> [String] {
        let maxChars = raw == 1 ? (mode == .latin ? 18 : 8) : raw
        guard maxChars > 0 else { return [text] }
        return text.split(separator: "\n", omittingEmptySubsequences: false).flatMap {
            paragraph(Array($0), maxChars: maxChars, mode: mode, sets: sets)
        }
    }

    private static func paragraph(_ g: [Character], maxChars: Int, mode: BreakMode, sets: BreakSets) -> [String] {
        guard !g.isEmpty else { return [""] }
        let scalars = g.map { $0.unicodeScalars.first! }
        let flags: [Flags] = scalars.indices.map { j in
            let c = scalars[j], p = j > 0 ? scalars[j - 1].value : 0
            return Flags(notB: !sets.noBreakAfter.contains(c), notA: !sets.noBreakBefore.contains(c),
                         cjk: mode != .latin && (c.value > 0x7f || p > 0x7f),
                         space: c.value == 0x20 || (0x2000...0x200b).contains(c.value))
        }
        // 1–2. words [start, end) without their spaces; a word starting with an A glyph joins the previous one.
        var words: [(start: Int, end: Int)] = []
        var j = 0
        while j < g.count {
            if flags[j].space { j += 1; continue }
            let s = j
            while j < g.count && !flags[j].space { j += 1 }
            if !flags[s].notA, !words.isEmpty { words[words.count - 1].end = j } else { words.append((s, j)) }
        }
        guard !words.isEmpty else { return [""] }
        // 3. pieces inside each word.
        var pieces: [(start: Int, end: Int)] = []
        for w in words {
            var s = w.start
            for j in w.start..<(w.end - 1) {
                let a = flags[j], b = flags[j + 1]
                if !a.notA || (b.notA && b.cjk && a.notB) { pieces.append((s, j + 1)); s = j + 1 }
            }
            pieces.append((s, w.end))
        }
        func greedy(_ width: Int) -> [(start: Int, end: Int)] {
            var out: [(start: Int, end: Int)] = []
            var i = 0
            while i < pieces.count {
                let s = pieces[i].start
                var e = pieces[i].end
                i += 1
                while i < pieces.count, (1...3).contains(e - s) || pieces[i].end - s <= width { e = pieces[i].end; i += 1 }
                out.append((s, e))
            }
            return out
        }
        var result = greedy(maxChars)
        if result.count >= 2 && maxChars >= 4 {
            var lo = 3, hi = maxChars - 1, best: Int?
            while lo <= hi {
                let mid = (lo + hi) / 2
                if greedy(mid).count <= result.count { best = mid; hi = mid - 1 } else { lo = mid + 1 }
            }
            if let best { result = greedy(best) }
        }
        return result.map { String(g[$0.start..<$0.end]).trimmingCharacters(in: .whitespaces) }
    }
}

// MARK: - Text block (R-39a §2.4, `HorizontalTextLabelPart::placeLines` 0x1cbd29f48–0x1cbd2a07c)

public enum TextAlignment: Sendable { case left, right, centre }

public struct TextBlock: Equatable, Sendable {
    public var lines: [TextLineLayout]      // relative to the block centre, view pt (y down)
    public var size: Vec2                   // ink box: widest line × (ink top of line 0 … ink bottom of the last line)
    public var bottomInset: Double          // −inkBottom of the last line (`bottomAlignInset`, LayoutState+0x3c)
    public var topLeftInset: Double         // ink top of line 0 − its first glyph's top (+0x34)
    public var topRightInset: Double        // ink top of line 0 − its last glyph's top (+0x38)

    public init(lines: [TextLineLayout], size: Vec2, bottomInset: Double, topLeftInset: Double, topRightInset: Double) {
        self.lines = lines; self.size = size; self.bottomInset = bottomInset
        self.topLeftInset = topLeftInset; self.topRightInset = topRightInset
    }

    /// `pitch = max(maxLineInkHeight + 1 pt, lineHeight × fontSize)` (`+ LabelManager+0xd0` = contentScale px = 1 pt;
    /// 0x192 × font px); baseline of line i `y_i = pitch·(n−1−i) + y0` (y up), `y0 = −½(pitch·(n−1) + inkTop₀ −
    /// inkBottom_last) − inkBottom_last`, so the ink box is centred on 0; `x_i` left / right / centre in the widest line.
    public init(lines texts: [String], metrics: [TextLineMetrics], fontSize: Double, lineHeight: Double,
                alignment: TextAlignment) {
        precondition(!texts.isEmpty && texts.count == metrics.count)
        let n = metrics.count
        let pitch = max((metrics.map { $0.inkTop - $0.inkBottom }.max() ?? 0) + 1, lineHeight * fontSize)
        let top0 = metrics[0].inkTop, bottomLast = metrics[n - 1].inkBottom
        let y0 = -0.5 * (pitch * Double(n - 1) + top0 - bottomLast) - bottomLast
        let W = metrics.map(\.width).max() ?? 0
        lines = zip(texts, metrics).enumerated().map { i, tm in
            let w = tm.1.width
            let x: Double
            switch alignment {
            case .left: x = -W / 2
            case .right: x = W / 2 - w
            case .centre: x = -w / 2
            }
            return TextLineLayout(text: tm.0, x: x, baseline: -(pitch * Double(n - 1 - i) + y0))
        }
        size = Vec2(W, top0 - bottomLast + pitch * Double(n - 1))
        bottomInset = -bottomLast
        topLeftInset = top0 - metrics[0].firstGlyphTop
        topRightInset = top0 - metrics[0].lastGlyphTop
    }

    /// The secondary-language block stacked below the primary with `gapPt` (0x119 TextElementMarginVertical, R-39a §2.7;
    /// stacking direction inference); both keep their alignment, the stack is centred on 0.
    public func stacked(_ secondary: TextBlock, gapPt: Double) -> TextBlock {
        var out = self
        let h = size.y + gapPt + secondary.size.y
        let dyP = -h / 2 + size.y / 2, dyS = h / 2 - secondary.size.y / 2
        let W = max(size.x, secondary.size.x)
        func shift(_ b: TextBlock, _ dy: Double) -> [TextLineLayout] {
            b.lines.map { TextLineLayout(text: $0.text, x: $0.x, baseline: $0.baseline + dy) }
        }
        out.lines = shift(self, dyP) + shift(secondary, dyS)
        out.size = Vec2(W, h)
        out.bottomInset = secondary.bottomInset
        return out
    }
}

// MARK: - Station text origin (R-39a §1.3, `CaptionedIconLabelPart::textOriginOffsetForPosition` @0x1cae00344)

public enum StationTextOrigin {
    /// Lines are left-aligned on the right side, right-aligned on the left side, centred for B / T
    /// (`setTextAlignment` from the align table, 0x1cadff94c–0x1cadff97c).
    public static func alignment(_ p: LabelAnchor) -> TextAlignment {
        switch p {
        case .right, .upperRight, .lowerRight: return .left
        case .left, .upperLeft, .lowerLeft: return .right
        case .top, .bottom: return .centre
        }
    }

    /// Centre of the text block relative to the icon centre, view pt (y down). Type-3 station placements take the
    /// collapsed anchor table `0x1cbfd554c` (`+0x357`): R / TR / BR at the icon's right edge + right margin, L / TL / BL
    /// at its left edge − left margin, both at the icon's vertical centre; T above (+ top margin), B below (+ bottom
    /// margin). Then the align table `0x1cbfd5510` (y up): R / L `−½·bottomInset`; TR / TL `½h − bottomInset`; BR
    /// `−½h + topLeftInset`; BL `−½h + topRightInset`; B `−½h`; T `+½h`; x `±w/2` on the sides.
    public static func offset(position p: LabelAnchor, iconHalf: Double, margins m: LabelMargins, block b: TextBlock) -> Vec2 {
        let w = b.size.x, h = b.size.y
        var ax = 0.0, ay = 0.0, dx = 0.0, dy = 0.0
        switch p {
        case .right, .upperRight, .lowerRight: ax = iconHalf + m.right; dx = w / 2
        case .left, .upperLeft, .lowerLeft: ax = -iconHalf - m.left; dx = -w / 2
        case .top: ay = iconHalf + m.top
        case .bottom: ay = -iconHalf - m.bottom
        }
        switch p {
        case .right, .left: dy = -0.5 * b.bottomInset
        case .upperRight, .upperLeft: dy = h / 2 - b.bottomInset
        case .lowerRight: dy = -h / 2 + b.topLeftInset
        case .lowerLeft: dy = -h / 2 + b.topRightInset
        case .bottom: dy = -h / 2
        case .top: dy = h / 2
        }
        return Vec2(ax + dx, -(ay + dy))
    }
}

// MARK: - Station label sides (R-41)

/// Which sides a station name tries, in which order (R-41 §0, §2.4, §3).
public enum StationLabelSides {
    /// The positions of one station at one tile level.
    public struct Sides: Equatable, Sendable {
        /// Default first, then the alternates (entries equal to an earlier one dropped, as the `CaptionedIconLabelPart`
        /// ctor does).
        public var positions: [LabelAnchor]
        /// True for the tile's type-3 list: directions are map-fixed and turn with the map. False for the style-mask path.
        public var mapFixed: Bool
        public init(positions: [LabelAnchor], mapFixed: Bool) { self.positions = positions; self.mapFixed = mapFixed }
    }

    /// The record's sides at `tileZoom`: the node's list in that level's tile (R-41 §4, per tile zoom); without one, the
    /// style-mask path (R-41 §0 "Style keys"); nil for a complex child without a list, which Maps does not label on its
    /// own (R-41 §2.2).
    public static func sides(_ r: StationRecord, tileZoom: Int) -> Sides? {
        guard r.ownLabel else { return nil }
        if let list = r.labelPlacements[tileZoom], !list.isEmpty { return Sides(positions: unique(list), mapFixed: true) }
        return Sides(positions: maskPath, mapFixed: false)
    }

    /// Style-mask path (`CaptionedIconLabelPart::initAlternatePlacements` @0x1cadfe5b8, R-39a §1.4) with the station
    /// records' masks (every station record, both sheets, all zooms): default from 0xe0 = 17 = R | L, taken as its first
    /// position in `gss::LabelPosition` order (inference: the 0xe0 decoder is not lifted, R-38 §0xe0), then the
    /// candidate order C, B, R, L, T, TR, BR, BL, TL (table 0x1cbfd559a) kept where `mask[p] & 0xe1 & ~mask[current]`,
    /// 0xe1 = 64 = B.
    public static let maskPath: [LabelAnchor] = maskPlacements(defaultMask: 17, alternateMask: 64)

    static func maskPlacements(defaultMask: UInt16, alternateMask: UInt16) -> [LabelAnchor] {
        let all = LabelAnchor.allCases                                  // bit i = position i (mask table 0x1cc1028ca)
        guard let current = all.indices.first(where: { defaultMask & (1 << $0) != 0 }) else { return [] }
        let order: [Int] = [8, 6, 0, 4, 2, 1, 7, 5, 3]                // C, B, R, L, T, TR, BR, BL, TL
        let alternates = order.filter { $0 < all.count && (1 << $0) & alternateMask & ~(1 << current) != 0 }
        return [all[current]] + alternates.map { all[$0] }
    }

    /// Positions in the order one layout pass tries them (`tryAlternatePlacements` @0x1cae112bc, first fit wins, none →
    /// not drawn). `current` = the position the label holds (nil when not placed): at the default or none, the default
    /// then the alternates in list order; at an alternate, the default alone first (`snapToDefaultPlacement`
    /// @0x1cbe1cd34), then the current alternate (it stays while it fits), then the list minus that alternate.
    public static func candidates(_ positions: [LabelAnchor], current: LabelAnchor?) -> [LabelAnchor] {
        guard let d = positions.first, let c = current, c != d, positions.contains(c) else { return positions }
        return unique([d, c] + positions)
    }

    /// Heading byte (`[LabelManager+0x1d0]+0x1d8`, R-41 §2.4): 255 at heading 0, one step = 1/256 turn. Quantised from
    /// the camera heading (clockwise from north) as round(heading · 256 / 360) − 1 (inference, R-41 §8 item 1: the
    /// writer is not lifted; it fits 255 at 0° and the +2-position shift at 90°).
    public static func headingByte(axisX: Vec2) -> UInt8 {
        let heading = atan2(-axisX.y, axisX.x)                          // view y down: axisX = (cos h, −sin h)
        return UInt8(truncatingIfNeeded: Int((heading / (2 * .pi) * 256).rounded()) - 1)
    }

    /// Screen position of a map-fixed direction: `((angle + headingByte + 16) >> 5) & 7`, angle = position · 32
    /// (R-41 §2.4, `+0x358` = 1 for type-3 lists).
    public static func screenPosition(_ p: LabelAnchor, headingByte: UInt8) -> LabelAnchor {
        let angle = LabelAnchor.allCases.firstIndex(of: p)! * 32
        return LabelAnchor.allCases[((angle + Int(headingByte) + 16) >> 5) & 7]
    }

    private static func unique(_ xs: [LabelAnchor]) -> [LabelAnchor] {
        var seen = Set<LabelAnchor>()
        return xs.filter { seen.insert($0).inserted }
    }
}

// MARK: - Per-link line attributes (R-40 §2.2)

extension LabelLines {
    /// The attributes VectorKit adds to a line-name query per link (R-40 §2.2; values captured live, the writer is not
    /// lifted, so their computation here is inference from the names and the captured combinations):
    /// - 65557 TransitLineMergeType = the name line's merge type on the link (segment+0x34: 0 none, 1 same system and
    ///   colour, 2 system threshold, 3 group);
    /// - 65562 TransitLinkVisibleLineCount = drawn slots on the link (0 None, 1 One, 2 Two; 3 for three or more, seen live);
    /// - 65563 TransitLineMultipleSystems = the lines merged into the name line's slot span more than one system;
    /// - 65564 TransitLineMultipleLines = more than one line is merged into the name line's slot;
    /// - 65591 TransitLinkMultipleSystems = the link's drawn slots belong to more than one system.
    /// Runtime combinations (merge, count, multi-system line, multi-line, multi-system link): (0,1,0,0,0), (1,1,0,1,0),
    /// (0,2,0,0,0), (0,2,0,0,1), (0,3,0,0,0).
    public static func linkAttributes(_ l: LinkLayout, nameLine: LineIndex, graph: RailGraph) -> [Int: Int] {
        let rep = l.merge[nameLine]?.representative ?? nameLine
        let members = l.records.filter { $0 == rep || l.merge[$0]?.representative == rep }
        let systems = Set(members.map { graph.lines[$0].system })
        return [65557: Int(l.merge[nameLine]?.mergeType ?? 0),
                65562: min(l.slots.count, 3),
                65563: systems.count > 1 ? 1 : 0,
                65564: members.count > 1 ? 1 : 0,
                65591: Set(l.slots.map { graph.lines[$0].system }).count > 1 ? 1 : 0]
    }
}

// MARK: - Halo (R-39a §3, `GlyphWithNormalHalo`)

public enum LabelHalo {
    /// C7 (R-39a §2.6, R-44 §3): VectorKit rasterises a glyph at `raster = ceil(px/16)·16` px for a font of `px` screen px
    /// and draws it scaled to px, so the atlas has `raster/px` (1 ≤ q < 2) texels per screen px; the vertex halo size is
    /// `h_px · raster/px` texels (runtime: every quad's ratio = 32/px for 16 < px ≤ 32).
    public static func rasterRatio(fontPx px: Double) -> Double {
        guard px > 0 else { return 1 }
        return (px / 16).rounded(.up) * 16 / px
    }

    /// G byte of the RG8 atlas: `s = (2g − 1)·D` texels (`glyphWithNormalHalo_fragment`), s < 0 inside the glyph;
    /// `g = round(255 · (0.5 + 0.5·s/D))`.
    public static func encodeDistance(_ d: Float, inside: Bool, maxTexels D: Float) -> UInt8 {
        let s = (inside ? -1 : 1) * Swift.min(Swift.max(d, 0), D)
        return UInt8(Swift.min(Swift.max((0.5 + 0.5 * s / D) * 255, 0), 255).rounded())
    }

    /// Halo pass alpha factor (`glyphWithNormalHalo_fragment`, isHalo 1): `1 − clamp((|s| − h) / min(2, h), 0, 1)`, s =
    /// signed distance to the glyph edge in px, h = halo px (× the halo colour's alpha and the clip fade by the caller).
    /// A solid outline of half-width h with a linear fall-off over min(2, h) px, no blur.
    public static func alpha(distancePx s: Double, haloPx h: Double) -> Double {
        guard h > 0 else { return 0 }
        return 1 - min(max((abs(s) - h) / min(2, h), 0), 1)
    }

    /// |signed distance| (px) of each texel of an 8-bit coverage mask (row-major, `width` × `height`) to its 50 %
    /// edge, clamped to `maxPx` (D = N × contentScale, `renderer+0x6c`): `SDFGlyphRenderer::renderGlyphImage` @0x1cae134ec
    /// computes a distance transform with diagonal weight √2 (`0x3fb504f3`); here a two-pass chamfer (1, √2) per side,
    /// started sub-texel from the coverage (0.5 − c outside the edge, c − 0.5 inside).
    public static func signedDistance(coverage cov: [UInt8], width w: Int, height h: Int, maxPx: Double) -> [Float] {
        let n = w * h, inf: Float = 1e9
        var out = [Float](repeating: inf, count: n), inn = [Float](repeating: inf, count: n)
        cov.withUnsafeBufferPointer { c8 in
            out.withUnsafeMutableBufferPointer { o in
                inn.withUnsafeMutableBufferPointer { q in
                    for i in 0..<n {
                        let c = Float(c8[i]) / 255
                        if c >= 0.5 { o[i] = 0.5 - c; q[i] = c < 1 ? c - 0.5 : inf } else { q[i] = c - 0.5; o[i] = c > 0 ? 0.5 - c : inf }
                    }
                    chamfer(o, w, h); chamfer(q, w, h)
                }
            }
        }
        let d = Float(maxPx)
        var r = [Float](repeating: 0, count: n)
        cov.withUnsafeBufferPointer { c8 in
            r.withUnsafeMutableBufferPointer { rr in
                for i in 0..<n {
                    let v = c8[i] >= 128 ? inn[i] : out[i]
                    rr[i] = Swift.min(Swift.max(v, 0), d)
                }
            }
        }
        return r
    }

    /// Two-pass chamfer (1, √2) in place (§18: over raw buffers; the same arithmetic and visiting order as before).
    private static func chamfer(_ f: UnsafeMutableBufferPointer<Float>, _ w: Int, _ h: Int) {
        let a: Float = 1, b = Float(2.0.squareRoot())
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                var v = f[i]
                if x > 0 { v = Swift.min(v, f[i - 1] + a) }
                if y > 0 {
                    v = Swift.min(v, f[i - w] + a)
                    if x > 0 { v = Swift.min(v, f[i - w - 1] + b) }
                    if x < w - 1 { v = Swift.min(v, f[i - w + 1] + b) }
                }
                f[i] = v
            }
        }
        for y in stride(from: h - 1, through: 0, by: -1) {
            for x in stride(from: w - 1, through: 0, by: -1) {
                let i = y * w + x
                var v = f[i]
                if x < w - 1 { v = Swift.min(v, f[i + 1] + a) }
                if y < h - 1 {
                    v = Swift.min(v, f[i + w] + a)
                    if x < w - 1 { v = Swift.min(v, f[i + w + 1] + b) }
                    if x > 0 { v = Swift.min(v, f[i + w - 1] + b) }
                }
                f[i] = v
            }
        }
    }
}
