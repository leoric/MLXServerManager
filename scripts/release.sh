#!/bin/bash
# release.sh - Build, tag and publish a GitHub release.
#
# Usage: scripts/release.sh <version> [--yes]      e.g. scripts/release.sh 61.0.0
#
# Sets the app's version and build number in the Xcode project and commits them
# before tagging. The build number is the project's current one plus the number of
# commits since the last release tag, not counting build and chore ones (at least 1).

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

REPO="leoric/MLXServerManager"
PROJECT_FILE="MLXServerManager.xcodeproj/project.pbxproj"
# Only the app target has an icon; this tells its configurations from the tests'
APP_MARKER="ASSETCATALOG_COMPILER_APPICON_NAME"
# Commit types that don't raise the build number
SKIPPED='^(build|chore)(\([^)]*\))?!?: '

die() { echo "❌ $1" >&2; exit 1; }
step() { echo; echo "▶ $1"; }

VERSION=""
YES=false
for arg in "$@"; do
    case "$arg" in
        --yes|-y) YES=true ;;
        -*) die "Unknown option: $arg" ;;
        *) VERSION="${arg#v}" ;;
    esac
done
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || die "Usage: $0 <major.minor.patch> [--yes]"
TAG="v$VERSION"

# ---- Checks, before anything is changed ----
command -v gh >/dev/null 2>&1 || die "gh is missing: brew install gh"
gh auth status >/dev/null 2>&1 || die "Not logged in: gh auth login"
command -v create-dmg >/dev/null 2>&1 || die "create-dmg is missing: brew install create-dmg"

[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || die "Switch to main first"
[ -z "$(git status --porcelain --untracked-files=no)" ] || die "Commit your changes first"
git fetch -q --tags origin
[ -z "$(git rev-list HEAD..origin/main)" ] || die "main is behind origin: git pull"
gh release view "$TAG" -R "$REPO" >/dev/null 2>&1 && die "Release $TAG already exists"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    [ "$(git rev-list -n 1 "$TAG")" = "$(git rev-parse HEAD)" ] \
        || die "Tag $TAG exists on another commit"
fi

command -v python3 >/dev/null 2>&1 || die "python3 is missing: xcode-select --install"
grep -q "$APP_MARKER = " "$PROJECT_FILE" || die "No app target in $PROJECT_FILE"

# ---- Build ----
CREATED_TAG=false
BUMP_COMMIT=""
PUBLISHING=false
cleanup() {
    # Nothing was published: leave no tag or version bump behind
    if [ "$PUBLISHING" = false ]; then
        if [ "$CREATED_TAG" = true ]; then git tag -d "$TAG" >/dev/null; fi
        # Undo the version bump, unless something was committed on top of it
        if [ -n "$BUMP_COMMIT" ] && [ "$(git rev-parse HEAD)" = "$BUMP_COMMIT" ]; then
            git reset -q HEAD~1
            git checkout -q -- "$PROJECT_FILE"
        fi
    fi
}
trap cleanup EXIT

# ---- Version bump ----
# Value of a build setting of the app target
project_setting() {
    sed -nE "s/^[[:space:]]*$1 = ([^;]+);.*/\\1/p" "$PROJECT_FILE" | head -n 1
}

next_build() {
    local current count last_tag range
    range=HEAD
    last_tag=""
    # Not this release's own tag, which a second run finds on HEAD
    if last_tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*' --exclude "$TAG" 2>/dev/null); then
        range="$last_tag..HEAD"
    fi
    # grep -c exits 1 when the count is zero
    count=$(git log --format=%s "$range" | grep -cvE "$SKIPPED" || true)
    current=$(project_setting CURRENT_PROJECT_VERSION)
    [[ "$current" =~ ^[0-9]+$ ]] || die "CURRENT_PROJECT_VERSION is not a number"
    BUILD=$((current + (count > 0 ? count : 1)))
    step "Version $VERSION, build $BUILD ($count commits since ${last_tag:-the start})"
}

# Sets both values in the app target's configurations only, not the tests'
set_project_version() {
    python3 - "$PROJECT_FILE" "$APP_MARKER" "$VERSION" "$BUILD" <<'PY'
import re, sys

path, app_marker, version, build = sys.argv[1:]
with open(path, encoding="utf-8") as f:
    text = f.read()

def update(match):
    block = match.group(0)
    if f"{app_marker} = " not in block:
        return block
    block = re.sub(r"MARKETING_VERSION = [^;]+;", f"MARKETING_VERSION = {version};", block)
    return re.sub(r"CURRENT_PROJECT_VERSION = [^;]+;", f"CURRENT_PROJECT_VERSION = {build};", block)

text = re.sub(r"buildSettings = \{.*?\n\t\t\t\};", update, text, flags=re.S)
with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PY
}

bump_version() {
    next_build
    # Builds made directly in Xcode take their version from the project
    set_project_version
    git diff --quiet -- "$PROJECT_FILE" && return 0
    git commit -q -m "chore(release): $TAG" -- "$PROJECT_FILE"
    BUMP_COMMIT=$(git rev-parse HEAD)
}

# An existing tag or bump commit means an earlier run already did this
if ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    [ "$(git log -1 --format=%s)" = "chore(release): $TAG" ] || bump_version
    git tag "$TAG"
    CREATED_TAG=true
fi
BUILD=$(project_setting CURRENT_PROJECT_VERSION)

step "Building $VERSION"
./scripts/build-installer.sh --version "$VERSION" --build "$BUILD"
DMG="build/MLXServerManager-$VERSION-AppleSilicon.dmg"
[ -f "$DMG" ] && [ -f "$DMG.sha256" ] || die "$DMG was not built"

# ---- Publish ----
if [ "$YES" = false ]; then
    echo
    echo "Test $DMG now if you like."
    read -r -p "Publish $TAG? [y/N] " answer
    [[ "$answer" == [yY] ]] || die "Not published"
fi
PUBLISHING=true

step "Creating the GitHub release"
git push -q origin main "$TAG"
gh release create "$TAG" "$DMG" "$DMG.sha256" -R "$REPO" \
    --verify-tag --title "MLX Server Manager $VERSION" --generate-notes

echo
echo "✅ Released $VERSION: https://github.com/$REPO/releases/tag/$TAG"
