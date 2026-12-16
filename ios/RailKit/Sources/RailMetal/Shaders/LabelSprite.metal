// §19 / R-39a / R-44: label parts as GPU quads in the map's own pass (VectorKit `md::SDFGlyphRenderer`, R-44 §1: glyph,
// logo and dot pipelines draw into the BGRA8Unorm_sRGB target after the lines, blending in linear light).
// Text quads sample an RG8 raster (R = coverage, G = 0.5 + 0.5·s/D, s = signed distance in texels) and are drawn twice per
// label, halo pass first (C1): `glyphWithNormalHalo_fragment` — halo alpha = a · (1 − clamp((|s| − h)/min(2, h), 0, 1)),
// fill alpha = a · coverage, h and D in atlas texels (R-44 §3); colours are the raw stylesheet bytes used as linear values
// (F1), straight alpha. Logo quads sample a premultiplied linear RGBA8 image (`Icon::icon_fragment`, no gamma step).
// Compiled at runtime from Bundle.module. Units: px of the drawable, origin top-left, y down.
#include <metal_stdlib>
using namespace metal;

struct SpriteInstance {
    float4 color;            // text / halo colour, raw bytes / 255 (straight alpha)
    float2 centre;           // px
    float2 halfSize;         // px
    float2 axis;             // (cos, sin) of the view angle
    float2 uvOrigin;         // atlas UV origin
    float2 uvSize;           // atlas UV span
    float  alpha;            // label alpha × opacity
    float  haloTexels;       // h
    float  maxDistance;      // D, texels
    int    pass;             // 0 fill, 1 halo, 2 image
    float2 _pad;
};

struct SpriteUniforms {
    float2 halfScreenSize;   // px
};

struct SpriteOut {
    float4 position [[position]];
    float2 uv;
    float4 color [[flat]];
    float  alpha [[flat]];
    float  haloTexels [[flat]];
    float  maxDistance [[flat]];
    int    pass [[flat]];
};

vertex SpriteOut labelSprite_vertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                    const device SpriteInstance* instances [[buffer(0)]],
                                    constant SpriteUniforms& u [[buffer(1)]]) {
    const device SpriteInstance& s = instances[iid];
    const float2 corner[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    float2 c = corner[vid];
    float2 local = c * s.halfSize;
    float2 p = s.centre + float2(local.x * s.axis.x - local.y * s.axis.y, local.x * s.axis.y + local.y * s.axis.x);
    float2 clip = p / u.halfScreenSize - 1.0;
    SpriteOut out;
    out.position = float4(clip.x, -clip.y, 0.0, 1.0);
    out.uv = s.uvOrigin + (c * 0.5 + 0.5) * s.uvSize;
    out.color = s.color;
    out.alpha = s.alpha;
    out.haloTexels = s.haloTexels;
    out.maxDistance = s.maxDistance;
    out.pass = s.pass;
    return out;
}

// Straight alpha (pipeline SrcAlpha / 1 − SrcAlpha, alpha One / 1 − SrcAlpha), R-44 §1.
fragment float4 labelGlyph_fragment(SpriteOut in [[stage_in]], texture2d<float> tex [[texture(0)]]) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    float2 t = tex.sample(smp, in.uv).rg;
    float a;
    if (in.pass == 1) {
        float s = (2.0 * t.g - 1.0) * in.maxDistance;
        float h = in.haloTexels;
        a = 1.0 - clamp((abs(s) - h) / min(2.0, h), 0.0, 1.0);
    } else {
        a = t.r;
    }
    return float4(in.color.rgb, in.color.a * a * in.alpha);
}

// Premultiplied (One / 1 − SrcAlpha).
fragment float4 labelImage_fragment(SpriteOut in [[stage_in]], texture2d<float> tex [[texture(0)]]) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    return tex.sample(smp, in.uv) * in.alpha;
}
