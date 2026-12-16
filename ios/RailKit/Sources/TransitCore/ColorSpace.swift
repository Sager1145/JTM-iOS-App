import Foundation

// Colour pipeline (R-42 B1, Sweep A4/A5, R-44 §8; CONTRACT-AMENDMENT-3 §20). VectorKit draws every transit pass into
// one BGRA8Unorm_sRGB target and blends in linear light. What reaches the GPU:
// - feature / line colours: linearised on the CPU (TransitLine ctor, sRGB curve 0.04045 / 12.92 / 2.4), then stored
//   as `trunc(linear · 255)` (`_processStylePixelsIfNecessary` @0x1cb556d4c–54, RGBA8Unorm);
// - stylesheet colours (0x5c, 0x5d, 0x97, 0xac, 0xd3, #363636, label text and halo): raw bytes, used AS linear values;
// - CPU-drawn icon images (logos, POI icons): converted to linear premultiplied RGBA8 (kCGColorSpaceLinearSRGB);
// - station dot artwork: raw (icon atlas RGBA8Unorm, art bytes are masks).
// Nothing is stored in an `_srgb` texture; the sRGB render target encodes on store.

public enum ColorSpace {
    /// sRGB-encoded [0, 1] → linear [0, 1] (the curve of the TransitLine ctor, VALUE-001).
    public static func linear(_ c: Float) -> Float {
        c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4)
    }

    /// Linear [0, 1] → sRGB-encoded [0, 1] (what the BGRA8Unorm_sRGB target stores).
    public static func encoded(_ c: Float) -> Float {
        let v = min(max(c, 0), 1)
        return v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055
    }

    /// Apple's 8-bit step: `trunc(v · 255)` after clamping to [0, 1] (`fcvtzu`, R-42 Sweep A5).
    public static func truncByte(_ v: Float) -> UInt8 {
        UInt8(min(max(v, 0), 1) * 255)
    }

    /// A feature / line colour as the GPU receives it: `trunc(255 · linear(c))` per colour channel, alpha unchanged.
    /// JR East #088946 → #003F0F (R-44 §5).
    public static func linearBytes(_ c: RGBA8) -> RGBA8 {
        func ch(_ b: UInt8) -> UInt8 { truncByte(linear(Float(b) / 255)) }
        return RGBA8(r: ch(c.r), g: ch(c.g), b: ch(c.b), a: c.a)
    }

    /// The colour the sRGB target shows for bytes it receives as linear values (opaque, full coverage):
    /// `round(255 · encode(byte / 255))`. Raw #131B2D → #4D5C75 (R-44 §2). For the CG fallback view, tests and reports.
    public static func displayed(_ c: RGBA8) -> RGBA8 {
        func ch(_ b: UInt8) -> UInt8 { UInt8((encoded(Float(b) / 255) * 255).rounded()) }
        return RGBA8(r: ch(c.r), g: ch(c.g), b: ch(c.b), a: c.a)
    }
}
