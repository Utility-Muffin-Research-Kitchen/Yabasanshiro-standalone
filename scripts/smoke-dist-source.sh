#!/usr/bin/env bash
# dist-source must refuse to archive source that isn't the packaged program's.
# Needs a finished make package-mlp1.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGE="$ROOT_DIR/output/mlp1/yabasanshiro"
CHECK="$ROOT_DIR/scripts/verify-source-matches-package.sh"
STRAY="$ROOT_DIR/workdir/mlp1/yabause/umrk-smoke-stray-file.c"
STRAY_PATCH="$ROOT_DIR/patches/9999-smoke-stray.patch"

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/yabasanshiro-smoke.XXXXXX")"
trap 'rm -rf -- "$work_dir"; rm -f -- "$STRAY" "$STRAY_PATCH"' EXIT

expect_refusal() {
    local label="$1" package="$2" reason="$3"
    if PACKAGE_DIR="$package" "$CHECK" >"$work_dir/log" 2>&1; then
        echo "not refused: $label" >&2
        exit 1
    fi
    if ! grep -F "$reason" "$work_dir/log" >/dev/null; then
        echo "refused for another reason: $label" >&2
        cat "$work_dir/log" >&2
        exit 1
    fi
}

"$CHECK" >/dev/null

expect_refusal "no package" "$work_dir/none" "run make package-mlp1 first"

cp -R "$PACKAGE" "$work_dir/other-program"
printf 'x' >>"$work_dir/other-program/bin/yabasanshiro"
expect_refusal "a program the manifest doesn't describe" \
    "$work_dir/other-program" "binary checksum does not match"

# A package that is whole, but from another build
cp -R "$PACKAGE" "$work_dir/other-build"
manifest="$work_dir/other-build/provenance/build-manifest.json"
jq '.source_date_epoch += 1' "$manifest" >"$work_dir/manifest.json"
cp "$work_dir/manifest.json" "$manifest"
sum="$(shasum -a 256 "$manifest" | awk '{print $1}')"
jq --arg sum "$sum" '(.files[]
    | select(.path == "provenance/build-manifest.json") | .sha256) = $sum' \
    "$PACKAGE/manifest.json" >"$work_dir/other-build/manifest.json"
expect_refusal "a package from another build" \
    "$work_dir/other-build" "isn't from the last build"

printf '/* stray */\n' >"$STRAY"
expect_refusal "a source file no patch adds" "$PACKAGE" "$(basename "$STRAY")"
rm -f -- "$STRAY"

printf 'a patch the build did not have\n' >"$STRAY_PATCH"
expect_refusal "a patch added since the build" "$PACKAGE" "patches/ has changed"
rm -f -- "$STRAY_PATCH"

echo "dist-source refuses source that isn't the package's."
