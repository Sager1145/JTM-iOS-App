# Style-transfer audit — demo style basis vs JTM iOS app (2026-12-12)

Scope: verify the style basis of the transit-style demo app (and its network
renderer / captured Apple style tables, the "transit-line demo" surface) was
correctly transferred to JTM iOS. Fix only proven copy/transfer mistakes in
`ios/RailKit/Sources/TransitCore/**` and `RailMetal/**`; host-parameter
deltas in `MetalRailHost.swift` are reported, and edited only if
unambiguously a transfer bug.

Sources checked:

- Demo: `/Users/sager/GitHub/transit-style-test-app`
  (`Sources/TransitStyleTestApp` host, `Sources/RailCore`, `Sources/RailMetal`,
  `Resources/Style/style.pack`, `Fixtures/sources/style/*`).
- Other `transit-*` checkouts: none. The only other candidate is
  `/Users/sager/GitHub/apple-maps-rail-re` — named here and excluded: it is
  the upstream reverse-engineering evidence repo (Maps.app / VectorKit dumps
  under `extracted/`, `analysis/`, handoff notes), not a demo app checkout;
  it contains no `style.pack`, no RailCore/RailMetal sources, and no runnable
  renderer to transfer from.
- JTM: `/Users/sager/GitHub/JTM-iOS-App/ios/RailKit/Sources/{TransitCore,RailMetal}`,
  `ios/RailMap/Map/MetalRailHost.swift`, bundle `style.pack` copies in
  DerivedData, build copy step `ios/build-scripts/06-packs.sh`.

Note on working trees: both repos had uncommitted work during the audit, and
several files converged (demo `Types.swift` / `LabelLayout.swift` /
`StationIconStyle.swift` and JTM `MetalRailHost.swift` changed while the
audit ran). All hashes below are the **final** state at report time
(re-run after the last edit observed). Where a bug existed at audit start
but was already fixed in the working tree before this report was written,
that is stated explicitly with current line evidence.

## 1. Demo style basis inventory

### 1.1 style.pack (STPK v1)

`Resources/Style/style.pack`, 796,782 bytes, md5
`70a95b50931b676415131ec68973d2d1`.
Header parsed from the file itself: magic `STPK`, version 1, algorithm
`0x0801` (LZFSE), uncompressed 6,102,588 B, compressed 796,762 B,
CRC32 `0x373cb435`. Reader: `StylePack.swift:24-34` (only version 1
supported), sections decoded/verified in §4 below by LZFSE-decompressing
the shipped file in Python.

| Sec | Name (`StylePack.swift:28-34`) | Offset | Length (B) | Contents |
|---|---|---|---|---|
| 1 | strings | 88 | 293,030 | 3,422 pooled strings |
| 2 | attrSets | 293,120 | 292,858 | attribute-set pool for matcher rows |
| 3 | sheet1x | 585,980 | 504,895 | 1× RailStyleSheet (line stops + increase-contrast + icon styles + text styles) |
| 4 | sheet2x | 1,090,876 | 591,437 | 2× RailStyleSheet (same record ids, more stops/values) |
| 5 | logoMasks | 1,682,316 | 239,155 | 264 grayscale logo/shield masks, keys segmented `…/<scale 1\|2>/…`: 132 @1, 132 @2 |
| 6 | dotArt | 1,921,472 | 176,576 | 134 RGBA station-dot/fallback arts: 67 keys prefixed `1/`, 67 prefixed `2/`, **no `3/`** |
| 7 | mpoiArt | 2,098,048 | 4,004,540 | 1,408 images / 1,560 entries; entry scales `{1: 780, 2: 780}`, **no scale 3** |

Pack sources (`Fixtures/sources/style/`, compiled by
`tools/build_style_pack.py`): `transit-style.complete-zoom-stops.v1`
(78 records per scale; height of stops differs, see §5),
`transit-style.increase-contrast.v1` (76 records/scale),
`transit-style.station-icon-styles.v2` (3,888 rows/scale),
`transit-style.text-styles.v2` (2,932 elements/scale),
`transit-style.logo-masks.v1`, `transit-style.station-dot-art.v1`,
`multipoi-operator-art.bin`.

### 1.2 Line style resolution (the "border" contract)

- Record matching + per-integer-zoom sampling:
  `RailStyleTable.swift` — `Row` holds `fill` (0x5e), `stroke` (0x61, per
  side), colours 0x5c/0x5d/0x97, dashes, sort/batch keys; absent key →
  `gss::defaultValueForKey` (`sample()`, RailStyleTable.swift:192-221).
- `ResolvedLineStyle` (`Types.swift:102-135`): `outer = fill + 2·stroke`.
- Style pixels (`RenderCoordinator.swift:483-484`):
  fill pixel `halfWidth = fill·0.5`, colour `fillColor`;
  casing pixel `halfWidth = outer·0.5`, colour `casingColor`.
  So the visible casing/border per side is exactly `stroke` pt.
- Per-tile 8-bit quantisation + range inflation ×2.5:
  `StyleTexture.build` (StyleTexture.swift:22-40).
- Shader: `TransitLine.metal:38-39`
  `halfWidth = mix(style.halfWidthRange.x, .y, styleTexture.r)`
  (style texture sampled **nearest**), colour from texel 1; iso-alpha
  atlas sampled linear+mip with derivative lod (`TransitLine.metal:71-75`).

### 1.3 Pack format versions

- STPK (style.pack): **v1** (`StylePack.swift:25`).
- RLPK (tile packs): **v7** (`TilePack.swift:151`, `TilePack.version = 7`).
- TRPK (trip packs): **v1/v2** reader (`TripPack.swift:5,11`);
  JTM copies use the identical reader (TripPack diff is additive inits only, §2).

### 1.4 Shaders

All five shader files are byte-identical between demo and JTM (§2):
`TransitLine.metal` c93c5b44…, `TransitNode.metal` b0f0739c…,
`LabelSprite.metal` 62257a33…, `Composite.metal` dbd8291f…,
`TripLine.metal` 445ec45d….

## 2. File-by-file transfer inventory

Method: md5 of every file in demo `Sources/RailCore` ↔ JTM
`Sources/TransitCore` and demo `Sources/RailMetal` ↔ JTM `Sources/RailMetal`,
plus unified-diff stats for differing files.

### 2.1 TransitCore (demo RailCore → JTM TransitCore)

Identical (md5 `demo == jtm`): ColorSpace `5a94db5f`, DenseMaps `78801ce9`,
Geometry `6eda4a84`, JunctionLayout `578e207d`, LabelAnimator `ceccee2b`,
LabelLayout `cc3f5b6c`, LabelLine `2810c667`, LabelText `32094d5f`,
LanePaths `7da44c10`, LinePlacer `05f65b22`, ProceduralTextures `84622a07`,
RailGraph `a153e3dc`, RailMerge `a29d3019`, RailStyleSheet `21921456`,
RailStyleTable `7efff799`, RibbonMesh `f0500349`, StationIconStyle
`44457465`, StationLayout `ab7c0bb6`, StylePack `71d92bcb`,
StyleTexture `cfd1db24`, TextStyle `32ed6644`, TileCache `9ce6bf75`,
TileNetwork `bac00a14`, TilePack `b509f25d`, TilePackWriter `69c91c94`,
TileScheduler `8cedf8d4`, TileView `247e3c31`, TripStyle `92e49884`,
Types `081c4a58`. (29 files)

Differing / JTM-only:

| File | Demo md5 | JTM md5 | Diff | Verdict |
|---|---|---|---|---|
| RenderCoordinator.swift | 2b9fc859 | 027a419d | +8/−5 | Intentional: `HostLabelProfile` plumbing (`profile` stored + passed to `buildView`/`StationLayout.Inputs.stationDotsOnly`). No style-pixel/border code touched. |
| RibbonCenterlines.swift | b9895370 | 47d6c814 | +10/−17 | Intentional JTM divergence: module rename `RailCore→TransitCore` (5 sites) + exact-`tpp` cache key (demo quantises tpp to top-14 mantissa bits for cache hit rate) + strict empty-runs (demo falls back to `[unshifted]`). Commented in JTM ("Use the exact same Float scale as the network vertex stage"). Deferred: do not sync either way without demo tests; visual effect ≈0 (<0.002 px per demo comment). |
| TripPack.swift | 66c9a39f | 426a1a57 | +37/−0 | Intentional: public memberwise inits on 5 record structs for the app-side compiled-trip bridge. Reader logic untouched. |
| TripScene.swift | 27f3a319 | e2db5c03 | +71/−289 | Intentional divergence: JTM abstracts pack input behind `TripDataSource` (new JTM-only file, md5 `723cc276`), strict `frameCtx == nil` fallbacks, `inspectCenterline` hook, `stopPoint` reusing stroke cuts. Demo-only features not ported (endpoint-candidate competition, smooth endpoint attach, `liveMarkerPoint`). Trip-dot placement only — network style/border unaffected. Deferred intentional divergence. |
| TripDataSource.swift | — | 723cc276 | JTM-only | Intentional new protocol file supporting the TripScene abstraction. |

### 2.2 RailMetal

Identical: `SpriteRenderer.swift` `8cc68711`; all five shaders (§1.4).

| File | Demo md5 | JTM md5 | Diff | Verdict |
|---|---|---|---|---|
| LabelSprites.swift | 622c343d | 5603ea8c | +49/−2 | Platform-necessary: `#if canImport(UIKit)` UIFont/UIColor split. Documented approximation inside the diff: `.compact`/`.condensed` both map to `.traitCondensed` on iOS (design distinction lost). CoreText rasterisation otherwise identical. |
| MetalRailRenderer.swift | 7461b3cb | b518da6e | +1/−1 | Rename only (`import RailCore→TransitCore`). |
| RibbonBuffers.swift | 8ff04ab1 | 04cb82c6 | +2/−2 | Rename + `.shared` storage (iOS unified memory; demo keeps `hasUnifiedMemory ? .shared : .managed`). Platform-necessary. |
| StationIconRenderer.swift | 99ef6872 | e4a37d89 | +2/−2 | Rename + `.shared` (same as above). |
| TripLayer.swift | 3205c75c | 39d49bae | +1/−1 | Rename only. |

Swift language mode: demo package `swiftLanguageVersions: [.v5]`
(`Package.swift`); JTM RailKit sets `.swiftLanguageMode(.v5)` explicitly on
TransitCore and RailMetal targets — equivalent, intentional.

### 2.3 style.pack copies

| Copy | Size | md5 | Verdict |
|---|---|---|---|
| Demo `Resources/Style/style.pack` | 796,782 | 70a95b50931b676415131ec68973d2d1 | source of truth |
| Demo build products (Debug+Release `…/Contents/Resources/style.pack`) | 796,782 | same | identical |
| JTM Catalyst bundle `RailMap.app/Contents/Resources/style.pack` (DerivedData) | 796,782 | same | identical |
| JTM simulator bundle `RailMap.app/style.pack` (DerivedData) | 796,782 | same | identical |
| JTM build copy-step source | — | — | `ios/build-scripts/06-packs.sh:21,45`: `cp -p` from `${DEMO_STYLE_PACK:-../../transit-style-test-app/Resources/Style/style.pack}` — JTM has **no vendored copy**; the shipped bundle file is a byte copy of the demo file (guarded by `ios/tools/test-packs-bundle.sh:24`). |

Verdict: style data transfer is byte-exact. There is no JTM-side
`style.pack` to drift; regenerating demo style data requires re-running
the JTM packs copy step (by design).

## 3. Runtime parameter diff — demo host vs JTM MetalRailHost

Demo host = `MapContainerView.swift` (OverlayHostView) + `AppModel.swift`
(coordinator factory/settings). JTM host = `MetalRailHost.swift` (current
working-tree line numbers).

| Parameter | Demo | JTM | Verdict |
|---|---|---|---|
| Renderer pixelFormat | hardcoded `.bgra8Unorm_srgb` — MapContainerView.swift:221; renderer default also sRGB (MetalRailRenderer.swift:67) | **was** layer-derived (MTKView default = `.bgra8Unorm`, non-sRGB — verified by host probe: layer rawValue 80 vs sRGB 81; Apple docs state CAMetalLayer/MTKView default `.bgra8Unorm`). **Current tree (fixed during audit):** `metalView.colorPixelFormat = .bgra8Unorm_srgb` + hardcoded `.bgra8Unorm_srgb` at MetalRailHost.swift:201-205, with comment citing demo parity. | **Was a transfer bug** (shader contract `TransitLine.metal:12` "BGRA8Unorm_sRGB target encodes", `TransitNode.metal:5` same; non-sRGB target ships raw linear bytes). Already fixed in working tree before this report; not re-edited by this audit. Recommendation: keep; update the contrary note in `apple-rail-rendering-plan.md:169` ("never assume BGRA8 sRGB" — now explicitly configured, not assumed, and layer format is still read-consistent because colorPixelFormat is set before renderer creation). |
| sampleCount / MSAA | renderer default **4** (MetalRailRenderer.swift:67); demo host passes no sampleCount → 4× MSAA resolve in `drawOver` | **1** in both places: renderer init MetalRailHost.swift:209 and `metalView.sampleCount = 1` :245 | Perf tradeoff, **documented deliberate**: `apple-rail-rendering-plan.md:200-201` ("sampleCount == 1 by default; MSAA only if the spike shows aliasing complaints"). Not edited. Recommendation: if device screenshots show line-edge aliasing at readable zooms, change **both** sites together to 4 (MTKView then allocates its own MSAA colour buffer in colorPixelFormat; renderer resolve path already supports it). |
| Clear colour | renderer pass clears (0,0,0,0) (MetalRailRenderer.swift:278,420) over MapKit drawable with `.load` | pass clears (0,0,0,0) MetalRailHost.swift:913; `metalView.clearColor` also (0,0,0,0) :243 | Match. |
| Sheet loaders | `AppModel.swift:156-162`: `isRetina` from `NSScreen.main.backingScaleFactor`; loaders return the prebuilt `initialSheet` for the active scale, else `sheet(contentScale: 2/1)` | `MetalRailHost.swift:383-384`: `{ StylePack.shared.sheet(contentScale: 2) }` / `{ …(contentScale: 1) }` | **Equivalent** (see §5.1 harness identity proof). Cosmetic difference only; StylePack caches decoded sheets per retina bool. |
| Camera contentScale | `Double(window?.backingScaleFactor ?? 2)` MapContainerView.swift:339 | `traitCollection.displayScale` fallback `UIScreen.main.scale` MetalRailHost.swift:833 | Platform-necessary equivalent (Catalyst trait scale = backing scale). |
| Period (light/dark) application | appearance + optional inspector override → `RenderSettings.period`; new dataset coordinator immediately re-applies period (`AppModel.switchDataset:175-176`) | trait-following only, no override; **was** guarded by a host-wide `darkPeriodApplied` scalar — every later-created pack coordinator (and switch-back) stayed in `.light` rows. **Current tree (fixed during audit):** per-coordinator guard `coordinator.settings.period != period`, MetalRailHost.swift:407-411, with explanatory comment | **Was a host bug** (dark-mode border/text colours wrong for packs 2-4 in dark mode). Already fixed in working tree; verified by reading. Missing inspector override is a feature diff, not a bug. |
| Increase-contrast | settings flag, default false, inspector-toggleable | never set → default false (`RenderSettings` Types.swift:918) | Match at default; JTM product has no toggle. Not a bug. |
| Basemap dimming | none (MapKit appearance only) | `BaseMapDimming` 15% full-viewport wash `.aboveRoads`, under railway (BaseMapDimming.swift:18-28,71-74) | Intentional JTM product requirement (also ios/AGENTS.md permanent constraint). Not a style-transfer delta. |
| Marker alpha | `{ coordinator.alpha($0) }` MapContainerView.swift:659 | `{ coordinator?.alpha(key) ?? 1 }` MetalRailHost.swift:927 | Equivalent; `?? 1` only fires at teardown. |
| Draw filter | `drawFilter` incl. debug `hiddenLines` + trip-layer switches (MapContainerView.swift:626) | `DrawFilter(ribbons: showsNetwork, markers: showsNetwork)` :928 | Feature subset (no per-line hiding); style values unaffected. |
| Label visibility gating | `showStations/showLines` gated by debug flags && `trips.allLines` (:650-651) | update called with `true,true` (:923) but quads gated by `showsNetwork` at encode (:931) | Result-equivalent; JTM still rasterises sprite content when network hidden (minor wasted work, perf note only). |
| Encode order | `drawOver` → `encode`: ribbons (drawItems order: casing, fill, patterned) → station icons → trip layer → label sprites (MetalRailRenderer.swift:150-165) | own MTKView pass `.clear/.store` → same `renderer.encode(...)` (:919-931) | Identical internal order. Pass load-action difference is platform-necessary (own drawable vs MapKit hook drawable; demo hook deleted per plan). |
| `stationDotsOnly` profile | demo coordinator uses default profile (`stationDotsOnly == false`); demo `Types.swift`/`LabelLayout.swift` now carry the field (synced during audit, §2) but demo host never enables it | `HostLabelProfile(stationDotsOnly: true)` MetalRailHost.swift:385 → plain dots, no shields/operator art in layout | Intentional JTM product divergence. Deferred (listed §6). |

## 4. Line-border trace (both apps)

Resolved style → pixels → shader, verified in code that is md5-identical
on both sides except where noted:

1. `RailStyleTable.sample` (RailStyleTable.swift:192-221, **SAME md5**):
   `fill = row.fill ?? 0` (0x5e), `stroke = row.stroke ?? 0` (0x61),
   `outer = fill.addingProduct(stroke, 2)`, colours via `styleBytes`
   (linear, brightness 0x114/0x115; missing 0x5c → linearised feature colour).
2. `RenderCoordinator` style-pixel build (RenderCoordinator.swift:483-484;
   file differs only by profile plumbing, §2.1): fill pixel
   `(fill·0.5, fillColor)`, casing pixel `(outer·0.5, casingColor)`.
3. `StyleTexture.build` (StyleTexture.swift:22-40, **SAME**): per-tile
   min/max quantisation to bytes; `halfWidthRange = (hwLo, hwLo+hwExt) × 2.5`.
4. `RibbonBuffers` (rename+`.shared` only): uploads bytes + `LineStyleUniform`
   with that `halfWidthRange` (RibbonBuffers.swift:29).
5. `TransitLine.metal:37-45` (**SAME md5**): nearest-sample style texture,
   `halfWidth = mix(halfWidthRange, s.r)`, vertex expanded by
   `texCoord.y·offset + halfWidth`; fragment alpha from iso-alpha atlas
   (linear, mip lod by derivative). Casing pass (pass 1) therefore renders
   `outer` wide in casing colour under the `fill`-wide pass 2: border =
   `stroke` pt per side, colours from the same sheet rows.

Conclusion: JTM casing/border widths and colours come from the **same**
tables through the **same** code. The only ways JTM could diverge were
host-level: wrong sheet (§5.1 — correct), wrong period (§3 — was buggy,
fixed), wrong target format (§3 — was buggy, fixed), or wrong pack
(§2.3 — byte-identical). No JTM-side style override of fill/stroke/colours
was found in TransitCore/RailMetal (diffs in §2 touch none of these paths).

## 5. Retina vs non-retina transfer (addendum)

### 5.1 Sheet selection

`RailStyleResources.isRetina(contentScale:)` = `Float(contentScale) > 1.9`
(RailStyleSheet.swift:20-22, **SAME md5** both apps).
`StylePack.sheet(contentScale:)` picks sec4 (2×) or sec3 (1×) by that test
(StylePack.swift:206-232, **SAME**).

Harness (temporary SwiftPM executable against built JTM TransitCore,
loading the actual shipped `style.pack` by URL; sheet identity checked via
`lineStyles` object identity):

```
cs=1.0  retinaSheet=false oneXSheet=true
cs=1.9  retinaSheet=false oneXSheet=true
cs=2.0  retinaSheet=true  oneXSheet=false
cs=3.0  retinaSheet=true  oneXSheet=false
lineStyles 1x records=78 stops=687
lineStyles 2x records=78 stops=854
iconStyles 1x rows=3888 2x rows=3888
```

So JTM's hardcoded loader arguments (`sheet(contentScale: 2)` /
`(contentScale: 1)`, MetalRailHost.swift:383-384) are **correct**:
`sheet(contentScale:)` only thresholds at 1.9, so passing literal 2/1
selects exactly the retina/oneX sheets, identical objects to the demo's
loaders (demo AppModel.swift:156-162). The coordinator picks per-restyle
from the live camera `contentScale` (RenderCoordinator.swift:166,184,
identical logic). **No scale hardcoding bug.** A future @3× sheet would
require pack+reader changes in both apps equally; neither has one.

### 5.2 Line widths per scale (actual pack sections, via harness)

Widths are in **pt** (scale-independent units); device px = pt ×
contentScale. At contentScale 3 both apps resolve the **2× sheet values**
in pt, i.e. 3·pt device px.

| Query (period light) | z | 1× fill / stroke / outer (pt) | 2× fill / stroke / outer (pt) |
|---|---|---|---|
| rail (rt2, rec 3571) | 8 | 1.30 / 0.0 / 1.30 | 0.90 / 0.5 / 1.9 |
| rail | 14 | 2.25 / 0.0 / 2.25 | 2.00 / 0.0 / 2.00 |
| rail | 16 | 3.25 / 0.0 / 3.25 | 3.00 / 0.0 / 3.00 |
| hsr (rt101, rec 3595) | 8 | 2.00 / 0.0 / 2.00 | 2.00 / 0.5 / 3.0 |
| hsr | 14 | 3.00 / 0.0 / 3.00 | 3.00 / 0.0 / 3.00 |
| urban (rt0, rec 3605) | 8 | 1.30 / 1.0 / 3.30 | 0.70 / 0.25 / 1.20 |
| urban | 14 | 2.25 / 1.0 / 4.25 | 2.00 / 0.5 / 3.00 |
| urban | 18 | 4.25 / 1.0 / 6.25 | 4.00 / 0.5 / 5.00 |
| bus (rt3, rec 3639) | 8 | 1.30 / 1.0 / 3.30 | 0.80 / 0.5 / 1.80 |
| bus | 15 | 1.50 / 0.45 / 2.40 | 1.50 / 0.6 / 2.70 |

(Dark period: same widths; casing colour `#060607ff` instead of white —
samples from harness run.) Record ids agree across scales; stops differ
(687 vs 854) and stroke/border values differ materially at low zoom —
which is why §5.1 sheet-selection correctness matters. Both apps execute
the identical `RailStyleTable` code on the identical pack, so per-scale
values above are exactly what each app draws at cs 1 / 2 / 3
(cs3 = 2× row × 3 device px per pt; style-texture byte quantisation is
per-tile over pt values and scale-independent).

### 5.3 Station art buckets and texel sizes

`StationArtwork.artScale(contentScale:) = contentScale > 1 ? 2 : 1`
(StationIconStyle.swift:105, **SAME md5**), with the source comment
(StationIconStyle.swift:103-104): "a 3× display draws the 2× art" —
Apple's own `ceil(contentScale)` behaviour capped by shipped art.
Harness: `artScale: cs1=1 cs1.5=2 cs2=2 cs3=2`.

Pack reality (parsed from the shipped file's sec6 directory, §1.1):
67 dot-art keys @1×, 67 @2×, **zero @3×**; sec7 MPOI entries
`{1: 780, 2: 780}`; sec5 logo masks `{1: 132, 2: 132}`. There is no @3×
data to fall back *from* — 3× displays in **both** apps use 2× texels.

Texel sizes (sec6, matched key pairs `1/<key>` → `2/<key>`, 67/67 pairs):

| Art key | 1× texels | 2× texels |
|---|---|---|
| TRANSIT-Fallback group 2 / 3 / 4 | 16×16 / 18×18 / 22×22 | 30×30 / 34×34 / 42×42 |
| 0x10016 value 0 group 5 (ordinary dot) | 11×12 | 16×17 |
| 0x10016 value 0 group 2 | 6×7 | 10×11 |

Quad size in device px = `artTexels × imageScale` (0x1db, from the
per-scale icon sheet; StationIconRenderer `anchored()`, identical code).
Harness (r13 attribute set, light): z14 `imageScale` 1× = 1.0,
2× = 0.8984375; z18 2× = 1.1796875 (record 3727 both scales).
Sampling: `TransitNode.metal:81,92` **linear** filter, clamp-to-edge;
atlas texture `mipmapped: false` (StationIconRenderer atlas build).
So at cs=3 the 2× texels are magnified 1.5× by linear filtering with no
mip chain — soft but faithful to demo/Apple behaviour. **Verdict:
intentional (shared-code) platform adaptation gap, not a transfer bug.**
Generating @3× art is offline pack work (noted as future work in
`apple-rail-rendering-plan.md:170`); both apps would need the same new
sec6/sec7 scale-3 keys plus an `artScale` bucket change in the shared file.

Capsule (elongated) icons slice the atlas with `s = Int(contentScale)`
(StationIconRenderer `capsule()`), so cs=3 slices a 3-px column from 2×
art — same shared-code behaviour in both apps.

### 5.4 Text/sprite scaling

- Glyph sprites: rasterised at the **live camera contentScale**
  (`LabelSpriteComposer.update(…, scale:)` → `renderText` tpp = scale ×
  halo ratio; `quads(contentScale:)` multiplies pt sizes to px) —
  identical code (LabelSprites diff is only the UIFont split, §2.2).
  At cs=3 glyphs rasterise at 3× and stay crisp in JTM exactly as demo.
  Sprite textures `mipmapped: false`, shader linear/clamp
  (`LabelSprite.metal:58,73`).
- Logo/shield sprites: mask/image chosen by the **style's** contentScale
  (1 or 2 from the active sheet), then quad-scaled by camera cs — at cs=3
  shield art stretches like station art, in both apps (shared code).
- JTM hardcoding scan: the only literal scale arguments in the host are
  the two loader closures (§5.1, bucket-equivalent). Camera contentScale
  is the real trait display scale (§3); sprite update/quads use
  `encodeCamera.contentScale` (MetalRailHost.swift:919-931). No
  `scale = 1` rendering hardcode exists in TransitCore/RailMetal
  (full-tree md5 diff, §2).

### 5.5 Shader sampling summary (all shaders md5-identical)

| Shader | Sampling |
|---|---|
| TransitLine | style texture **nearest** (per-tile quantised bytes must not blend); iso-alpha atlas linear + mip, lod from derivatives × imageWidth |
| TransitNode | atlas **linear**, clamp; atlas has no mips |
| LabelSprite | **linear**, clamp; sprite textures no mips |
| Composite | `texture.read` ( no filtering; used only by demo's MSAA drawOver path) |

## 6. Fixes and deferred divergences

### Fixes made by this audit

**None.** No proven copy/transfer mistake was found in the final state of
`TransitCore/**` or `RailMetal/**`, so no file was edited there and no demo
copy needed syncing by this audit. (Demo `Types.swift`/`LabelLayout.swift`/
`StationIconStyle.swift` converged to the JTM md5s during the audit window
— observed in the final rerun, not edited by this audit.)

Two host bugs **were** present at audit start and are already fixed in the
JTM working tree (verified by reading current code; not edited by this
audit):

1. Non-sRGB renderer/drawable format — MetalRailHost.swift:201-205 now
   sets `colorPixelFormat = .bgra8Unorm_srgb` before creating the renderer.
2. Host-wide dark-period guard stranding later packs in light rows —
   MetalRailHost.swift:407-411 now guards per-coordinator.

If either fix is absent in the tree the parent session finally ships,
re-apply exactly those lines.

### Deferred intentional divergences (do not "fix" by sync)

- `stationDotsOnly` JTM profile (plain dots; no operator art/shields in layout).
- RibbonCenterlines exact-tpp + strict empty runs (JTM) vs memoised quantised tpp + unshifted fallback (demo).
- TripScene/TripPack/TripDataSource JTM trip-layer rework; demo endpoint-candidate/smooth-attach features not ported.
- LabelSprites iOS font-design approximation (`.compact`/`.condensed` → `.traitCondensed`).
- sampleCount 1 vs demo 4× MSAA (documented perf decision, §3).
- BaseMapDimming wash (JTM product requirement).
- No @3× art/sheet anywhere (both apps; shared limitation, §5.3).

## 7. Verification (host only, no simulator)

- Exact-name process check before builds (`pgrep -x swiftc/swift/xcodebuild`
  — note: `pgrep -f 'swift build'` self-matches waiting shells; exact-name
  checks showed no compiler running).
- `swift build --package-path ios/RailKit --target TransitCore --target RailMetal`
  → `Build complete!` (twice, first + final state).
- `xcrun swiftc -parse ios/RailMap/Map/MetalRailHost.swift` → `PARSE-OK`.
- Demo focused tests (demo copy untouched by this audit; run as style-basis
  evidence): `swift test --package-path transit-style-test-app --filter
  'StyleSheetScaleTests|StationIconStyleTests|StyleTableTests'` →
  `Executed 43 tests, with 0 failures`.
- Pack quantification: Python LZFSE decompression of the shipped
  `style.pack` (header/sections/strings/sec5/sec6/sec7 parsed per
  `StylePack.swift` directory formats) + Swift harness against built
  TransitCore resolving real sheet values (§5.1-5.2). Harness and probe
  scripts were kept outside both repos (opencode temp dir).

## 8. Bottom line

The style transfer is correct: byte-identical `style.pack`, md5-identical
style-resolution/render code, identical shaders, and correct 1×/2× sheet
and art selection at cs 1/2/3 (3× = 2× sheet/art in pt/texels, by shared
design). The two real defects found were host wiring (pixel format,
dark-period guard), both already fixed in the current working tree.
Remaining deltas are documented intentional divergences (§6), led by
`stationDotsOnly`, sampleCount 1, the TripScene rework, and the iOS font
approximation.
