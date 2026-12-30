#!/usr/bin/env bash
# Checks that the sources in this checkout are those of the packaged program,
# so package-source.sh archives the right ones. Builds nothing.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGE_DIR="${PACKAGE_DIR:-$ROOT_DIR/output/mlp1/yabasanshiro}"
BUILD_MANIFEST="$ROOT_DIR/output/mlp1/build/provenance/build-manifest.json"
SOURCE_DIR="$ROOT_DIR/workdir/mlp1/yabause"

fail() {
    echo "source check: $*" >&2
    exit 1
}

for command_name in cmp git jq shasum; do
    command -v "$command_name" >/dev/null 2>&1 ||
        fail "missing command: $command_name"
done
for required_path in "$PACKAGE_DIR/manifest.json" "$BUILD_MANIFEST" \
    "$SOURCE_DIR/.git"; do
    [ -e "$required_path" ] ||
        fail "missing $required_path; run make package-mlp1 first"
done

# The package is whole, and its program is the one from the last build.
"$ROOT_DIR/scripts/verify-mlp1-package.sh" "$PACKAGE_DIR"
cmp -s "$PACKAGE_DIR/provenance/build-manifest.json" "$BUILD_MANIFEST" ||
    fail "$PACKAGE_DIR isn't from the last build; run make package-mlp1"

# That build used the patches that are here now.
patches="$(cd "$ROOT_DIR" && shasum -a 256 patches/*.patch |
    awk '{print $1, $2}')"
built_patches="$(jq -r '.patches | sort_by(.path)[] | .sha256 + " " + .path' \
    "$BUILD_MANIFEST")"
[ "$patches" = "$built_patches" ] ||
    fail "patches/ has changed since the package was built; run make package-mlp1"

# The source tree is the pinned commit with those patches and nothing else.
# A second index holds that state, so the checkout's own index isn't touched.
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/yabasanshiro-check.XXXXXX")"
trap 'rm -rf -- "$work_dir"' EXIT
source_git() {
    GIT_INDEX_FILE="$work_dir/index" git -C "$SOURCE_DIR" "$@"
}
source_git read-tree "$(jq -r '.upstream_sha' "$BUILD_MANIFEST")"
for patch_path in "$ROOT_DIR"/patches/*.patch; do
    source_git apply --cached --whitespace=nowarn "$patch_path"
done
changed="$(source_git diff --name-only)"
untracked="$(source_git ls-files --others --exclude-standard)"
[ -z "$changed$untracked" ] ||
    fail "$SOURCE_DIR isn't the pinned source with patches/ applied:
$changed$untracked"

printf 'The source matches the packaged program: %s\n' \
    "$(jq -r '.binary_sha256' "$BUILD_MANIFEST")"
