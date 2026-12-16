#!/bin/sh
# Xcode build phase: put the shipped rail packages into the app bundle.
#
# They are read straight out of app/public/rail rather than copied into the
# iOS target's own sources, because `*-2025.json` is a cross-language data
# contract (REFACTOR_FOR_SWIFT_FORK_PROMPT.md §三 contract 7). A second
# committed copy is a copy that drifts: the first time a package is
# regenerated and the iOS one is not, the two apps disagree about where a
# railway is and nothing reports it.
#
# Run standalone for a non-Xcode build, or let the "Copy rail packages" phase
# run it. When run outside Xcode it needs a destination as $1.
#
# The work itself lives in build-scripts/01-*.sh .. 06-*.sh, run below in
# the monolith's original order: retired-region pruning, country packages,
# display bake + route datasets, logos, then the pre-revision copies and
# the resource-revision snapshot, then the demo transit/style packs.
# This file only resolves the directories those subsections need: the ios
# dir ($here), app/public/rail ($source_dir) and the bundle destination
# ($target_dir, from the Xcode
# environment or $1). The subsections receive them explicitly as $1/$2/$3 —
# nothing is exported between them, and a subsection failure aborts the
# phase under set -e, exactly as the corresponding inline failure did in
# the monolith.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
source_dir="$here/../app/public/rail"

if [ -n "${BUILT_PRODUCTS_DIR:-}" ] && [ -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]; then
    target_dir="$BUILT_PRODUCTS_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
else
    target_dir="${1:?usage: copy-rail-packages.sh <destination>}"
fi

"$here/build-scripts/01-prune-retired.sh" "$here" "$source_dir" "$target_dir"
"$here/build-scripts/02-copy-packages.sh" "$here" "$source_dir" "$target_dir"
"$here/build-scripts/03-display-bake.sh" "$here" "$source_dir" "$target_dir"
"$here/build-scripts/04-logos.sh" "$here" "$source_dir" "$target_dir"
"$here/build-scripts/05-revisions.sh" "$here" "$source_dir" "$target_dir"
"$here/build-scripts/06-packs.sh" "$here" "$source_dir" "$target_dir"

# Complete the bundled station and loop tables without changing upstream packs.
python3 -I "$here/build-scripts/japan-infill.py" "$target_dir/taiwan.trippack" "$source_dir/tw-2025.json"
python3 -I "$here/build-scripts/japan-infill.py" "$target_dir/japan.trippack" "$source_dir/jp-2025.json"

echo "copied map, route, localization and sample resources into $target_dir"
