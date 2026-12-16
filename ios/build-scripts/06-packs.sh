#!/bin/sh
# 06-packs.sh — demo transit packs and style pack.
# Copies japan/taiwan/hk/mo .railpack files from the demo app's build
# output and style.pack from the demo app's Resources, keeping the demo
# filenames at the bundle root. Sources default to the sibling
# transit-style-test-app checkout (via $here/../../transit-style-test-app)
# and can be overridden with DEMO_PACKS_DIR / DEMO_STYLE_PACK.
# A .trippack joins its .railpack by integer level ordinals, so the pair
# must come from one generation: a trippack rebuilt newer than its
# railpack (e.g. tools/build_region_packages.py --skip-railpack in the
# demo repo) is copied anyway but flagged on stderr below, because the
# copy alone cannot prove the ordinals still line up.
# (Audit: ios/docs/pack-transfer-audit-2026-12-12.md.)
# Part of copy-rail-packages.sh; edit there in this subsection file.
# ios/copy-rail-packages.sh is the thin orchestrator: it resolves the ios
# dir, the app/public/rail source dir and the bundle target dir, then runs
# build-scripts/01-*.sh .. 06-*.sh in order with those three values as
# $1/$2/$3 (here/source_dir/target_dir below). No state is exported between
# subsections; they run as separate processes under the original set -eu.
set -eu

here="${1:?usage: 06-packs.sh <ios-dir> <source-dir> <target-dir>}"
source_dir="${2:?usage: 06-packs.sh <ios-dir> <source-dir> <target-dir>}"
target_dir="${3:?usage: 06-packs.sh <ios-dir> <source-dir> <target-dir>}"

demo_packs_dir="${DEMO_PACKS_DIR:-$here/../../transit-style-test-app/build/japan}"
style_pack="${DEMO_STYLE_PACK:-$here/../../transit-style-test-app/Resources/Style/style.pack}"

for pack in japan.railpack taiwan.railpack hk.railpack mo.railpack; do
    package="$demo_packs_dir/$pack"
    if [ ! -f "$package" ]; then
        echo "error: missing $package — build the demo packs (transit-style-test-app) first" >&2
        exit 1
    fi
    cp -p "$package" "$target_dir/$pack"
done

for pack in japan.trippack taiwan.trippack hk.trippack mo.trippack; do
    package="$demo_packs_dir/$pack"
    if [ ! -f "$package" ]; then
        echo "error: missing $package — build the demo packs (transit-style-test-app) first" >&2
        exit 1
    fi
    cp -p "$package" "$target_dir/$pack"
done

if [ ! -f "$style_pack" ]; then
    echo "error: missing $style_pack — the demo style pack is required" >&2
    exit 1
fi
cp -p "$style_pack" "$target_dir/style.pack"

# Generation-pairing guard (warning only, never fatal): both files were
# verified present by the copy loops above. A trippack newer than its
# railpack usually means a --skip-railpack rebuild in the demo repo;
# pairing is then only sound if the converter package behind both files
# did not change, which this script cannot see. Rebuild the pair
# together in that case.
for pack in japan taiwan hk mo; do
    if [ "$demo_packs_dir/$pack.trippack" -nt "$demo_packs_dir/$pack.railpack" ]; then
        echo "warning: $pack.trippack is newer than $pack.railpack — if it was rebuilt with --skip-railpack, rebuild the pair together (demo tools/build_region_packages.py) so level ordinals match" >&2
    fi
done
