#!/bin/sh
# 02-copy-packages.sh — per-country shipped packages.
# Copies the jp/tw/hk/mo <country>-2025.json packages and the optional
# per-region registry bundle. The stations/rail-sections/station-readings/
# station-names/rail-history route datasets originally follow the display
# bake in the monolith, so they remain in 03-display-bake.sh (after the
# bake) to preserve the original order of operations.
# Extracted verbatim from copy-rail-packages.sh lines 67-79.
# Part of copy-rail-packages.sh; edit there in this subsection file.
# ios/copy-rail-packages.sh is the thin orchestrator: it resolves the ios
# dir, the app/public/rail source dir and the bundle target dir, then runs
# build-scripts/01-*.sh .. 05-*.sh in order with those three values as
# $1/$2/$3 (here/source_dir/target_dir below). No state is exported between
# subsections; they run as separate processes under the original set -eu.
set -eu

here="${1:?usage: 02-copy-packages.sh <ios-dir> <source-dir> <target-dir>}"
source_dir="${2:?usage: 02-copy-packages.sh <ios-dir> <source-dir> <target-dir>}"
target_dir="${3:?usage: 02-copy-packages.sh <ios-dir> <source-dir> <target-dir>}"

for country in jp tw hk mo; do
    package="$source_dir/$country-2025.json"
    if [ ! -f "$package" ]; then
        echo "error: missing $package — is the repository complete?" >&2
        exit 1
    fi
    cp -p "$package" "$target_dir/$country-2025.json"
    # Optional identity bundle (ADR 0013 §10). Absent in a partial tree.
    registry="$here/../app/data/registry-bundle/$country.json"
    if [ -f "$registry" ]; then
        cp -p "$registry" "$target_dir/registry-$country.json"
    fi
done
