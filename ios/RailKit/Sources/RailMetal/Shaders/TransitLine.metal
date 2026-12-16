// U10 owns this file (CONTRACT §1.2, §4.3 — the text there is normative; Amendment 1 §2 "Shader", A-5).
// Compiled at runtime with MTLDevice.makeLibrary(source:options:) from Bundle.module.
// Units: positions tile-local tu; widths and offsets pt; `tilePerPoint` tu/pt. Nothing here depends on contentScale,
// a 256/512 tile size or any ×1.54 factor: the projection cancels `tilePerPoint`, so widths are camera-zoom independent.
#include <metal_stdlib>
using namespace metal;

struct TileView  { float4x4 modelViewProjectionMatrix; float tilePerPoint; };          // buffer(1), every tick
struct LineStyle { float2 halfWidthRange; float2 normalOffsetRange; float imageWidth; float styleTextureColorPixelOffset; };   // buffer(3)
// Pass 3 only (A-5): color = 0x97 (straight alpha), halfWidth = max(fill − dashInset, 0)·0.5·2.5 pt,
// distanceMultiplier [1/tu] = exp(−floor(4·ln(Σ·tilePerPx))/4) (period in px, R-42 Sweep A2).
// Colours (§20): style texels and 0x97 are linear values; the BGRA8Unorm_sRGB target encodes, blending is linear.
struct Pattern   { float4 color; float halfWidth; float distanceMultiplier; };        // buffer(4)

// Apple DefaultVbo, stride 40 (CONTRACT §4.2 vertex descriptor).
struct VIn {
    float2 position   [[attribute(0)]];   // ushort2Normalized codes over [−1, 2] tu (×3−1 in lineVertex)
    float2 normal     [[attribute(1)]];   // short2Normalized: n / 4
    float2 texCoord   [[attribute(2)]];   // short2Normalized: (0, ∓1) on the body
    float2 styleCoord [[attribute(3)]];   // (0.25, (row + 0.5) / rows)
    float  mixFactor  [[attribute(4)]];   // f ∈ [−2, 2]
    float  distance   [[attribute(5)]];   // tu, piece-local centreline distance
    float  elevation  [[attribute(6)]];   // 0
};

struct VOut {
    float4 position [[position]];
    float4 color;                         // straight alpha, linear (§20)
    float2 alphaCoord;
    float2 patternCoord;
};

// The normative vertex stage with the half width supplied by the caller (style texture R, or the pass-3 uniform).
static inline VOut lineVertex(VIn in, constant TileView& view, constant LineStyle& style, constant Pattern& pattern,
                              texture2d<float> styleTexture, bool patternHalfWidth) {
    constexpr sampler nearest(filter::nearest, address::clamp_to_edge);
    float4 s        = styleTexture.sample(nearest, in.styleCoord, level(0));                    // R hw, G start, B end, A middle
    float halfWidth = patternHalfWidth ? pattern.halfWidth
                                       : mix(style.halfWidthRange.x, style.halfWidthRange.y, s.r);   // already × 2.5
    float oStart    = mix(style.normalOffsetRange.x, style.normalOffsetRange.y, s.g);
    float oEnd      = mix(style.normalOffsetRange.x, style.normalOffsetRange.y, s.b);
    float oMiddle   = mix(style.normalOffsetRange.x, style.normalOffsetRange.y, s.a);
    float a = clamp(in.mixFactor, 0.0, 1.0), b = max(abs(in.mixFactor) - 1.0, 0.0);
    float offset    = mix(mix(oStart, oMiddle, a), oEnd, b);
    // in.position (ushort2Normalized) holds codes over the widened [−1, 2] tu range (RibbonMesh.encodePosition):
    // GCJ-02-shifted TW/HK/MO packed points land outside [0, 1] (up to (1.48, 1.30) at z15, (1.96, 1.60) at z16),
    // so remap here; the per-tile MVP is affine in tu and extrapolates the spill into the neighbouring tile.
    float2 p = in.position * 3.0 - 1.0 + in.normal * 4.0 * (in.texCoord.y * offset + halfWidth) * view.tilePerPoint;   // mercator factor = 1 (I-14)
    VOut out;
    out.position     = view.modelViewProjectionMatrix * float4(p, 0.0, 1.0);
    out.color        = styleTexture.sample(nearest, in.styleCoord + float2(style.styleTextureColorPixelOffset, 0.0), level(0));
    out.alphaCoord   = in.texCoord;                                                              // (0, ±1) on the body
    out.patternCoord = float2(0.5, pattern.distanceMultiplier * in.distance);
    return out;
}

vertex VOut transitLine_vertex(VIn in [[stage_in]], constant TileView& view [[buffer(1)]],
                               constant LineStyle& style [[buffer(3)]], constant Pattern& pattern [[buffer(4)]],
                               texture2d<float> styleTexture [[texture(0)]]) {
    return lineVertex(in, view, style, pattern, styleTexture, false);
}

// A-5: transitLine_vertex with halfWidth = pattern.halfWidth and out.color = pattern.color; offsets still from the
// segment's style-texture row.
vertex VOut transitLinePatterned_vertex(VIn in [[stage_in]], constant TileView& view [[buffer(1)]],
                                        constant LineStyle& style [[buffer(3)]], constant Pattern& pattern [[buffer(4)]],
                                        texture2d<float> styleTexture [[texture(0)]]) {
    VOut out = lineVertex(in, view, style, pattern, styleTexture, true);
    out.color = pattern.color;
    return out;
}

// IsoAlphaAtlas sample (GPU-007a): lod = log2(max(1, imageWidth·|d alphaCoord.y|)), imageWidth = 128 × 0.8 (R-42 B2).
static inline float isoAlpha(VOut in, constant LineStyle& style, texture2d<float> alphaTexture) {
    constexpr sampler iso(address::mirrored_repeat, min_filter::linear, mag_filter::linear, mip_filter::linear);
    float lod = log2(max(1.0, style.imageWidth * length(float2(dfdx(in.alphaCoord.y), dfdy(in.alphaCoord.y)))));
    return alphaTexture.sample(iso, in.alphaCoord, level(lod)).r;
}

fragment float4 transitLine_fragment(VOut in [[stage_in]], constant LineStyle& style [[buffer(3)]],
                                     texture2d<float> alphaTexture [[texture(0)]]) {
    float alpha = in.color.a * isoAlpha(in, style, alphaTexture);
    return float4(in.color.rgb * alpha, alpha);                                                  // premultiplied
}

fragment float4 transitLinePatterned_fragment(VOut in [[stage_in]], constant LineStyle& style [[buffer(3)]],
                                              texture2d<float> alphaTexture [[texture(0)]],
                                              texture2d<float> patternTexture [[texture(1)]]) {
    constexpr sampler rep(address::repeat, filter::linear);
    float alphaSample = isoAlpha(in, style, alphaTexture);
    float mask  = patternTexture.sample(rep, float2(0.5, fract(in.patternCoord.y))).r;          // 1 on even intervals (A1)
    float alpha = in.color.a * alphaSample * (1.0 - mask);
    return float4(in.color.rgb * alpha, alpha);
}
