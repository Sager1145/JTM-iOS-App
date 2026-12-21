// Apple Maps RE GPU-driven trip layer shaders (rules: docs/rebuild-spec/RENDER-APP.md §2.0, GEOMETRY.md §2.2,
// TransitLine.metal, TransitNode.metal).
//
// 1. Ribbons (`tripRibbon_vertex` / `tripRibbon_fragment`):
//    Zoom-independent centerline + GEOM-005/006 normal + centerline distance. Width extrusion, edge antialiasing,
//    and §24.7/§24.8 cubic dash coverage are evaluated EVERY 60 Hz frame on the GPU from live fractional zoom.
// 2. Station markers (`tripMarker_vertex` / `tripMarker_fragment`):
//    GPU-instanced pixel-snapped screen-space quads (TransitNode.metal model) with analytic antialiased SDF dots,
//    single outlines, pass diamonds, overnight crescents, and smooth zoom-tier alpha fade-in/out (§28.7).
#include <metal_stdlib>
using namespace metal;

struct TripVertex {
    float2 pos;           // offset 0:  centerline MapPoint offset from originMp
    float2 normal;        // offset 8:  GEOM-005/006 unit or mitered normal in MapPoint axes
    float  side;          // offset 16: +1 or -1 across ribbon
    float  distance;      // offset 20: centerline distance in MapPoints
    ushort widthKind;     // offset 24: TripStyle.WidthKind
    short  deckOffset;    // offset 26: signed normalized approach weight
    float  dashKind;      // offset 28: 0 solid, 1 crossDay, 2 unproven
    float4 color;         // offset 32: straight linear RGB + base alpha (total 48 bytes)
};

struct TripMarkerInstance {
    float2 anchor;        // offset 0:  MapPoint offset from originMp
    uint   role;          // offset 8:  0 terminal, 1 call, 2 pass, 3 dayBreak
    uint   isSelected;    // offset 12: 0 or 1
    float  minZoom;       // offset 16: smooth fade-in start zoom
    float  baseAlpha;     // offset 20: 1.0 or selectDim (0.25)
    float2 _pad;          // offset 24: total 32 bytes
};

struct TripUniforms {
    float2 originPx;            // 0
    float2 colX;                // 8
    float2 colY;                // 16
    float2 axisX;               // 24
    float2 halfScreenPx;        // 32
    float  hwUnselectedPx;      // 40
    float  hwSelCasingPx;       // 44
    float  hwSelCorePx;         // 48
    float  contentScale;        // 52
    float  crossDayPeriodMp;    // 56
    float  crossDayDuty;        // 60
    float  unprovenPeriodMp;    // 64
    float  unprovenDuty;        // 68
    float  styleZoom;           // 72
    float  passRadiusPx;        // 76
    float  termRadiusUnselPx;   // 80
    float  termRadiusSelPx;     // 84
    float  ringWidthPx;         // 88
    float  callRadiusPx;        // 92
    float  pxPerMp;             // 96
    float  casingPass;          // 100: 1.0 = draw selected casing pass, 0.0 = normal pass
    float2 _pad;                // 104 (pad to 112 for float4 16-byte alignment)
    float4 casingColor;         // 112 (total 128 bytes)
};

// MARK: - Ribbons

struct TripRibbonOut {
    float4 position [[position]];
    float4 color;          // straight linear RGB + alpha
    float  acrossPx;       // signed distance from centerline in device px
    float  halfWidthPx;    // true half-width in device px
    float  distanceMp;     // centerline distance in MapPoints
    float  dashKind;       // 0 solid, 1 crossDay, 2 unproven
};

vertex TripRibbonOut tripRibbon_vertex(
    uint vid [[vertex_id]],
    const device TripVertex* vertices [[buffer(0)]],
    constant TripUniforms& u [[buffer(1)]]
) {
    TripVertex v = vertices[vid];
    bool isCasing = u.casingPass > 0.5;
    float hwPx = isCasing
        ? u.hwSelCasingPx
        : (v.widthKind < 0.5 ? u.hwUnselectedPx : u.hwSelCorePx);

    // Inflate quad by 1.25 device px beyond true edge for smoothstep AA (Apple GPU-007 concept).
    float aaPadPx = 1.25;
    float inflatedHwPx = hwPx + aaPadPx;

    float2 centerPx = u.originPx + u.colX * v.pos.x + u.colY * v.pos.y;
    // When ink is wider than the deck spacing, separate the strokes
    // symmetrically. Bound displacement at regional scales and rotate with the map.
    if (v.deckOffset != 0 && u.pxPerMp > 0.0) {
        float extraMp = clamp(2.15 * u.hwUnselectedPx / u.pxPerMp - 128.0, 0.0, 512.0);
        centerPx += u.colX * (0.5 * extraMp * float(v.deckOffset) / 32767.0);
    }
    // Rotate MapPoint normal by view axes into screen-pixel space.
    float2 nPx = float2(
        u.axisX.x * v.normal.x - u.axisX.y * v.normal.y,
        u.axisX.y * v.normal.x + u.axisX.x * v.normal.y
    );
    float2 px = centerPx + nPx * (v.side * inflatedHwPx);
    float2 clip = px / u.halfScreenPx - 1.0;

    TripRibbonOut out;
    out.position    = float4(clip.x, -clip.y, 0.0, 1.0);
    out.color       = isCasing ? u.casingColor : v.color;
    out.acrossPx    = v.side * inflatedHwPx;
    out.halfWidthPx = hwPx;
    out.distanceMp  = v.distance;
    out.dashKind    = v.dashKind;
    return out;
}

// Apple Maps RE §24.7 cubic dash coverage: 1 - 3p^2/4 + p^3/4 over p in [0, 2] px.
static inline float cubicEdgeCoverage(float distOutsidePx) {
    float p = clamp(distOutsidePx + 1.0, 0.0, 2.0);
    return 1.0 - 0.75 * p * p + 0.25 * p * p * p;
}

fragment float4 tripRibbon_fragment(
    TripRibbonOut in [[stage_in]],
    constant TripUniforms& u [[buffer(1)]]
) {
    float distEdgePx = abs(in.acrossPx) - in.halfWidthPx;
    float alpha = 1.0 - smoothstep(-0.55, 0.55, distEdgePx);

    if (in.dashKind > 0.5) {
        bool isUnproven = in.dashKind > 1.5;
        float periodMp = isUnproven ? u.unprovenPeriodMp : u.crossDayPeriodMp;
        float duty = isUnproven ? u.unprovenDuty : u.crossDayDuty;
        if (periodMp > 1e-6) {
            float phase = fract(in.distanceMp / periodMp);
            float cyclePx = periodMp * u.pxPerMp;
            // Signed distance outside the [0, duty] "on" interval (wrapped across cycle boundary).
            float halfOn = duty * 0.5;
            float dCenter = abs(phase - halfOn);
            float dWrap = min(dCenter, 1.0 - dCenter);
            float distOutsidePx = (dWrap - halfOn) * cyclePx;
            alpha *= cubicEdgeCoverage(distOutsidePx);
        }
    }

    float outA = in.color.a * alpha;
    if (outA <= 0.002) { return float4(0.0); }
    return float4(in.color.rgb * outA, outA);
}

// MARK: - GPU-Instanced Station Markers (TransitNode.metal model)

struct TripMarkerOut {
    float4 position [[position]];
    float2 localPx;
    float  outerPx;
    float  ringPx;
    float  alpha;
    uint   role;
};

constant float2 kMarkerCorners[6] = {
    float2(-1.0, -1.0), float2(-1.0,  1.0), float2( 1.0, -1.0),
    float2( 1.0, -1.0), float2(-1.0,  1.0), float2( 1.0,  1.0)
};

vertex TripMarkerOut tripMarker_vertex(
    uint vid [[vertex_id]],
    uint iid [[instance_id]],
    const device TripMarkerInstance* instances [[buffer(0)]],
    constant TripUniforms& u [[buffer(1)]]
) {
    TripMarkerInstance inst = instances[iid];
    // Smooth zoom-tier fade-in/out (Apple RE §28.7): 0.65 zoom level ramp instead of binary pop.
    float fade = (inst.minZoom <= 0.0)
        ? 1.0
        : smoothstep(inst.minZoom, inst.minZoom + 0.65, u.styleZoom);
    float alpha = inst.baseAlpha * fade;

    TripMarkerOut out;
    out.localPx = float2(0.0);
    out.outerPx = 0.0;
    out.ringPx = 0.0;
    out.alpha = alpha;
    out.role = inst.role;

    if (alpha <= 0.002) {
        out.position = float4(0.0, 0.0, 0.0, 1.0);
        return out;
    }

    float terminal = inst.isSelected != 0u ? u.termRadiusSelPx : u.termRadiusUnselPx;
    float outerPx;
    switch (inst.role) {
        case 0u: outerPx = terminal; break;
        case 1u: outerPx = u.callRadiusPx; break;
        case 2u: outerPx = u.passRadiusPx; break;
        default: outerPx = max(terminal, 5.25 * u.contentScale); break;
    }

    float quadHalfPx = outerPx + 1.5;
    float2 c = kMarkerCorners[vid];
    // Pixel-snapped center (TransitNode.metal line 67) keeps dots crisp without shimmer during pan/zoom.
    float2 centerPx = round(u.originPx + u.colX * inst.anchor.x + u.colY * inst.anchor.y);
    float2 px = centerPx + c * quadHalfPx;
    float2 clip = px / u.halfScreenPx - 1.0;

    out.position   = float4(clip.x, -clip.y, 0.0, 1.0);
    out.localPx    = c * quadHalfPx;
    out.outerPx    = outerPx;
    out.ringPx     = u.ringWidthPx;
    return out;
}

fragment float4 tripMarker_fragment(TripMarkerOut in [[stage_in]]) {
    const float3 ink = float3(0.009, 0.015, 0.028);
    const float3 paper = float3(1.0);
    float2 p = in.localPx;
    float r = in.outerPx;
    // Stops and terminals share a plain white face. Even at the minimum
    // radius the only contrast change inside the disc is its outer stroke.
    float3 face = paper;
    float3 border = ink;
    float rim = min(in.ringPx, 0.38 * r);
    float edge;

    if (in.role == 2u) {
        edge = (abs(p.x) + abs(p.y) - r) * 0.70710678;
        face = ink;
        border = paper;
        rim = min(0.76 * in.ringPx, 0.28 * r);
    } else if (in.role == 3u) {
        float2 q = abs(p) - 0.48 * r;
        edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.52 * r;
        float moon = max(length(p - float2(-0.02, 0.02) * r) - 0.62 * r,
                         0.52 * r - length(p - float2(0.29, -0.25) * r));
        face = mix(float3(1.0, 0.70, 0.10), float3(0.014, 0.021, 0.105),
                   smoothstep(-0.5, 0.5, moon));
        border = paper;
        rim = min(in.ringPx, 0.16 * r);
    } else {
        edge = length(p) - r;
    }

    // Integrate the two areas separately. A subpixel stroke must not
    // double-darken the antialiased edge on a 1x display.
    float outer = 1.0 - smoothstep(-0.55, 0.55, edge);
    float inner = 1.0 - smoothstep(-0.55, 0.55, edge + rim);
    return float4(face * inner + border * (outer - inner), outer) * in.alpha;
}

// One triangle covers the current transparent overlay. The destination
// blend factors multiply its existing pixels, leaving MapKit untouched.
vertex float4 tripFade_vertex(uint id [[vertex_id]]) {
    return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0);
}

fragment float4 tripFade_fragment(constant float4& factor [[buffer(0)]]) {
    return factor;
}
