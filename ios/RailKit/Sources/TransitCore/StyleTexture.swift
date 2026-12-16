import Foundation

// U4 owns this file (CONTRACT §1.1, §2.8).
// Per-tile style texture: `StyleTexture<StylePixel>::_processStylePixelsIfNecessary` @ 0x1cb556a28 and
// `TransitTileData::updateLineStyles` 0x1cb550808–0x1cb550820 (EXACT, HB ch32 §32.12; ×2.5 = HB ch31 §31.3).

extension TileStyleTexture {
    /// Inflation of `VKSharedResources._highInflationAlphaAtlas` (`TileData+0x540`): multiplies `halfWidthRange` only,
    /// never `normalOffsetRange` (EXACT, HB ch32 §32.12, ch31 §31.3).
    static let halfWidthInflation: Float = 2.5

    /// As the shader sees them (pt), hw NOT inflated: `min + Float(byte)/255·ext`.
    public func decoded(row: Int) -> (halfWidth: Float, start: Float, end: Float, middle: Float) {
        let o = row * 8
        func value(_ byte: UInt8, _ min: Float, _ ext: Float) -> Float { min + Float(byte) / 255 * ext }
        return (value(bytes[o], hwMin, hwExt), value(bytes[o + 1], offMin, offExt),
                value(bytes[o + 2], offMin, offExt), value(bytes[o + 3], offMin, offExt))
    }

    /// Per-tile 8-bit quantisation (HB ch32 §32.12, EXACT). Ranges span every pixel of the tile; offsets range over start,
    /// end and middle of all rows together. Texel 0 = (R hw, G start, B end, A middle), texel 1 = colour.
    public static func build(_ pixels: [StylePixel]) -> TileStyleTexture {
        var hwLo = Float.infinity, hwHi = -Float.infinity, offLo = Float.infinity, offHi = -Float.infinity
        for p in pixels {
            hwLo = min(hwLo, p.halfWidth); hwHi = max(hwHi, p.halfWidth)
            offLo = min(offLo, p.start, p.end, p.middle); offHi = max(offHi, p.start, p.end, p.middle)
        }
        if pixels.isEmpty { hwLo = 0; hwHi = 0; offLo = 0; offHi = 0 }
        let hwExt = hwHi - hwLo, offExt = offHi - offLo
        var bytes = [UInt8]()
        bytes.reserveCapacity(pixels.count * 8)
        for p in pixels {
            bytes += [quantise(p.halfWidth, hwLo, hwExt), quantise(p.start, offLo, offExt),
                      quantise(p.end, offLo, offExt), quantise(p.middle, offLo, offExt),
                      p.color.r, p.color.g, p.color.b, p.color.a]
        }
        return TileStyleTexture(pixels: pixels, hwMin: hwLo, hwExt: hwExt, offMin: offLo, offExt: offExt, bytes: bytes,
                                halfWidthRange: Vec2f(hwLo, hwLo + hwExt) * halfWidthInflation,
                                normalOffsetRange: Vec2f(offLo, offLo + offExt))
    }

    /// `byte = UInt8(truncating: Int32((v − min)·255/ext))` in Float (`fcvtzs`); `ext == 0` gives NaN → 0.
    static func quantise(_ v: Float, _ min: Float, _ ext: Float) -> UInt8 {
        let q = (v - min) * 255 / ext
        guard q.isFinite else { return 0 }
        return UInt8(truncatingIfNeeded: Int32(q))
    }
}
