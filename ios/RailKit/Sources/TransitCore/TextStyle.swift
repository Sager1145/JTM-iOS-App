import Foundation

// TextStyle.swift (units TXT / TXT2, CONTRACT-AMENDMENT-3 §17; RE analysis/recon2/TEXT-SPEC.md, R-40, R-39a, R-39b).
// Transit label text styles: VectorKit's own resolved values per exact feature attribute set (R-40), loaded from
// Resources/Style/style.pack (Retina default-65117@2x and 1× default-58550, compiled by tools/build_style_pack.py).
// An element is found by its exact attribute set only (stations: the node attributes; lines: the line attributes plus
// the per-link attributes 65557 / 65562 / 65563 / 65564 / 65591); there is no nearest choice. Per element × period ×
// state × integer zoom the table holds the font key (0x72), size (0x9) and its interpolation flag (0xa), text / halo
// colours (0x73 / 0x74, RGBA16), Increase-Contrast lightness adjustments (0x1e2 / 0x1e3), halo width (0x6d), opacity
// (0x144), colour source (0xd5), layout style (0xa9), text visibility (0x7b), text source (0xd2), tracking (0x77),
// margins (0x99 / 0x9a / 0x9b / 0x9c), label image scale (0x1db), line height (0x192) and the secondary-line gap
// (0x119); plus the wrap width (0x70, R-39a), the line logos (R-39b) and the CJK breaking sets (R-39a).

/// Element kinds: station name and secondary-language line read the station record (component 0 / 13); line names read
/// the transit line record.
public enum TextElementKind: String, Sendable, CaseIterable { case stationName, stationSecondaryText, lineName }

/// Query states (65550 ApplicationState, 65538 selection). `route` exists in the table; the app has no route mode.
public enum TextStyleState: String, Sendable, CaseIterable {
    case browse, featureSelectionSelected = "fsel_sel", featureSelectionUnselected = "fsel_unsel", route

    /// The app's state: Browse has no 65538 branch; Feature Selection splits on selected.
    public init(_ state: ApplicationState, selected: Bool) {
        switch state {
        case .browse: self = .browse
        case .featureSelection: self = selected ? .featureSelectionSelected : .featureSelectionUnselected
        }
    }
}

/// `LabelStyleContext` scale index: small 0 … xxxlarge 5. macOS default medium: MapKit maps GEOMapTextSize 0 → 1
/// (`_mapkit_configureLabelSizesForContentSizeCategory:` @0x1d769ad14); the content size category is ignored.
public enum LabelScaleFactor: Int, Sendable, CaseIterable, Codable {
    case small = 0, medium, large, xlarge, xxlarge, xxxlarge
}

/// `esl::FontKey` (key 0x72), grammar `esl::FontKey::initialize` @0x1cbea7688: leading `%`, then `$` (system UI font),
/// `&` (system font with a name) or `!` (resource font), then comma tokens: design, weight (`esl::toFontWeight`
/// @0x1cbea38ec), `italic`, `width=N`, … A key without `%` is a PostScript font name (logo text layers of the icon pack,
/// e.g. `Futura-Bold`, R-39b §1.3).
public struct FontKey: Hashable, Sendable, CustomStringConvertible {
    public enum Design: String, Sendable { case `default`, rounded, compact, condensed }
    /// `esl::toFontWeight` order; `cgWeight` = `esl::toCGWeight` @0x1cbea3d1c (kCTFontWeight* constants).
    public enum Weight: Int, Sendable, CaseIterable {
        case ultralight = 0, light, thin, regular, medium, semibold, bold, heavy, black
        public var name: String { "\(self)" }
        public var cgWeight: Double {
            switch self {
            case .ultralight: return -0.8
            case .thin: return -0.6
            case .light: return -0.4
            case .regular: return 0
            case .medium: return 0.23
            case .semibold: return 0.3
            case .bold: return 0.4
            case .heavy: return 0.56
            case .black: return 0.62
            }
        }
    }

    public let raw: String
    public let system: Bool
    public let design: Design
    public let weight: Weight
    public let italic: Bool
    /// Named font (key without `%`); nil for `%` keys.
    public let postScriptName: String?

    public init?(_ raw: String) {
        guard !raw.isEmpty else { return nil }
        self.raw = raw
        guard raw.hasPrefix("%") else {
            system = false; design = .default; weight = .regular; italic = false; postScriptName = raw
            return
        }
        guard let kind = raw.dropFirst().first, "$&!".contains(kind) else { return nil }
        system = kind == "$"
        postScriptName = nil
        var design = Design.default, weight = Weight.regular, italic = false
        for token in raw.dropFirst(2).split(separator: ",").map({ $0.lowercased() }) {
            if let d = Design(rawValue: token) { design = d }
            else if let w = Weight.allCases.first(where: { $0.name == token }) { weight = w }
            else if token == "italic" { italic = true }
        }
        self.design = design; self.weight = weight; self.italic = italic
    }

    public var description: String { raw }
}

/// A font key at a size (pt, after the label scale factor). VectorKit lays every label out with the key's CTFont at
/// `TextFont.layoutSize` = 18 pt and scales the glyphs to `size` (R-40 §2.4, `TextDataString::generateGlyphInfos`).
public struct TextFont: Hashable, Sendable {
    public var key: FontKey
    public var size: Double
    public init(key: FontKey, size: Double) { self.key = key; self.size = size }
    /// `TDS+0x78 = 18.0` (`fmov s1,#18.0` @0x1cb79f514): the CTFont size of every transit label (runtime: all 18.0 pt).
    public static let layoutSize = 18.0
}

/// Station text margins in pt, already × LabelImageScale 0x1db (R-39a §1.2: `m = pg × 0x1db`, pg = margin × contentScale).
public struct LabelMargins: Equatable, Sendable {
    public var top: Double, left: Double, bottom: Double, right: Double
    public init(top: Double, left: Double, bottom: Double, right: Double) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }
}

/// One element of a table (the index is only meaningful for that table).
public struct TextStyleElement: Hashable, Sendable {
    public let index: Int
    public let id: String
}

/// Values at one style zoom.
public struct ResolvedTextStyle: Equatable, Sendable {
    public var elementId: String
    public var recordId: Int
    public var font: TextFont               // key 0x72; size = 0x9 (interpolated when 0xa) × min(0x1de, textScale[f])
    public var sizeInterpolated: Bool       // 0xa at the integer zoom
    public var textColor: RGBA8             // 0x73 (Increase Contrast: + 0x1e2), or the line colour (colour source 0 / 3)
    public var haloColor: RGBA8             // 0x74 (Increase Contrast: + 0x1e3)
    public var haloWidthPt: Double          // 0x6d × haloScale[f]
    public var opacity: Double              // 0x144
    public var colorSource: Int             // 0xd5
    public var layoutStyle: Int             // 0xa9 LabelLayoutStyle
    public var showsText: Bool              // layoutStyle includes text (IconWithText, IconWithTextAndGraphicAnnotation, …)
    public var visible: Bool                // 0x7b LabelTextVisibility ≠ 0 (0 = name hidden, R-40 §2.2)
    public var textSource: Int              // 0xd2 LabelTextSource (3 / 4; which string is unresolved, R-40 §5 item 3)
    public var trackingPt: Double           // 0x77, additive advance per glyph index (interpolated like the size)
    public var wrapMaxChars: Int            // 0x70: glyphs per line (stations 15, R-39a §2.1); 0 = no wrapping
    public var margins: LabelMargins        // 0x99 / 0x9a / 0x9b / 0x9c × 0x1db, pt
    public var lineHeight: Double           // 0x192 LabelLineHeight (× font size)
    public var secondaryGapPt: Double       // 0x119 TextElementMarginVertical
    public var haloMaxDistancePt: Double    // N = 5: distance-field range D = N × contentScale px (R-39a §3.1)
    public init(elementId: String, recordId: Int, font: TextFont, sizeInterpolated: Bool, textColor: RGBA8,
                haloColor: RGBA8, haloWidthPt: Double, opacity: Double, colorSource: Int, layoutStyle: Int,
                showsText: Bool, visible: Bool, textSource: Int, trackingPt: Double, wrapMaxChars: Int,
                margins: LabelMargins, lineHeight: Double, secondaryGapPt: Double, haloMaxDistancePt: Double) {
        self.elementId = elementId; self.recordId = recordId; self.font = font
        self.sizeInterpolated = sizeInterpolated; self.textColor = textColor; self.haloColor = haloColor
        self.haloWidthPt = haloWidthPt; self.opacity = opacity; self.colorSource = colorSource
        self.layoutStyle = layoutStyle; self.showsText = showsText; self.visible = visible; self.textSource = textSource
        self.trackingPt = trackingPt; self.wrapMaxChars = wrapMaxChars; self.margins = margins
        self.lineHeight = lineHeight; self.secondaryGapPt = secondaryGapPt; self.haloMaxDistancePt = haloMaxDistancePt
    }

    /// Halo half-width in px as the shader sees it: `0x6d × haloScale × contentScale` clamped to [0, D], D = N × contentScale
    /// (`TextLabelPart::updateWithStyle` 0x1cadff4f4–0x1cadff550, R-39a §3.4).
    public func haloPx(contentScale cs: Double) -> Double {
        min(max(haloWidthPt * cs, 0), (haloMaxDistancePt * cs).rounded(.towardZero))
    }
}

// MARK: - Line logos (R-39b)

/// Logo artwork shape (R-39b §1.3, R-52 #13/#14): Tokyo Metro / Toei letter logo `0x3aa24` (thick ring, white disc),
/// JR code square `0x3aa57` (ring, white inner), JP Toei CJK bus pill `0x30d53` (stretched), plus the 7 non-Tokyo JP
/// `attr 57 = 4` artworks: Osaka/Kyoto/Sapporo Subway solid colored discs (`0x3a996`/`0x3a9c4`/`0x3a9ae`), Nagoya/Sendai
/// thin rings (`0x3a9ee`/`0x3a9c6`), Toei Toden thin ring (`0x3ab3c`), and Sapporo Tram stretched pill (`0x30d40`).
public enum LogoShape: String, Sendable, CaseIterable {
    case letterDisc, codeSquare, pill
    case osakaDisc, kyotoDisc, sapporoSubwayDisc
    case nagoyaRing, sendaiRing, todenRing
    case sapporoTramPill

    /// Whether this shape uses three-part stretched pill masks (`v1`, `v2.l/m/r`, …) rather than fixed `layer0`/`layer1`.
    public var isStretchedPill: Bool { self == .pill || self == .sapporoTramPill }
}

/// R-39b `sizeGroupByZoom` family of a line, from attr 37 (route type) and 57 (label constraint).
public enum LogoFamily: String, Sendable, CaseIterable {
    case bus, ferry, hsr, metro_57_2, metro_57_4, rail_57_2, rail_JR, tram

    /// Route type families as R-40 classes them (`tools/r40_build.py` FAM): metro 0/1/5/6/7/108/116/400–404/405/500/600,
    /// tram 900–906, hsr 101, ferry 4/1000/1200, bus 3/700/800/1800, everything else rail.
    public init(routeType t: Int, attr57: Int?) {
        switch t {
        case 0, 1, 5, 6, 7, 108, 116, 400...405, 500, 600: self = attr57 == 2 ? .metro_57_2 : .metro_57_4
        case 900...906: self = .tram
        case 101: self = .hsr
        case 4, 1000, 1200: self = .ferry
        case 3, 700, 800, 1800: self = .bus
        default: self = attr57 == 2 ? .rail_57_2 : .rail_JR
        }
    }

    /// Artwork the family's logos use (R-39b §1.1 shield table: Tokyo Metro / Toei letters 0x3aa24, JR codes 0x3aa57,
    /// bus 0x30d53). The tram (都電) and rail families take the nearest artwork of their kind: inference, the per-line
    /// artwork id is in the tile's shield table, which the app's package does not carry.
    public var shape: LogoShape {
        switch self {
        case .metro_57_2, .metro_57_4, .tram: return .letterDisc
        case .bus, .ferry: return .pill
        case .hsr, .rail_57_2, .rail_JR: return .codeSquare
        }
    }

    /// Operator-specific artwork dispatch for JP `attr 57 = 4` systems (R-52 Item #14):
    /// Osaka Metro (49=8 `0x3a996`), Kyoto Subway (49=7 `0x3a9c4`), Sapporo Subway (49=3 `0x3a9ae`),
    /// Nagoya Subway (49=6 `0x3a9ee`), Sendai Subway (49=4 `0x3a9c6`), Toei Toden (49=319 `0x3ab3c`),
    /// Sapporo Tram (49=283 `0x30d40`). Falls back to `shape` (Tokyo `0x3aa24`, JR `0x3aa57`, bus `0x30d53`).
    public func shape(operator49 op: Int?) -> LogoShape {
        if let op, self == .metro_57_4 || self == .tram {
            switch op {
            case 8: return .osakaDisc
            case 7: return .kyotoDisc
            case 3: return .sapporoSubwayDisc
            case 6: return .nagoyaRing
            case 4: return .sendaiRing
            case 319: return .todenRing
            case 283: return .sapporoTramPill
            default: break
            }
        }
        return shape
    }
}

/// One pack image of a logo artwork at one (content scale, size group) (R-44 §4, `logo-metrics.json`): a fixed image, or
/// a three-part stretched image (left cap, middle, right cap) whose width follows the text.
public struct LogoVariant: Hashable, Sendable {
    public var chars: Int                   // character count it serves (1, 2, 3; 4 = 4 or more, alternateImageTextLimit 3)
    public var stretched: Bool
    public var widthPx: Int, heightPx: Int  // the pack image (a stretched variant: its sample width)
    public var capsPx: [Int]                // stretched: [left cap, pack middle, right cap] px; fixed: []
    public var paddingPx: Double            // horizontalPadding (stretched: text x)
    public var textXPx: Double              // text x of the R-44 sample, px from the image's left edge
    public var baselinePx: Double           // text baseline, px from the image's BOTTOM edge (CG y-up, R-44 §4)
    public init(chars: Int, stretched: Bool, widthPx: Int, heightPx: Int, capsPx: [Int], paddingPx: Double,
                textXPx: Double, baselinePx: Double) {
        self.chars = chars; self.stretched = stretched; self.widthPx = widthPx; self.heightPx = heightPx
        self.capsPx = capsPx; self.paddingPx = paddingPx; self.textXPx = textXPx; self.baselinePx = baselinePx
    }
}

/// One drawn logo at one size group and the sheet's content scale (R-39b §1.3, R-44 §4). Sizes in px of the sheet's
/// content scale (the IconPack masks are per scale), pt = px / contentScale.
public struct LogoStyle: Hashable, Sendable {
    public var shape: LogoShape
    public var artwork: String              // IconPack data id ("0x3aa24", "0x3aa57", "0x30d4a"): key of the shipped masks
    public var sizeGroup: Int
    public var contentScale: Double         // content scale of the pack images (the sheet's: 1 or 2)
    public var font: TextFont               // the pack's text layer font; size = fontPx / contentScale pt
    public var fontPx: Double               // C6: the CTFont is created at the pack's font size (px)
    public var textColor: RGBA8             // authored sRGB (logos are CPU images, shown at their authored colour, R-44 §4)
    public var outer: RGBA8                 // layer 0: ring / pill fill (line colour when its source is TransitLine)
    public var inner: RGBA8?                // layer 1: white disc / square
    public var variants: [LogoVariant]      // by `chars` ascending
    public init(shape: LogoShape, artwork: String, sizeGroup: Int, contentScale: Double, font: TextFont, fontPx: Double,
                textColor: RGBA8, outer: RGBA8, inner: RGBA8?, variants: [LogoVariant]) {
        self.shape = shape; self.artwork = artwork; self.sizeGroup = sizeGroup; self.contentScale = contentScale
        self.font = font; self.fontPx = fontPx; self.textColor = textColor; self.outer = outer; self.inner = inner
        self.variants = variants
    }

    /// The pack variant for a text of `n` characters (grapheme clusters): `min(n, 4)`, else the nearest smaller one.
    public func variant(characters n: Int) -> LogoVariant {
        let c = min(max(n, 1), 4)
        return variants.last { $0.chars <= c } ?? variants[0]
    }

    /// Image size in px (R-44 §4, verified on 78/78 stretched samples): a stretched variant is
    /// `W = round(advance + 2·horizontalPadding)` px wide; a fixed one is its pack image. `advancePx` = the typographic
    /// advance of the drawn line at `fontPx`.
    public func imagePx(characters n: Int, advancePx: Double) -> (width: Int, height: Int) {
        let v = variant(characters: n)
        guard v.stretched else { return (v.widthPx, v.heightPx) }
        let lr = v.capsPx.count == 3 ? v.capsPx[0] + v.capsPx[2] : 0
        return (max(Int((advancePx + 2 * v.paddingPx).rounded()), lr + 1), v.heightPx)
    }

    /// Image size in pt for `text` whose advance at the pack font (`fontPx`) is `advancePx`.
    public func sizePt(text: String, advancePx: Double) -> Vec2 {
        let s = imagePx(characters: text.count, advancePx: advancePx)
        return Vec2(Double(s.width), Double(s.height)) / contentScale
    }
}

// MARK: - Breaking sets (R-39a §2.2)

/// CJK line-break mode from the label language (`TextDataStringInfo` ctor 0x1cb6a027c–0x1cb6a03b8): zh-Hans 1, ja 2,
/// zh-TW 3, else 0.
public enum BreakMode: Int, Sendable, CaseIterable {
    case latin = 0, zhHans = 1, ja = 2, zhTW = 3
    public init(languageTag tag: String) {
        let t = tag.lowercased()
        if t.hasPrefix("zh-hans") { self = .zhHans }
        else if t.hasPrefix("zh-tw") || t.hasPrefix("zh-hant") { self = .zhTW }
        else if t.hasPrefix("ja") { self = .ja }
        else { self = .latin }
    }
}

/// `getBreakingCharacterSets` per mode: A = no break before (a word starting with one joins the previous; a break is
/// allowed after one), B = no break after.
public struct BreakSets: Sendable {
    public var noBreakBefore: Set<Unicode.Scalar>
    public var noBreakAfter: Set<Unicode.Scalar>
    public init(noBreakBefore: Set<Unicode.Scalar>, noBreakAfter: Set<Unicode.Scalar>) {
        self.noBreakBefore = noBreakBefore; self.noBreakAfter = noBreakAfter
    }
    /// Default (mode 0) sets of the lift, for tests without a table: A = `& - / ‐ – —`, B = ∅.
    public static let latin = BreakSets(noBreakBefore: Set("&-/\u{2010}\u{2013}\u{2014}".unicodeScalars), noBreakAfter: [])
}

// MARK: - Table

public final class TextStyleTable: @unchecked Sendable {
    public static let supportedFormat = "transit-style.text-styles.v2"

    struct Stops<V> {
        var zooms: [Int], values: [V]
        func at(_ z: Int) -> V { values[zooms.lastIndex { $0 <= z }!] }
    }

    struct StateRow {
        var font: Stops<FontKey>, size: Stops<Double>, interp: Stops<Bool>
        var text16: Stops<[UInt16]>, halo16: Stops<[UInt16]>, lumText: Stops<Float>, lumHalo: Stops<Float>
        var haloWidth: Stops<Double>, opacity: Stops<Double>, colorSource: Stops<Int>, layout: Stops<Int>
        var visibility: Stops<Int>, textSource: Stops<Int>, tracking: Stops<Double>
        var marginTop: Stops<Double>, marginLeft: Stops<Double>, marginBottom: Stops<Double>, marginRight: Stops<Double>
        var imageScale: Stops<Double>, lineHeight: Stops<Double>, secondaryGap: Stops<Double>
    }

    public struct Element: Sendable {
        public let id: String
        public let kind: TextElementKind
        public let cls: String
        public let attributes: [Int: Int]      // the exact featureAttributes key
        public let records: [String: Int]      // "light/browse" … → record VectorKit matched
        let rows: [String: Int]

        init(id: String, kind: TextElementKind, cls: String, attributes: [Int: Int],
             records: [String: Int], rows: [String: Int]) {
            self.id = id; self.kind = kind; self.cls = cls; self.attributes = attributes
            self.records = records; self.rows = rows
        }
    }

    struct LogoArtwork {
        var artwork: String, font: FontKey, fontPx: Double, textColor: RGBA8
        var layers: [(fill: RGBA8, lineColour: Bool)], variants: [LogoVariant]
    }

    public let sheet: String
    public let contentScale: Double
    public let elements: [Element]
    private let rows: [StateRow]
    private let index: [TextElementKind: [[Int: Int]: Int]]
    /// `LabelStyleContext` entries +0 (text) and +4 (halo), cstring @0x1cc07068d.
    public let textScale: [Double]
    public let haloScale: [Double]
    public let maxDynamicTextScale: Double     // 0x1de kDefaultLabelMaxDynamicTextScale
    public let textLayouts: Set<Int>
    public let haloMaxDistancePt: Double
    private let wrapMaxChars: [TextElementKind: Int]
    private let logoGroups: [LogoFamily: [String: Stops<Int>]]
    private let logoArtworks: [LogoShape: [Int: LogoArtwork]]
    public let breakSets: [BreakMode: BreakSets]
    /// VectorKit's own colour path output for every (RGBA16, adj) pair of the table (tests only).
    public let icReference: [(rgba16: [UInt16], adjustment: Float, rgba8: RGBA8)]

    init(sheet: String, contentScale: Double, elements: [Element], rows: [StateRow],
         index: [TextElementKind: [[Int: Int]: Int]], textScale: [Double], haloScale: [Double],
         maxDynamicTextScale: Double, textLayouts: Set<Int>, haloMaxDistancePt: Double,
         wrapMaxChars: [TextElementKind: Int], logoGroups: [LogoFamily: [String: Stops<Int>]],
         logoArtworks: [LogoShape: [Int: LogoArtwork]], breakSets: [BreakMode: BreakSets],
         icReference: [(rgba16: [UInt16], adjustment: Float, rgba8: RGBA8)]) {
        self.sheet = sheet; self.contentScale = contentScale
        self.elements = elements; self.rows = rows; self.index = index
        self.textScale = textScale; self.haloScale = haloScale
        self.maxDynamicTextScale = maxDynamicTextScale
        self.textLayouts = textLayouts; self.haloMaxDistancePt = haloMaxDistancePt
        self.wrapMaxChars = wrapMaxChars
        self.logoGroups = logoGroups; self.logoArtworks = logoArtworks
        self.breakSets = breakSets; self.icReference = icReference
    }

    private static func key(_ period: Period, _ state: TextStyleState) -> String {
        (period == .light ? "light/" : "dark/") + state.rawValue
    }

    // MARK: Element lookup (exact attribute set, R-40 §3.1)

    /// The element whose attribute set equals `attributes` exactly; nil when the table has none (no fallback).
    public func element(kind: TextElementKind, attributes: [Int: Int]) -> TextStyleElement? {
        index[kind]?[attributes].map { TextStyleElement(index: $0, id: elements[$0].id) }
    }

    // MARK: Resolve

    /// `z = min(int(styleZoom), 23)` (`LabelTextStyleGroup::update` 0x1cb9b82d8–e4); the size and the tracking (0x77, the
    /// same FontSizeInfo) are sampled at the fractional zoom `clamp(styleZoom, 0, 23)` when 0xa is set
    /// (`FontSizeInfo::update` @0x1cb0d8c08), linear to z+1; size × min(0x1de, textScale[f]); halo width 0x6d ×
    /// haloScale[f]. Line text with colour source 0 or 3 takes the line's colour
    /// (`TransitLineTextLabelPart::textColorForSource` @0x1cb077264). nil when the element lacks the state.
    public func resolve(_ e: TextStyleElement, period: Period, state: TextStyleState, styleZoom: Double,
                        increaseContrast: Bool, scaleFactor: LabelScaleFactor, lineColor: RGBA8?) -> ResolvedTextStyle? {
        let k = Self.key(period, state)
        let el = elements[e.index]
        guard let ri = el.rows[k], let record = el.records[k] else { return nil }
        let row = rows[ri]
        let zc = min(max(styleZoom, 0), 23)
        let z = min(Int(zc), 23)
        let interp = row.interp.at(z)
        func sampled(_ s: Stops<Double>) -> Double {
            let v = s.at(z)
            return interp ? v + (zc - Double(z)) * (s.at(min(z + 1, 23)) - v) : v
        }
        let f = scaleFactor.rawValue
        let source = row.colorSource.at(z)
        var text = Self.rgba8(row.text16.at(z), lumAdjustment: row.lumText.at(z), increaseContrast: increaseContrast)
        if el.kind == .lineName, source == 0 || source == 3, let lineColor { text = lineColor }
        let layout = row.layout.at(z)
        let s = row.imageScale.at(z)
        return ResolvedTextStyle(
            elementId: el.id, recordId: record,
            font: TextFont(key: row.font.at(z), size: sampled(row.size) * min(maxDynamicTextScale, textScale[f])),
            sizeInterpolated: interp, textColor: text,
            haloColor: Self.rgba8(row.halo16.at(z), lumAdjustment: row.lumHalo.at(z), increaseContrast: increaseContrast),
            haloWidthPt: row.haloWidth.at(z) * haloScale[f], opacity: row.opacity.at(z), colorSource: source,
            layoutStyle: layout, showsText: textLayouts.contains(layout), visible: row.visibility.at(z) != 0,
            textSource: row.textSource.at(z), trackingPt: sampled(row.tracking), wrapMaxChars: wrapMaxChars[el.kind]!,
            margins: LabelMargins(top: row.marginTop.at(z) * s, left: row.marginLeft.at(z) * s,
                                  bottom: row.marginBottom.at(z) * s, right: row.marginRight.at(z) * s),
            lineHeight: row.lineHeight.at(z), secondaryGapPt: row.secondaryGap.at(z), haloMaxDistancePt: haloMaxDistancePt)
    }

    /// Logo of a line of `family` at `styleZoom` (R-39b §1.2–§1.4): size group = the family's group at the integer zoom
    /// (`clamp(shieldSize 4 + delta[0xcf], 0, 9)`, resolved per family / state by R-39b); the artwork metrics of that
    /// group at this sheet's content scale; Feature Selection unselected reads the Browse group (R-39b has no such row).
    /// `lineColor` = the line's authored sRGB colour (the CPU tint, R-44 §4). nil when the group has no shipped IconPack
    /// masks (R-44 swept size groups 4–7 only; groups 0–2 have no image at all).
    public func logo(family: LogoFamily, operator49: Int? = nil, state: TextStyleState, styleZoom: Double,
                     lineColor: RGBA8) -> LogoStyle? {
        let z = min(Int(min(max(styleZoom, 0), 23)), 23)
        let byState = logoGroups[family]!
        let stops = byState[state.rawValue] ?? byState[TextStyleState.browse.rawValue]!
        let g = stops.at(z)
        let resolvedShape = family.shape(operator49: operator49)
        guard let art = logoArtworks[resolvedShape]?[g] else { return nil }
        let cs = contentScale
        let colour = { (l: (fill: RGBA8, lineColour: Bool)) in l.lineColour ? lineColor : l.fill }
        return LogoStyle(shape: resolvedShape, artwork: art.artwork, sizeGroup: g, contentScale: cs,
                         font: TextFont(key: art.font, size: art.fontPx / cs), fontPx: art.fontPx, textColor: art.textColor,
                         outer: colour(art.layers[0]), inner: art.layers.count > 1 ? colour(art.layers[1]) : nil,
                         variants: art.variants)
    }

    // MARK: Colour path (`LabelTextStyleGroup::update` 0x1cb9b8834–0x1cb9b8924)

    /// `c = u16 · 0x37800080 (1/65535)`; with Increase Contrast and `adj ≠ 0`: `v = geo::fromLinear<float,4,ColorSpace 5>(c)`
    /// @0x1cafb4374 (HSLuv: hue°, saturation % of the gamut chroma, L, R-40 §2.5), `v.L += adj`, `c = toLinear<5>(v)`
    /// @0x1cafb47c0; `u8 = (int)(c · 255)` (truncating `fcvtzs`). Alpha passes through. Checked against VectorKit's output
    /// for every pair (`icReference`).
    public static func rgba8(_ c16: [UInt16], lumAdjustment adj: Float, increaseContrast: Bool) -> RGBA8 {
        var k: Float = 0
        withUnsafeMutableBytes(of: &k) { $0.storeBytes(of: UInt32(0x37800080), as: UInt32.self) }
        var c = c16.map { Float($0) * k }
        if increaseContrast && adj != 0 {
            let v = HSLuv.fromLinear(Double(c[0]), Double(c[1]), Double(c[2]))
            let o = HSLuv.toLinear(h: v.h, s: v.s, l: v.l + Double(adj))
            c[0] = Float(o.r); c[1] = Float(o.g); c[2] = Float(o.b)
        }
        func u8(_ x: Float) -> UInt8 { UInt8(clamping: Int(x * 255)) }
        return RGBA8(r: u8(c[0]), g: u8(c[1]), b: u8(c[2]), a: u8(c[3]))
    }
}

/// Colour space 5 of `geo::fromLinear` / `toLinear` (see `TextStyleTable.rgba8`): sRGB-primary linear RGB, D65.
enum HSLuv {
    private static let m: [[Double]] = [[3.240969941904521, -1.537383177570093, -0.498610760293],
                                        [-0.96924363628087, 1.87596750150772, 0.041555057407175],
                                        [0.055630079696993, -0.20397695888897, 1.056971514242878]]
    private static let mInv: [[Double]] = [[0.41239079926595, 0.35758433938387, 0.18048078840183],
                                           [0.21263900587151, 0.71516867876775, 0.072192315360733],
                                           [0.019330818715591, 0.11919477979462, 0.95053215224966]]
    private static let refU = 0.19783000664283, refV = 0.46831999493879
    private static let kappa = 903.2962962, epsilon = 0.0088564516          // 0x4461d28f, 0x3c112989

    private static func lightness(y: Double) -> Double { y > epsilon ? 116 * cbrt(y) - 16 : y * kappa }
    private static func y(lightness l: Double) -> Double { l > 8 ? pow((l + 16) / 116, 3) : l / kappa }

    /// Largest chroma inside the RGB cube at (L, H) — the six bound lines.
    private static func maxChroma(l: Double, h: Double) -> Double {
        let sub1 = pow(l + 16, 3) / 1_560_896
        let sub2 = sub1 > epsilon ? sub1 : l / kappa
        let rad = h * .pi / 180
        var best = Double.greatestFiniteMagnitude
        for row in m {
            let (m1, m2, m3) = (row[0], row[1], row[2])
            for t in [0.0, 1.0] {
                let top1 = (284_517 * m1 - 94_839 * m3) * sub2
                let top2 = (838_422 * m3 + 769_860 * m2 + 731_718 * m1) * l * sub2 - 769_860 * t * l
                let bottom = (632_260 * m3 - 126_452 * m2) * sub2 + 126_452 * t
                let len = (top2 / bottom) / (sin(rad) - (top1 / bottom) * cos(rad))
                if len >= 0 { best = min(best, len) }
            }
        }
        return best
    }

    static func fromLinear(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, l: Double) {
        let c = [r, g, b]
        let xyz = mInv.map { row in zip(row, c).reduce(0) { $0 + $1.0 * $1.1 } }
        let l = lightness(y: xyz[1])
        let d = xyz[0] + 15 * xyz[1] + 3 * xyz[2]
        guard d != 0, l != 0 else { return (0, 0, min(max(l, 0), 100)) }
        let u = 13 * l * (4 * xyz[0] / d - refU), v = 13 * l * (9 * xyz[1] / d - refV)
        let chroma = (u * u + v * v).squareRoot()
        var h = atan2(v, u) * 180 / .pi
        h = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        if chroma < 1e-5 { h = 0 }
        let s = (l > 99.999 || l < 1e-5) ? 0 : chroma / maxChroma(l: l, h: h) * 100
        return (h, min(max(s, 0), 100), min(max(l, 0), 100))
    }

    static func toLinear(h: Double, s: Double, l rawL: Double) -> (r: Double, g: Double, b: Double) {
        let l = min(max(rawL, 0), 100)
        if l > 99.9999999 { return (1, 1, 1) }
        if l < 1e-8 { return (0, 0, 0) }
        let chroma = maxChroma(l: l, h: h) / 100 * s
        let rad = h * .pi / 180
        let u = cos(rad) * chroma, v = sin(rad) * chroma
        let y = y(lightness: l)
        let up = u / (13 * l) + refU, vp = v / (13 * l) + refV
        let xyz = [y * 9 * up / (4 * vp), y, y * (12 - 3 * up - 20 * vp) / (4 * vp)]
        let rgb = m.map { row in zip(row, xyz).reduce(0) { $0 + $1.0 * $1.1 } }
        return (rgb[0], rgb[1], rgb[2])
    }
}
