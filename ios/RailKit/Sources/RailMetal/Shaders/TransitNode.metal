// U10 owns this file (CONTRACT §1.2, §4.6; HB ch12 GPU-010…012).
// Compiled at runtime with MTLDevice.makeLibrary(source:options:) from Bundle.module.
// Units: position px (drawable, origin top-left, y down); texCoord atlas texels. Colours (§20): dot fills are linear
// line colours (trunc(255·linear)), 0xac / 0xd3 / #363636 raw bytes used as linear; art texels raw; MultiPOI art
// premultiplied linear. The BGRA8Unorm_sRGB target encodes; blending is linear (R-44 §1).
#include <metal_stdlib>
using namespace metal;

// One quad of one marker in MapPoint-relative space (Swift `IconInstance`, 112 bytes). The camera arrives in the uniforms.
struct IconInstance {
    float2 anchor;        // mp offset from the buffer's originMp
    float2 mapVec;        // map space: dot direction / capsule pair normal
    float2 pre;           // px added before the snap
    float2 post;          // px added after the snap (quad top-left) / capsule (axis, across) origin
    float2 size;          // px
    float2 uvOrigin;      // atlas texels
    float2 uvSize;
    uint   flags;         // 1 snap, 2 capsule
    uint   alphaIndex;    // into the per-frame alpha array
    float4 primary;       // straight alpha; alpha × alphas[alphaIndex] (the marker's label alpha, D-11)
    float4 secondary;     // ring 0xac (Colorized only; its alpha is unused, GPU-011)
    float  brightness;    // Float(byte) / 255, byte = min(255, Int(0x112 · 100))
    float  extent;        // px along mapVec rotated by the view axes
};

struct NodeUniforms {
    float2 originPx;         // px of originMp
    float2 colX;             // px per mp along map x / y
    float2 colY;
    float2 axisX;            // unit view x axis; axisY = (−axisX.y, axisX.x)
    float2 halfScreenSize;   // px: drawableSize / 2
    float2 atlasSize;        // texels
};

struct NodeOut {
    float4 position [[position]];
    float2 uv;
    float4 primary;
    float4 secondary;
    float  brightness;
};

constant float2 kCorners[6] = { float2(0, 0), float2(0, 1), float2(1, 0), float2(1, 0), float2(0, 1), float2(1, 1) };

// GPU-010: clip = position / halfScreenSize − 1 (y flipped for a top-left origin); uv = texel / atlasSize;
// brightness = input × 2.55. 6 vertices per instance; label alpha 0 → all six at one point (nothing drawn). Modes 0 / 1:
// centre = p + rotate(dir)·extent, rounded half away from zero (`round`, frinta A5), top-left = snapped + post.
vertex NodeOut transitNode_vertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                  const device IconInstance* instances [[buffer(0)]],
                                  constant NodeUniforms& u [[buffer(1)]], const device float* alphas [[buffer(2)]]) {
    IconInstance v = instances[iid];
    float alpha = alphas[v.alphaIndex];
    NodeOut out;
    out.uv = float2(0.0); out.primary = float4(0.0); out.secondary = float4(0.0); out.brightness = 0.0;
    if (!(alpha > 0.0)) { out.position = float4(0.0, 0.0, 0.0, 1.0); return out; }
    float2 ax = u.axisX, ay = float2(-ax.y, ax.x);
    float2 c = kCorners[vid];
    float2 p = u.originPx + u.colX * v.anchor.x + u.colY * v.anchor.y;
    float2 pos;
    if (v.flags & 2u) {
        float2 n = ax * v.mapVec.x + ay * v.mapVec.y;
        float2 a = length(n) > 0.0 ? normalize(n) : float2(1.0, 0.0);
        float2 o = v.post + c * v.size;
        pos = p + a * o.x + float2(-a.y, a.x) * o.y;
    } else {
        float2 centre = p + (ax * v.mapVec.x + ay * v.mapVec.y) * v.extent + v.pre;
        if (v.flags & 1u) centre = round(centre);
        pos = centre + v.post + c * v.size;
    }
    float2 clip = pos / u.halfScreenSize - 1.0;
    out.position   = float4(clip.x, -clip.y, 0.0, 1.0);
    out.uv         = (v.uvOrigin + c * v.uvSize) / u.atlasSize;
    out.primary    = float4(v.primary.rgb, v.primary.a * alpha);
    out.secondary  = v.secondary;
    out.brightness = v.brightness * 2.55;
    return out;
}

// GPU-011, mode-0 dots (I-17).
fragment float4 transitNodeColorized_fragment(NodeOut in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler linear(filter::linear, address::clamp_to_edge);
    float4 t = atlas.sample(linear, in.uv);
    float b = in.brightness;
    float a = t.a * in.primary.a;
    float3 rgb = mix(t.r * in.primary.rgb, in.secondary.rgb, t.g);
    rgb = mix(rgb * (1.0 - max(0.0, 1.0 - b)), float3(1.0), max(0.0, b - 1.0));
    return float4(rgb * a, a);
}

// GPU-012, modes 1 / 2, the mode-2 overlay and the MultiPOI placeholder; atlas texels are premultiplied.
fragment float4 transitNodeRGB_fragment(NodeOut in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler linear(filter::linear, address::clamp_to_edge);
    float4 t = atlas.sample(linear, in.uv);
    float b = in.brightness;
    float3 rgb = mix(t.rgb * (1.0 - max(0.0, 1.0 - b)), float3(t.a), max(0.0, b - 1.0));
    return float4(rgb, t.a) * in.primary.a;
}

// Reproject the outgoing overlay into the current map viewport. Its pixels are
// premultiplied already. Fixed-function blending interpolates all four channels.
struct ZoomOverlayVertex {
    float4 position [[position]];
    float2 uv;
};

vertex ZoomOverlayVertex zoomOverlay_vertex(uint id [[vertex_id]], constant float2 *corners [[buffer(0)]]) {
    ZoomOverlayVertex out;
    out.position = float4(corners[id], 0.0, 1.0);
    out.uv = float2(id & 1u, id >> 1u);
    return out;
}

fragment float4 zoomOverlay_fragment(ZoomOverlayVertex in [[stage_in]], texture2d<float> outgoing [[texture(0)]]) {
    constexpr sampler linearFilter(coord::normalized, address::clamp_to_edge, filter::linear);
    return outgoing.sample(linearFilter, in.uv);
}
