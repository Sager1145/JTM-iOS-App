#!/bin/sh
# 05-revisions.sh — pre-revision copies/prunes and revision snapshot.
# Copies the matched-routes/matched-stops pair, prunes legacy sample-data
# directories, copies the string catalog as Localizable.json and the
# train-store / special-sample stores, then snapshots resource revisions
# via tools/rail_resource_revisions.py. Those copies originally sat
# immediately before the revisions step, so they stay here, in order,
# ahead of it.
# Extracted verbatim from copy-rail-packages.sh lines 240-310.
# Part of copy-rail-packages.sh; edit there in this subsection file.
# ios/copy-rail-packages.sh is the thin orchestrator: it resolves the ios
# dir, the app/public/rail source dir and the bundle target dir, then runs
# build-scripts/01-*.sh .. 05-*.sh in order with those three values as
# $1/$2/$3 (here/source_dir/target_dir below). No state is exported between
# subsections; they run as separate processes under the original set -eu.
set -eu

here="${1:?usage: 05-revisions.sh <ios-dir> <source-dir> <target-dir>}"
source_dir="${2:?usage: 05-revisions.sh <ios-dir> <source-dir> <target-dir>}"
target_dir="${3:?usage: 05-revisions.sh <ios-dir> <source-dir> <target-dir>}"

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

# Prune retired legacy matched-routes/matched-stops JSON files if left from older builds.
for resource in matched-routes matched-stops; do
    rm -f "$target_dir/$resource.json"
done

# Bundled examples ship only as stores in the user schema (train-store*.json
# and special-samples/*.json) and resolve like any journey the reader adds.
# The web app's precomputed route parts are not bundled; remove copies an
# older build left behind.
for dataset in \
    sample-data sample-data-tw sample-data-hk sample-data-mo \
    new-year-grand-loop-data tokyo-limited-express-loop-data
do
    prune_owned_dir "$target_dir/$dataset"
done

# The string catalog goes in as raw JSON, under a .json name, and it lives in
# ios/Resources rather than ios/RailMap on purpose.
#
# Inside the target's synchronized folder Xcode would recognise a .xcstrings
# file and *compile* it into per-language .lproj/Localizable.strings, and the
# raw JSON would never reach the bundle. RailCore needs the raw file: the
# lookup rules here are the web app's, not Foundation's — a four-language
# fallback chain, a country-variant key rule, and {name} placeholders that
# String(format:) does not speak. NSLocalizedString implements none of that.
catalog="$here/Resources/Localizable.xcstrings"
if [ ! -f "$catalog" ]; then
    echo "error: missing $catalog — run: cd app && node scripts/build/build-port-fixtures.mjs" >&2
    exit 1
fi
cp -p "$catalog" "$target_dir/Localizable.json"

# Every sample itinerary the web app can load, under the same names. Same rule
# as the rail packages: read from app/data rather than copied into the iOS
# target, because they are the files the web app itself reads and a second
# committed copy is a copy that drifts.
#
# The four country stores plus the two special itineraries are exactly the set
# behind index.html's 載入*示例資料 buttons.
for store in train-store train-store-tw train-store-hk train-store-mo
do
    file="$here/../app/data/$store.json"
    if [ -f "$file" ]; then
        cp -p "$file" "$target_dir/$store.json"
    else
        rm -f "$target_dir/$store.json"
        echo "note: $file absent — that sample will not be offered" >&2
    fi
done

for sample in new-year-grand-loop tokyo-limited-express-loop; do
    file="$here/../app/data/special-samples/$sample.json"
    if [ -f "$file" ]; then
        cp -p "$file" "$target_dir/$sample.json"
    else
        rm -f "$target_dir/$sample.json"
        echo "note: $file absent — that sample will not be offered" >&2
    fi
done

# The service timetable has one canonical generated database. Snapshot it on
# every build (including committed WAL updates) instead of using the historical
# Swift-package copy. Revisions namespace persisted route caches by the exact
# shipped solver, sample and display resources, across all supported regions.
python3 "$here/tools/rail_resource_revisions.py" \
    --repo "$here/.." --bundle "$target_dir"
