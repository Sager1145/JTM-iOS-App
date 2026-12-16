#!/bin/sh
# 01-prune-retired.sh — initial bundle setup and retired-region pruning.
# Creates the bundle dir, copies physical-rail-junctions.json, then removes
# retired us/ca resources and retired cn/kr resources left by older builds.
# (The cn/kr entries the display builder generates are stripped in
# 03-display-bake.sh, after the builder runs.)
# Extracted verbatim from copy-rail-packages.sh lines 24-47.
# Part of copy-rail-packages.sh; edit there in this subsection file.
# ios/copy-rail-packages.sh is the thin orchestrator: it resolves the ios
# dir, the app/public/rail source dir and the bundle target dir, then runs
# build-scripts/01-*.sh .. 05-*.sh in order with those three values as
# $1/$2/$3 (here/source_dir/target_dir below). No state is exported between
# subsections; they run as separate processes under the original set -eu.
set -eu

here="${1:?usage: 01-prune-retired.sh <ios-dir> <source-dir> <target-dir>}"
source_dir="${2:?usage: 01-prune-retired.sh <ios-dir> <source-dir> <target-dir>}"
target_dir="${3:?usage: 01-prune-retired.sh <ios-dir> <source-dir> <target-dir>}"

# Builds consume the retained data snapshot. Standalone verification runners
# were retired; resource builders and runtime validation remain below.

mkdir -p "$target_dir"
cp -p "$here/../app/data/physical-rail-junctions.json" "$target_dir/physical-rail-junctions.json"
# Retired resources must disappear from incremental bundles as well.
for country in us ca; do
    for family in stations rail-sections station-readings station-names rail-history train-store; do
        rm -f "$target_dir/$family-$country.json"
    done
    rm -f "$target_dir/$country-2025.json"
done
rm -rf "$target_dir/rail/operator-logos/na"

# Retired regions (2026-12-10 decision): only jp/tw/hk/mo data ships. Prune
# any cn/kr resources an older incremental bundle left behind.
for country in cn kr; do
    for family in stations rail-sections station-readings station-names rail-history train-store; do
        rm -f "$target_dir/$family-$country.json"
    done
    rm -f "$target_dir/$country-2025.json"
    rm -f "$target_dir/registry-$country.json"
    rm -rf "$target_dir/sample-data-$country"
done
