#!/bin/sh
# test-packs-bundle.sh — focused test for ios/build-scripts/06-packs.sh.
#
# Runs the real script against a throwaway target dir with DEMO_PACKS_DIR
# pointing at the sibling demo app's real build output
# (transit-style-test-app/build/japan, overridable via DEMO_PACKS_DIR) and
# asserts every expected pack lands non-empty. As shipped, 06-packs.sh
# copies 9 files: japan/taiwan/hk/mo .railpack + .trippack plus style.pack.
#
# Loud-failure cases must exit non-zero:
#   DEMO_PACKS_DIR=/nonexistent      (missing rail/trip packs)
#   DEMO_STYLE_PACK=/nonexistent     (missing style pack)
#
# Usage: sh ios/tools/test-packs-bundle.sh
# Exit 0 = all checks passed.

set -u

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ios_dir=$(CDPATH= cd -- "$here/.." && pwd)
packs_script="$ios_dir/build-scripts/06-packs.sh"

demo_packs_dir="${DEMO_PACKS_DIR:-$ios_dir/../../transit-style-test-app/build/japan}"
style_pack="${DEMO_STYLE_PACK:-$ios_dir/../../transit-style-test-app/Resources/Style/style.pack}"

failures=0
fail() {
    echo "FAIL: $1" >&2
    failures=$((failures + 1))
}

size_of() {
    wc -c < "$1" | tr -d '[:space:]'
}

expected="japan.railpack taiwan.railpack hk.railpack mo.railpack japan.trippack taiwan.trippack hk.trippack mo.trippack style.pack"

work=$(mktemp -d "${TMPDIR:-/tmp}/test-packs-bundle.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT INT TERM

# --- Happy path: real demo packs land in a temp target dir -------------------
target="$work/bundle"
mkdir -p "$target"
if DEMO_PACKS_DIR="$demo_packs_dir" DEMO_STYLE_PACK="$style_pack" \
    sh "$packs_script" "$ios_dir" "$ios_dir" "$target"; then
    echo "06-packs.sh exited 0 against DEMO_PACKS_DIR=$demo_packs_dir"
else
    fail "06-packs.sh exited non-zero against DEMO_PACKS_DIR=$demo_packs_dir"
fi

count=0
for pack in $expected; do
    dst="$target/$pack"
    if [ ! -f "$dst" ]; then
        fail "expected $pack in bundle target"
        continue
    fi
    count=$((count + 1))
    size=$(size_of "$dst")
    case "$pack" in
        style.pack) src="$style_pack" ;;
        *)          src="$demo_packs_dir/$pack" ;;
    esac
    src_size=$(size_of "$src")
    if [ "$size" -le 0 ] || [ "$size" != "$src_size" ]; then
        fail "$pack size $size != source size $src_size"
    else
        echo "ok: $pack ($size bytes)"
    fi
done
[ "$count" -eq 9 ] || fail "expected 9 landed files, counted $count"

# --- Loud failure: missing packs dir -----------------------------------------
bad_target="$work/bad-packs"
mkdir -p "$bad_target"
if DEMO_PACKS_DIR=/nonexistent DEMO_STYLE_PACK="$style_pack" \
    sh "$packs_script" "$ios_dir" "$ios_dir" "$bad_target" 2>"$work/bad-packs.log"; then
    fail "06-packs.sh unexpectedly succeeded with DEMO_PACKS_DIR=/nonexistent"
else
    echo "ok: missing DEMO_PACKS_DIR exits non-zero"
fi
grep -q "missing" "$work/bad-packs.log" || fail "missing-packs error did not say 'missing': $(cat "$work/bad-packs.log")"

# --- Loud failure: missing style pack ----------------------------------------
bad_style_target="$work/bad-style"
mkdir -p "$bad_style_target"
if DEMO_PACKS_DIR="$demo_packs_dir" DEMO_STYLE_PACK=/nonexistent/style.pack \
    sh "$packs_script" "$ios_dir" "$ios_dir" "$bad_style_target" 2>"$work/bad-style.log"; then
    fail "06-packs.sh unexpectedly succeeded with DEMO_STYLE_PACK=/nonexistent/style.pack"
else
    echo "ok: missing style pack exits non-zero"
fi
grep -q "missing" "$work/bad-style.log" || fail "missing-style error did not say 'missing': $(cat "$work/bad-style.log")"

if [ "$failures" -gt 0 ]; then
    echo "test-packs-bundle: $failures failure(s)" >&2
    exit 1
fi
echo "test-packs-bundle: PASS (9 files landed, both loud failures exit non-zero)"
