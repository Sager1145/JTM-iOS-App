#!/usr/bin/env bash
# The current app uses the Metal pack solver. Reproduce the registry fixture
# with the original version-28 Swift solver and today's data, in isolation.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
revision=00ca1476eb9e734ea348082e6e809fb243a0ea64
if ! grep -Eq '^const ROUTE_SOLVER_CACHE_VERSION = "28";' app/public/app-config.js; then
    echo "The pinned Swift history replay targets solver 28. Review the reference before updating." >&2
    exit 1
fi
scratch="$(mktemp -d "${TMPDIR:-/tmp}/jtm-history.XXXXXXXX")"
trap 'rm -r "$scratch"' EXIT
git archive "$revision" ios/RailKit | tar -x -C "$scratch"
ln -s "$root/app" "$scratch/app"
ln -s "$root/port-fixtures" "$scratch/port-fixtures"

# Only update the generator metadata. The archived test computes all inputs,
# including their digests, and compares every boundary and pinned result.
testFile="$scratch/ios/RailKit/Tests/RailCoreTests/History/RailHistoryPackageTests.swift"
sed -i.bak \
    -e 's|generator: "ios/RailKit/Tests/RailCoreTests/History/RailHistoryPackageTests.swift"|generator: "ios/tools/replay-history-registry.sh"|' \
    -e 's|regenerate: "JTM_REGENERATE_HISTORY_REGISTRY_DIFFERENCES=1 swift test .*"|regenerate: "JTM_REGENERATE_HISTORY_REGISTRY_DIFFERENCES=1 bash ios/tools/replay-history-registry.sh"|' \
    "$testFile"
rm "$testFile.bak"
swift test --package-path "$scratch/ios/RailKit" --scratch-path "$scratch/build" -j 2 \
    --filter generatedBoundariesWithInstalledRegistryMatchExpectedDifferences
