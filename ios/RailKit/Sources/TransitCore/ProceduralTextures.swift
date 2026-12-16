import Foundation

// U4 owns this file (CONTRACT §1.1, §2.8, §4.4, §4.5). CPU bytes only. Station and MultiPOI art is Apple's own
// (StationArtwork.art, R-42 B3–B5), not procedural.

extension ProceduralTextures {
    // MARK: IsoAlphaAtlas (EXACT, HB ch12 GPU-007a; AlphaAtlas builder @ 0x1cad3c234, LR/SCALE.isoatlas_model.py)

    /// 8 mip levels, R8, 128×128 … 1×1, each row-major (`level[j·w + i]`). Quarter disc of radius `w/inflation` about
    /// texel corner (0,0), feathered by `e` texels; sampled with MirrorRepeat so `alphaCoord ∈ [−1,1]²` reads `(|u|, |v|)`.
    public static func isoAlphaAtlas(inflation: Float = 2.5) -> [[UInt8]] {
        (0..<8).map { l in
            let w = 128 >> l
            let e: Float = w > 2 ? 1.0 : 0.15
            let r = min(max(Float(w) - e - 0.5, 0), Float(w) / inflation)
            func s(_ u: Float) -> Float {                       // smoothstep(−e, e, u)
                let t = min(max((u + e) * (0.5 / e), 0), 1)
                return t * t * (3 - 2 * t)
            }
            var level = [UInt8](repeating: 0, count: w * w)
            for j in 0..<w {
                for i in 0..<w {
                    let d = hypotf(Float(i) + 0.5, Float(j) + 0.5)
                    let alpha = min(max(s(d + r) - s(d - r), 0), 1)
                    level[j * w + i] = UInt8((alpha * 255).rounded())
                }
            }
            if l == 7 { level[0] = 25 }                          // 1×1 level forced to 25 (EXACT)
            return level
        }
    }

    // MARK: Dash texture (R-42 Sweep A1 / A3 / D, `textureForPattern` @0x1cade8d8c)

    /// R8, 1-D pattern mask of `pattern` (the raw `0x12c` pattern in pt: even entries dashes, odd entries gaps; `0x146`
    /// is a stripe-width inset, never a length, A-5). `1 × clamp(round(Σ), 1, 2048)` texels, no contentScale, one mip
    /// (runtime: 1×60 R8 for [30, 30] at 2×). Texel = 255 · flag with the flag 1 on the FIRST interval and toggling
    /// (`neg w13` @0x1cade8fd0); hard 0 / 255 texels — transit passes w3 = 1 (@0x1cb550adc), which skips the cubic
    /// branch at 0x1cade906c. The fragment takes α · (1 − texel), so the 0x97 stripe covers the odd intervals (R-28).
    /// Texel t belongs to the interval holding its centre `(t + 0.5)·Σ/n`.
    public static func dashTexture(pattern: [Float]) -> [UInt8] {
        let total = pattern.reduce(0, +)
        precondition(total > 0, "dashTexture needs a non-empty positive pattern")
        let n = min(max(Int(total.rounded()), 1), 2048)
        var ends: [Float] = []
        var cursor: Float = 0
        for len in pattern { cursor += len; ends.append(cursor) }
        return (0..<n).map { t in
            let x = (Float(t) + 0.5) * total / Float(n)
            let k = ends.firstIndex { x < $0 } ?? (ends.count - 1)
            return k % 2 == 0 ? 255 : 0
        }
    }

    /// Pattern-coordinate multiplier (1/tu) of a pattern of total `sum` pt: one period per `1/m` tile units.
    /// Sweep A2: Apple's period is in pixels, stepped by e^¼: `m = exp(−floor(4·ln(Σ · tilePerPx))/4)` with
    /// `tilePerPx = tilePerPoint / contentScale` (`updateLineStyles` @0x1cb550bec–c14), so the period lies in `(Σ/e^¼, Σ]` px.
    public static func dashDistanceMultiplier(sum: Float, tilePerPoint: Float, contentScale: Float) -> Float {
        let tilePerPx = tilePerPoint / contentScale
        return expf(-floorf(logf(sum * tilePerPx) * 4) * 0.25)
    }
}
