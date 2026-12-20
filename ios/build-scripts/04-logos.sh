#!/bin/sh
# 04-logos.sh — operator/line badge artwork and SVG PNG companions.
# ditto-copies logos, line-logos, operator-logos and service-logos, verifies
# the rasterized companion set matches the SVG set exactly, then dittoes
# the rasterized badges into the bundle.
# Extracted verbatim from copy-rail-packages.sh lines 178-238.
# Part of copy-rail-packages.sh; edit there in this subsection file.
# ios/copy-rail-packages.sh is the thin orchestrator: it resolves the ios
# dir, the app/public/rail source dir and the bundle target dir, then runs
# build-scripts/01-*.sh .. 05-*.sh in order with those three values as
# $1/$2/$3 (here/source_dir/target_dir below). No state is exported between
# subsections; they run as separate processes under the original set -eu.
set -eu

here="${1:?usage: 04-logos.sh <ios-dir> <source-dir> <target-dir>}"
source_dir="${2:?usage: 04-logos.sh <ios-dir> <source-dir> <target-dir>}"
target_dir="${3:?usage: 04-logos.sh <ios-dir> <source-dir> <target-dir>}"

# Guard for directories this script fully owns: it deletes them before a
# `ditto` merge so resources removed from the source do not linger in the
# built bundle. Refuse to touch anything outside $target_dir.
prune_owned_dir() {
    dest="$1"
    if [ -z "$dest" ]; then
        echo "error: refusing to prune an empty path" >&2
        exit 1
    fi
    case "$dest" in
        "$target_dir"/*) rm -rf "$dest" ;;
        *)
            echo "error: refusing to prune non-bundle path $dest" >&2
            exit 1
            ;;
    esac
}

# The operator and line badges the C5 station popup draws.
#
# `OperatorBranding.logoForLine` returns a WEB PATH — `/rail/logos/<id>.png`,
# `/rail/line-logos/<key>.png` or `/rail/operator-logos/jp-badges/badge-NNN.png`
# — because the rule is ported verbatim from the JavaScript and the JavaScript
# hands those straight to an <img>. Copying the three directories under the
# same relative names means the native side can resolve a path by stripping the
# leading slash instead of maintaining a second mapping that could disagree
# with the ported one.
#
# ~6 MB over 519 files. That is the whole set: which badge a line draws is a
# per-line decision made by a table, so shipping a subset would mean shipping
# the table's answer rather than the table.
for family in logos line-logos operator-logos service-logos; do
    source="$source_dir/$family"
    if [ ! -d "$source" ]; then
        echo "error: missing $source — the station popup cannot draw its badges" >&2
        exit 1
    fi
    prune_owned_dir "$target_dir/rail/$family"
    /usr/bin/ditto "$source" "$target_dir/rail/$family"
done

# A standalone web checkout also contains Korean badges. The four native
# regions do not ship those assets. Validate the exact set copied below.
rm -f "$target_dir/rail/line-logos"/kr-*.svg \
    "$target_dir/rail/operator-logos/korail.svg" "$target_dir/rail/operator-logos/sr.svg"

# …and the PNG companions for the 95 of those files that are SVG.
#
# ImageIO ships no SVG decoder on iOS. macOS has one — which is why this went
# unnoticed: every host-side check of the artwork passes, and only the device
# and the simulator return nil. Roughly a quarter of the badge paths in the
# `station-display` fixture name an SVG, so a quarter of the popup's rows were
# falling back to the colour swatch.
#
# `rasterize-badge-svgs.swift` writes one PNG per SVG under the SVG's own name
# plus `.png`, and they land in the same directory as their sources, so a
# `.svg` path out of the branding table becomes a loadable file by appending
# four characters. No second naming scheme: the table still decides.
raster="$here/Resources/rail-badge-raster"
if [ ! -d "$raster" ]; then
    echo "error: missing $raster — run: swift ios/tools/rasterize-badge-svgs.swift" >&2
    exit 1
fi

# A set mismatch means artwork was added or removed without the companions
# being regenerated (a same-sized swap in one family offsetting a drop in
# another used to slip past a bare count). Caught here rather than at run
# time, where the symptom is one railway quietly wearing a colour swatch.
svg_list_file=$(mktemp)
png_list_file=$(mktemp)
trap 'rm -f "$svg_list_file" "$png_list_file"' EXIT
(cd "$target_dir/rail" && find logos line-logos operator-logos -name '*.svg' 2>/dev/null) | sed 's/\.svg$//' | sort >"$svg_list_file"
(cd "$raster" && find logos line-logos operator-logos -name '*.svg.png' 2>/dev/null) | sed 's/\.svg\.png$//' | sort >"$png_list_file"
badge_mismatch=$(comm -3 "$svg_list_file" "$png_list_file")
rm -f "$svg_list_file" "$png_list_file"
trap - EXIT
if [ -n "$badge_mismatch" ]; then
    echo "error: badge SVGs and rasterized companions disagree —" >&2
    echo "$badge_mismatch" | sed 's/^/       /' >&2
    echo "       run: swift ios/tools/rasterize-badge-svgs.swift" >&2
    exit 1
fi

/usr/bin/ditto "$raster" "$target_dir/rail"
