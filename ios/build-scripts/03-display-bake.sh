#!/bin/sh
# 03-display-bake.sh — copy station-readings, station-names, and rail-history
# datasets and prune retired legacy JTM display-network / rail-sections /
# stations JSON outputs (replaced by *.railpack + *.trippack in 06-packs.sh).
set -eu

here="${1:?usage: 03-display-bake.sh <ios-dir> <source-dir> <target-dir>}"
source_dir="${2:?usage: 03-display-bake.sh <ios-dir> <source-dir> <target-dir>}"
target_dir="${3:?usage: 03-display-bake.sh <ios-dir> <source-dir> <target-dir>}"

# Prune legacy display-network bake (~20 MB) if an earlier build left it behind.
case "$target_dir/rail-display-network" in
    "$target_dir"/*) rm -rf "$target_dir/rail-display-network" ;;
esac

for country in jp tw hk mo; do
    if [ "$country" = "jp" ]; then
        suffix=""
    else
        suffix="-$country"
    fi

    # Prune retired legacy route-solver section datasets (~12.7 MB).
    rm -f "$target_dir/rail-sections$suffix.json"

    for family in stations station-readings station-names; do
        resource="$here/../app/data/$family$suffix.json"
        # The native JP table keeps only verified translations. The web
        # table can include character conversions for its own display rules.
        if [ "$country" = jp ] && [ "$family" = station-names ]; then
            resource="$here/Resources/jp-station-names.json"
        fi
        if [ ! -f "$resource" ]; then
            echo "error: missing $resource" >&2
            exit 1
        fi
        cp -p "$resource" "$target_dir/$family$suffix.json"
    done

    history="$here/../app/data/rail-history$suffix.json"
    if [ -f "$history" ]; then
        cp -p "$history" "$target_dir/rail-history$suffix.json"
    else
        rm -f "$target_dir/rail-history$suffix.json"
    fi
done
