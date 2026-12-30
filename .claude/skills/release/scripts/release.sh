#!/bin/bash
# Prepares a release of this fork. Never commits, tags, pushes or publishes.
set -euo pipefail

REPO="nickburress2k2/LosslessSwitcher"
BUNDLE_ID="com.vincent-neo.LosslessSwitcher"
APP="LosslessSwitcher.app"
MINIMUM_MACOS="15.0" # as promised in README.md and the release notes

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
cd "$ROOT"
PROJECT="Quality.xcodeproj/project.pbxproj"
OUT="$ROOT/build/release"

die() { echo "FAILED: $*" >&2; exit 1; }
ok() { echo "ok: $*"; }

usage() {
    cat >&2 <<USAGE
usage: release.sh status             show the project's and the latest published version
       release.sh bump <version>     set the version and add 1 to the build number
       release.sh build              build, zip and check the version in the project
       release.sh check              check the zip again without building
       release.sh ready              check that the build matches the pushed commit
       release.sh published          check the release on GitHub against the local zip
USAGE
    exit 2
}

# The one value a setting has in all configurations.
setting() {
    local values
    values="$(sed -nE "s/^[[:space:]]*$1 = \"?([^\";]+)\"?;/\1/p" "$PROJECT" | sort -u)"
    [ -n "$values" ] || die "$1 is not in $PROJECT"
    [ "$(echo "$values" | wc -l)" -eq 1 ] || die "$1 differs between configurations: $(echo $values)"
    echo "$values"
}

# Same rule as Updater.swift: number by number, missing parts are 0.
newer() {
    awk -v a="$1" -v b="$2" 'BEGIN {
        n = split(a, x, "."); m = split(b, y, "."); if (m > n) n = m
        for (i = 1; i <= n; i++) { if (x[i]+0 > y[i]+0) exit 0; if (x[i]+0 < y[i]+0) exit 1 }
        exit 1 }'
}

latest() {
    local tag
    tag="$(gh api "repos/$REPO/releases/latest" --jq .tag_name)" || die "could not get the latest release from GitHub"
    echo "${tag#v}"
}

check_unused() {
    local version="$1" published tags
    [[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || die "'$version' must be numbers and dots only, or the updater ignores the release"
    published="$(latest)"
    newer "$version" "$published" || die "$version is not newer than the published $published"
    tags="$(git ls-remote --tags origin "refs/tags/$version" "refs/tags/v$version")" || die "could not read the tags on origin"
    [ -z "$tags" ] || die "tag $version already exists on origin"
    [ -z "$(git tag -l "$version" "v$version")" ] || die "tag $version already exists locally"
}

# Identifies the app's source files, committed or not, without touching the index.
source_id() {
    local index tree
    index="$(mktemp -u "${TMPDIR:-/tmp}/release-index.XXXXXX")"
    GIT_INDEX_FILE="$index" git read-tree HEAD
    GIT_INDEX_FILE="$index" git add -A -- Quality Quality.xcodeproj
    tree="$(GIT_INDEX_FILE="$index" git write-tree)"
    rm -f "$index"
    commit_id "$tree"
}

commit_id() {
    echo "$(git rev-parse "$1:Quality") $(git rev-parse "$1:Quality.xcodeproj")"
}

plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"; }

# Checks a zip the way the updater will, plus what users are promised.
check_zip() {
    local zip="$1" version="$2" build="$3" dir app archs minimum details
    dir="$(mktemp -d "$OUT/unpacked.XXXXXX")"
    trap "rm -rf '$dir'" EXIT
    /usr/bin/ditto -x -k "$zip" "$dir" || die "the zip could not be unpacked"
    app="$dir/$APP"
    [ -d "$app" ] || die "$APP is not at the top level of the zip"
    [ "$(ls -A "$dir")" = "$APP" ] || die "the zip has more in it than $APP"
    ok "zip contains only $APP"

    [ "$(plist "$app" CFBundleIdentifier)" = "$BUNDLE_ID" ] || die "the bundle ID is not $BUNDLE_ID"
    [ "$(plist "$app" CFBundleShortVersionString)" = "$version" ] || die "the app's version is not $version"
    [ "$(plist "$app" CFBundleVersion)" = "$build" ] || die "the app's build number is not $build"
    ok "$BUNDLE_ID $version ($build)"

    codesign --verify --deep --strict --all-architectures "$app" || die "the signature is not valid"
    ok "signature is valid"
    details="$(codesign -d --verbose=2 --entitlements - "$app" 2>&1)" || die "the signature could not be read"
    [[ "$details" != *get-task-allow* ]] || die "the app has the get-task-allow entitlement, which is for debugging"
    [[ "$details" == *com.apple.security.automation.apple-events* ]] || die "the entitlement to control Music is missing"
    # Without a signing identity, the hardened runtime can refuse to load the app's own framework.
    if [[ "$details" == *Signature=adhoc* ]] && grep -qE 'flags=[^ ]*runtime' <<< "$details"; then
        die "an ad hoc signed app must not use the hardened runtime"
    fi
    ok "entitlements and signing options are right"

    archs="$(lipo -archs "$app/Contents/MacOS/LosslessSwitcher")"
    [[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || die "not universal, only has: $archs"
    minimum="$(plist "$app" LSMinimumSystemVersion)"
    [ "$minimum" = "$MINIMUM_MACOS" ] || die "needs macOS $minimum, but users are promised $MINIMUM_MACOS"
    ok "runs on $archs, macOS $minimum or later"
    rm -rf "$dir"
    trap - EXIT
}

[ $# -ge 1 ] || usage
command="$1"
VERSION="$(setting MARKETING_VERSION)"
BUILD="$(setting CURRENT_PROJECT_VERSION)"
ZIP="$OUT/LosslessSwitcher-$VERSION.zip"
RECORD="$OUT/$VERSION.source"

case "$command" in
status)
    echo "project:   $VERSION ($BUILD)"
    echo "published: $(latest)"
    git status --short
    ;;

bump)
    [ $# -eq 2 ] || usage
    check_unused "$2"
    [ "$2" != "$VERSION" ] || die "the project is already at $VERSION ($BUILD); go on with 'build'"
    sed -i '' -E \
        -e "s/^([[:space:]]*MARKETING_VERSION = ).*;/\1$2;/" \
        -e "s/^([[:space:]]*CURRENT_PROJECT_VERSION = ).*;/\1$((BUILD + 1));/" "$PROJECT"
    ok "$VERSION ($BUILD) -> $(setting MARKETING_VERSION) ($(setting CURRENT_PROJECT_VERSION))"
    ;;

build)
    check_unused "$VERSION"
    mkdir -p "$OUT"
    echo '*' > "$ROOT/build/.gitignore"
    rm -f "$ZIP" "$RECORD"
    before="$(source_id)"
    log="$OUT/xcodebuild.log"
    echo "building $VERSION ($BUILD), log: $log"
    # Packages stay at the versions in Package.resolved; one of them follows a branch.
    xcodebuild -project Quality.xcodeproj -scheme LosslessSwitcher -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$ROOT/build/DerivedData" \
        -disableAutomaticPackageResolution ONLY_ACTIVE_ARCH=NO ARCHS="arm64 x86_64" \
        ENABLE_HARDENED_RUNTIME=NO CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
        clean build > "$log" 2>&1 || { grep -E "error:" "$log" | sort -u >&2 || tail -20 "$log" >&2; die "the build failed"; }
    ok "built"
    /usr/bin/ditto -c -k --norsrc --keepParent "$ROOT/build/DerivedData/Build/Products/Release/$APP" "$ZIP"
    check_zip "$ZIP" "$VERSION" "$BUILD"
    [ "$(source_id)" = "$before" ] || die "source files changed during the build; build again"
    echo "$before $(shasum -a 256 "$ZIP" | cut -d' ' -f1)" > "$RECORD"
    ok "$ZIP"
    ;;

check)
    [ -f "$ZIP" ] || die "no zip of $VERSION; run 'build'"
    check_zip "$ZIP" "$VERSION" "$BUILD"
    ;;

ready)
    [ -f "$ZIP" ] && [ -f "$RECORD" ] || die "no checked build of $VERSION; run 'build'"
    read -r quality project sum < "$RECORD"
    [ "$(shasum -a 256 "$ZIP" | cut -d' ' -f1)" = "$sum" ] || die "the zip changed since it was checked; build again"
    [ "$(source_id)" = "$quality $project" ] || die "source files changed since the build; build again"
    [ "$(commit_id HEAD)" = "$quality $project" ] || die "the built source files are not all committed"
    check_unused "$VERSION"
    git fetch --quiet origin main || die "could not fetch origin"
    git merge-base --is-ancestor HEAD origin/main || die "HEAD is not pushed to origin/main"
    ok "the zip was built from $(git rev-parse HEAD), which is pushed"
    notes="build/release/notes-$VERSION.md"
    [ -s "$notes" ] || die "no release notes at $notes"
    echo
    echo "gh release create $VERSION build/release/LosslessSwitcher-$VERSION.zip --repo $REPO --target $(git rev-parse HEAD) --title \"Version $VERSION\" --notes-file $notes"
    ;;

published)
    [ -f "$ZIP" ] || die "no local zip of $VERSION to compare with"
    [ "$(latest)" = "$VERSION" ] || die "GitHub's latest release is $(latest), not $VERSION (is it a draft or prerelease?)"
    # The updater takes the first asset that matches.
    digest="$(gh api "repos/$REPO/releases/latest" --jq '[.assets[] | select((.name | startswith("LosslessSwitcher")) and (.name | endswith(".zip")) and ((.digest // "") | startswith("sha256:")))][0].digest // ""')"
    [ -n "$digest" ] || die "the release has no zip the updater can use"
    [ "$digest" = "sha256:$(shasum -a 256 "$ZIP" | cut -d' ' -f1)" ] || die "the zip on GitHub is not the one that was checked"
    ok "$VERSION is live, and its zip is the one that was checked"
    ;;

*) usage ;;
esac
