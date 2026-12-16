# Pack transfer audit — database/pack transfer into JTM iOS (2026-12-12)

**Question:** is the build transferring the *correct version* to the *correct
folder*? Both iOS (simulator/device) and Mac Catalyst.

**Verdict: yes, today — byte for byte.** All 9 files in both on-disk bundles
(iOS-sim `Debug-iphonesimulator`, built 2026-12-11 23:30; Catalyst
`Debug-maccatalyst`, built 2026-12-11 23:55) are MD5-identical to their demo
sources. Layouts are correct per platform (files at iOS bundle root;
`Contents/Resources` on Catalyst), and the runtime resolvers find them there.
The one real hazard found is latent, not active: nothing guarded a
railpack/trippack generation mismatch if the demo side rebuilds trippacks
with `--skip-railpack`. A minimal warning guard was added to
`ios/build-scripts/06-packs.sh` (see §6). The reported dark-mode style
difference is **not** explained by transfer (see §7).

Scope respected: edits only in `ios/build-scripts/06-packs.sh` plus this doc.
No loader code touched; needed loader-side observations are reported in §5/§7.
No emulator/simulator run. No `xcodebuild` run (see §8 deferral).

---

## 1. Transfer map

Sources: demo repo `/Users/sager/GitHub/transit-style-test-app`.
Script step for every row: `ios/build-scripts/06-packs.sh` (invoked by
`ios/copy-rail-packages.sh`, Xcode script phase "Copy rail packages").
Bundle root = `~/Library/Developer/Xcode/DerivedData/RailMap-eczlfcbuuprhhvelmaptgghksecs/Build/Products/`.

| File | Source path | Size | Source mtime | MD5 (source = iOS bundle = Catalyst bundle) | iOS sim bundle path | Catalyst bundle path | Runtime resolver hit |
|---|---|---|---|---|---|---|---|
| japan.railpack | `build/japan/japan.railpack` | 11,679,610 | 2026-12-10 21:59:39 | `a54d750f9b08238b3345c56ee2fddddd` | `Debug-iphonesimulator/RailMap.app/japan.railpack` | `Debug-maccatalyst/RailMap.app/Contents/Resources/japan.railpack` | `MetalRailHost.loadPacks` `Bundle.main.url(forResource:"japan", withExtension:"railpack")` → `TilePack(url:)` |
| taiwan.railpack | `build/japan/taiwan.railpack` | 646,006 | 2026-12-10 08:28:23 | `ac712102d36e1384d5a52fd05516a18a` | `…/RailMap.app/taiwan.railpack` | `…/Contents/Resources/taiwan.railpack` | same, `"taiwan"` |
| hk.railpack | `build/japan/hk.railpack` | 149,454 | 2026-12-10 08:26:21 | `37c2483d7a6305c45307d5b7f27f34ac` | `…/hk.railpack` | `…/Contents/Resources/hk.railpack` | same, `"hk"` |
| mo.railpack | `build/japan/mo.railpack` | 11,416 | 2026-12-10 08:26:12 | `1f6f375b031b01a435c336379e58e0ed` | `…/mo.railpack` | `…/Contents/Resources/mo.railpack` | same, `"mo"` |
| japan.trippack | `build/japan/japan.trippack` | 2,728,089 | 2026-12-11 23:00:04 | `bad13d8e3154833c327570a226792a7f` | `…/japan.trippack` | `…/Contents/Resources/japan.trippack` | `MetalRailHost.loadPacks` `Bundle.main.url(… withExtension:"trippack")` → `TripPack(data:)` (`.mappedIfSafe`) |
| taiwan.trippack | `build/japan/taiwan.trippack` | 293,693 | 2026-12-11 23:03:10 | `cc227d934f42859d748a95275e62703b` | `…/taiwan.trippack` | `…/Contents/Resources/taiwan.trippack` | same, `"taiwan"` |
| hk.trippack | `build/japan/hk.trippack` | 36,574 | 2026-12-11 23:03:10 | `eba320229ee1e9558e4e0032ae22aad3` | `…/hk.trippack` | `…/Contents/Resources/hk.trippack` | same, `"hk"` |
| mo.trippack | `build/japan/mo.trippack` | 6,001 | 2026-12-11 23:03:09 | `900e4f101f778adf7eb16df4345b0670` | `…/mo.trippack` | `…/Contents/Resources/mo.trippack` | same, `"mo"` |
| style.pack | `Resources/Style/style.pack` | 796,782 | 2026-12-02 11:48:27 | `70a95b50931b676415131ec68973d2d1` | `…/style.pack` | `…/Contents/Resources/style.pack` | `StylePack.shared` candidate #1 `Bundle.main.url(forResource:"style", withExtension:"pack")` |

Notes:

- `cp -p` in 06-packs.sh preserves source mtimes, so bundle mtimes above equal
  source mtimes on disk (verified), not build time.
- `all.railpack` / `all.trippack` in `build/japan` are **not** copied and must
  not be: JTM loads only `japan/taiwan/hk/mo` (`MetalRailHost` names list and
  `packNameByCountry` have no `"all"`). `all` is a demo-only combined dataset
  (demo `AppModel.datasets` includes it; demo loads it from `packDir`, not its
  bundle — the demo `.app` contains only `style.pack` + fixture railpacks).
- Older DerivedData apps (`JTM-…` Nov 28) contain no packs at all; they predate
  06-packs.sh. Not relevant to current builds.

## 2. Folder correctness (iOS vs Catalyst)

Orchestrator (`ios/copy-rail-packages.sh:30-34`):

```sh
if [ -n "${BUILT_PRODUCTS_DIR:-}" ] && [ -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]; then
    target_dir="$BUILT_PRODUCTS_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
else
    target_dir="${1:?usage: copy-rail-packages.sh <destination>}"
fi
```

This is the canonical Xcode resources destination: iOS →
`$BUILT_PRODUCTS_DIR/RailMap.app` (bundle root), Catalyst →
`$BUILT_PRODUCTS_DIR/RailMap.app/Contents/Resources`. Evidence:

- `xcodebuild -showBuildSettings` (iOS sim destination): `BUILT_PRODUCTS_DIR`
  set, `UNLOCALIZED_RESOURCES_FOLDER_PATH = RailMap.app` (non-empty), so the
  formula resolves to the `.app` root dir. (The same query with a Catalyst
  destination fell back to generic iOS settings under this Xcode; Catalyst
  evidence is empirical from the built bundle instead.)
- On-disk Catalyst bundle: all 9 packs under `Contents/Resources/`, **none** at
  `.app` root (root contains only `Contents/`). On-disk iOS-sim bundle: all 9 at
  bundle root. Both findable by `Bundle.main.url(forResource:withExtension:)`,
  which searches the bundle's resource dir (`Contents/Resources` on Catalyst)
  by platform design. The host never hand-builds bundle paths for packs
  (grep: no `bundlePath`/`resourceURL` path construction in `MetalRailHost`).
- Empty-env behavior (tested): with `BUILT_PRODUCTS_DIR` set but
  `UNLOCALIZED_RESOURCES_FOLDER_PATH` empty and no `$1`, the orchestrator exits
  1 with the usage error **before any copy** — loud failure, never a silent
  wrong folder. This is the right failure mode; no hardening added (a guessed
  fallback could write Catalyst files somewhere `Bundle.main` does not search).
- pbxproj phase is correct as-is: `RailMap.xcodeproj/project.pbxproj:263-277`,
  phase after Resources, `alwaysOutOfDate = 1`, runs `"$SRCROOT/copy-rail-packages.sh"`,
  no declared inputs/outputs to go stale. No edit needed.

## 3. Runtime resolution (code-read verdicts)

- **Railpacks/trippacks:** `RailMap/Map/MetalRailHost.swift:318-348`
  (`loadPacks`): names `["japan","taiwan","hk","mo"]`, `Bundle.main.url` for
  both extensions, no repo/packDir fallback. Missing railpack → slot skipped +
  error log; missing/corrupt trippack → `tripPack = nil` + error log, slot
  still loads (`ownsRideDrawing` then falls back to legacy drawing). Cache
  namespace `tripVersion = SHA256(trippack bytes)` (L330) feeds
  `"pack-v1|<name>|<tripVersion>"` (L510), so a trippack change invalidates
  compiled-trip caches. No transfer-masking path exists for packs.
- **style.pack:** `RailKit/Sources/TransitCore/StylePack.swift:36-55`
  candidates in order: (1) bundle root `style.pack`, (2) bundle `Style/`
  subdir, (3) `resourceURL/Style/style.pack`, (4) `resourceURL/style.pack`,
  (5) repo fallback from `#filePath` → `…/RailKit/Resources/Style/style.pack`.
  **In JTM that fallback path does not exist** (no `RailKit/Resources/` in this
  repo; verified by `ls`/`find` — JTM contains no `style.pack` outside bundles),
  so on this Mac the bundle candidates (verified present) are what resolve;
  the fallback cannot mask a bundle-transfer bug in JTM. Candidates 1 and 4
  both hit the transferred file anyway. Contrast demo: its fallback resolves
  to the real `transit-style-test-app/Resources/Style/style.pack` (live), but
  bundle candidates still come first there too.
  ⚠ Owner note (not edited — outside this audit's ownership): the JTM
  `StylePack.shared` repo fallback is dead code left from the lift. Either
  delete it or point it at the demo sibling deliberately; today a missing
  bundle `style.pack` on a dev Mac `fatalError`s (loud) instead of silently
  using the demo file. Also note `#filePath` is a build-machine path — on a
  device it never resolves, which is harmless only because bundle comes first.
- **Tests can mask transfer bugs (test-only):**
  `RailMapTests/Map/SystemTripsMetalCompileTests.swift:71-76` falls back to
  `transit-style-test-app/build/japan/<name>.trippack` when the bundle lookup
  fails. App code has no such fallback. Flagged for the test owner.
- **Loader code identity:** `StylePack.swift`, `TilePack.swift`,
  `RailStyleTable.swift`, and the `Period` enum (`light=0, dark=1`) in JTM
  TransitCore are byte-identical to demo RailCore (diff-verified).
  `TripPack.swift` differs only by added public memberwise inits in JTM;
  `RenderCoordinator.swift` differs only by `stationDotsOnly` profile plumbing;
  `TripScene.swift` differs (409 diff lines) with **zero** dark/period/color
  lines in the diff (grep-verified).

## 4. Version coherence (railpack ↔ trippack pairing)

Headers (parsed directly):

- All railpacks: `RLPK` **v7**, 10 levels. `TilePack.version == 7` on both sides.
- All trippacks: `TRPK` **v2** (LZFSE), and every one carries the **v2.1 `ICH1`**
  interval-chain sub-table (probe-verified magic `0x31484349`):
  japan 9,573 entries / 30,468 pieces (matches handoff §5 figures),
  taiwan 548/548, hk 431/431, mo 14/14.
- style.pack: `STPK` v1, LZFSE 0x0801. Canonical source is demo
  `Resources/Style/style.pack`, built by `tools/build_style_pack.py` from
  `Fixtures/sources/style/` (2026-12-02). The only other copies are demo `.app`
  bundles — MD5-identical. 06-packs.sh copies the canonical file. Correct.

Generation timeline (the `--skip-railpack` hazard, checked):

| Artifact | Built | From |
|---|---|---|
| taiwan/hk/mo `.railpack` | 2026-12-10 08:26–08:28 | converter packages of that morning |
| japan `.railpack` (+`japan-report.json`) | 2026-12-10 21:59 | `converted/japan/package` (mtime 2026-12-10 21:56–21:57, unchanged since) |
| `all.railpack` / `all.trippack` | 2026-12-11 21:53 / 22:10 | (demo-only; not transferred) |
| tw/hk/mo converter packages regenerated | 2026-12-11 22:06–22:07 | `build_region_packages.py` (edited 2026-12-11 21:43) |
| per-region `.trippack` (incl. japan) | 2026-12-11 23:00–23:03 | `build_trip_alignment.py` (edited 2026-12-11 23:03) — i.e. a `--skip-railpack`-style rebuild: trippacks new, railpacks old |

Ordinal-range probe (python + `libcompression` LZFSE decompress of the actual
files; railpack level link counts cross-checked with the demo's own
`railpack dump` binary, Dec 11 21:52 build). Trippack `ChainPiece.levelLinkOrd`
maxima vs containing railpack's per-zoom link counts — **in range at every one
of the 40 region×zoom cells**, with tight fits that only make sense if the
trippacks were computed against the same level tables the railpacks embed:

- japan: z2 206/207, z3 211/212, z5 3438/3439, z7 10302/10304, z9 11435/11436,
  z10 11734/11735, z11 10845/10862, z13–15 10848–10851/10865–10868.
- taiwan: z3 10/11, z5 227/229, z7 267/269, z9 538/550, z10 607/619, z11–15 537/547 (z2 empty/empty).
- hk: z7 30/60, z9 35/125, z10 35/130, z11–15 17/300. mo: 10/14 at z7–15.
- Station ordinals: japan max 9958 (9,980 recs), taiwan 586, hk 290, mo 18 —
  consistent with the railpacks' station tables.

Residual risk, stated plainly: range-tightness proves the level tables have
the same sizes (and, given deterministic builders, almost certainly the same
ordering), but counts alone cannot prove *identity* per ordinal. Identity
proof requires rebuilding railpacks from the Dec 11 converter packages and
MD5-comparing — demo-repo work, outside this audit's ownership and not run.
Also note demo-side builder files are uncommitted (`build_region_packages.py`,
`build_trip_alignment.py`, `tile_levels.py` modified vs Dec 3 commit), and
`tile_levels.py` changed 2026-12-10 20:55 (after tw/hk/mo railpacks, before
japan railpack) — geometry taper, not topology ordering, per its tests.

Other version notes:

- Handoff MD5s (`ios/docs/handoff-2026-12-11.md:162-165`, snapshot 22:35) no
  longer match the per-region trippacks (rebuilt 23:00–23:03, after the
  snapshot) — expected churn, not drift. Its `all` MD5 is 30 chars (truncated
  in transcription) vs the actual 32-char `916717835957fb8011d92f5c3d5a0ea0`;
  ignore that string.
- No builder log in the demo repo covers the Dec 10/11 pack builds
  (`build/last-build.log` is Dec 10 02:32); timelines above come from file
  mtimes + handoff + git status.

## 5. Mismatches found, ranked

1. **Latent (medium): unguarded generation pairing in 06-packs.sh.** Any
   `--skip-railpack` trippack rebuild silently pairs with older railpacks.
   Currently coherent (§4 probe), but nothing would catch the day it isn't.
   → Fixed with a warning guard (§6).
2. **Info: style.pack repo fallback is dead in JTM** (§3). Cannot mask
   transfer bugs; bundle wins regardless. Divergence from demo noted for the
   TransitCore owner; not edited (ownership).
3. **Info: test-only trippack fallback to the demo checkout** (§3) can mask a
   bundle-transfer bug in tests. App code unaffected. For test owner.
4. **No wrong-folder or wrong-version transfer exists in the current bundles.**
   Dec 11 23:30/23:55 builds captured the Dec 11 23:00–23:03 sources exactly.

## 6. Fix applied

`ios/build-scripts/06-packs.sh` (only file changed besides this doc):

- Header comment (lines 8–13): documents that a trippack joins its railpack by
  level ordinals and must come from one generation.
- New post-copy guard (lines 53–63): for each region, if
  `<region>.trippack` is newer than `<region>.railpack` in `$DEMO_PACKS_DIR`,
  print a stderr warning advising a paired rebuild via demo
  `tools/build_region_packages.py`. Warning-only (never fatal): japan is the
  legitimate case today (newer trippack, unchanged converter package), so a
  hard failure would be wrong. Exit codes and copied bytes are unchanged.

No changes to `copy-rail-packages.sh` (target-dir formula correct, §2) or to
`project.pbxproj` (phase correct, §2).

## 7. Dark-mode symptom: transfer ruled out; precise host suspects

Not edited here (ownership: report only). The style inputs are identical on
both sides: same `style.pack` bytes, byte-identical style/TilePack/Period
code, same railpack files demo loads. `Period` encoding matches
(`light=0/dark=1`, `TransitCore/Types.swift:80` = demo `Types.swift:80`);
`RenderSettings` defaults match (`period=.light`, `increaseContrast=false` —
and `increaseContrast` is never set in `MetalRailHost`). JTM applies period
from `traitCollection.userInterfaceStyle` at coordinator creation and on
trait changes (`MetalRailHost.swift:277-279, 397-411`), same coordinator code
path as demo (`AppModel.apply`, `MapContainerView:177` effectiveAppearance).

Suspects for the host owner, in order:

1. `MetalRailHost.swift:385` creates the coordinator with
   `HostLabelProfile(stationDotsOnly: true)`; demo uses the default profile
   (`stationDotsOnly: false`). This changes station-dot/shield rendering
   plumbing (`RenderCoordinator` diff is exactly this), the most concrete
   JTM-vs-demo divergence in the style path. Check whether the dark symptom
   includes dots/shields.
2. Sheet loaders hardcode content scales (`MetalRailHost.swift:383-384`:
   retina = scale 2, oneX = scale 1). Demo picks from the screen's actual
   backing scale (`AppModel.swift:156`). On a @1x-configured display/simulator
   JTM would still use the 2x sheet for the retina slot — check
   `RailStyleResources.isRetina` selection against the camera's
   `contentScale` in JTM's `RenderCoordinator.frame` path if colors differ
   subtly between 1x/2x sheets.
3. Trip mesh dark handling: `TripMeshKey.dark` (`MetalRailHost.swift:479`)
   invalidates the mesh on appearance change; verify the rebuilt mesh actually
   restyles (vs reusing cached threads) by comparing with demo
   `TripLayerModel` on a dark toggle — code-reading only here.

## 8. Verification evidence

- **MD5 source-vs-bundle, all 9 files, both bundles:** MATCH (§1 table;
  computed with python/md5 over the on-disk `.app`s, 2026-12-12).
- **Dry-run of the edited script** into temp dirs shaped like both layouts
  (`RailMap.app/` and `RailMap.app/Contents/Resources/`): exit 0, all 9 MD5s
  MATCH sources in both, 4 pairing warnings on stderr. (Probe kept out of the
  repo; rerun = run `06-packs.sh` with any target dir + `md5`.)
- **Existing focused test:** `sh ios/tools/test-packs-bundle.sh` → PASS (9 files
  landed size-equal, both loud-failure cases exit non-zero; warnings present).
- **Orchestrator empty-env:** exits 1 with usage, zero copies (§2).
- **Ordinal probe:** §4 (python LZFSE parse of all 8 pack files + demo
  `railpack dump` cross-check of level link counts).
- **Deferred:** fresh Catalyst build verification. `xcodebuild` was held by
  another agent (PID 11345) during this audit; the only script change is
  post-copy stderr warnings, which cannot alter copied bytes (proven by the
  dry-run above using the edited script), and both Dec 11 bundles already
  prove the copy logic end-to-end. Next scheduled build re-verifies for free;
  expect the 4 pairing warnings in the build log until the demo side rebuilds
  railpacks or the packages settle.

## 2026-12-15 · Joban and JSON opening

The Japan routing source in transit-style-test-app/Fixtures/sources/trip-japan
now includes the J-Village west platform and the N02-25 common track to
Hirono. The existing itinerary-2027/joban.py generator runs on a staging
copy of rail-f6.db and geom.bin and skips a completed run. Publish the pair
together. Rebuild japan.trippack against the same display graph as the railpack.
The app build checks interval 001571–001582 before Sanyo infill. A stale
Japan pack must be regenerated. The existing rail.db mirror already has
interval 5098, with different platform reference points from the routing graph.

The rebuilt pack adds one interval, changes only the adjacent 001562–001571
chain and removes none. Standalone solver checks must
include the app's physical-rail-junctions.json for the Nippori and Joetsu-Myoko
joins. All 447 legs of the 47-trip candidate compiled with no gaps.
The four upstream pack timestamp warnings remain. No user trips were committed
by this check. See the external transit-upcoming-20261215/Import-issues.md.
