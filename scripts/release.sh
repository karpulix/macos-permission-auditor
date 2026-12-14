#!/usr/bin/env bash
# Builds, signs and publishes a release, then updates the Homebrew cask in the tap submodule.
#
#   scripts/release.sh 1.2.0            # full release
#   scripts/release.sh 1.2.0 --dry-run  # build + sign + package + render the cask, publish nothing
#
# Steps of a full release:
#   1. Build Release (universal), re-sign with the self-signed identity, verify the signature.
#   2. Zip the app into dist/ and render the cask from packaging/permissions-auditor.rb.in.
#   3. Bump the version in project.yml, commit, tag vX.Y.Z, push.
#   4. Create the GitHub release with the zip attached.
#   5. Commit the cask to packaging/homebrew-tools (the tap), push it, bump the submodule pointer.
#
# Environment:
#   PA_SIGN_IDENTITY  signing identity name or SHA-1 (default "Permissions Auditor Release Signing (self-signed)")
#   PA_SIGN_KEYCHAIN  keychain holding it (default: the normal keychain search list)
#
# One-time setup: scripts/create-signing-identity.sh, `gh auth login`, and
# `git submodule update --init` (with push access to the tap repository).
# A full release refuses to run while the GitHub repository is private.
set -euo pipefail

REPO="karpulix/macos-permission-auditor"
SCHEME="PermissionsAuditor"
APP_NAME="PermissionsAuditor"
BUNDLE_ID="com.karpulix.PermissionsAuditor"   # Release only; Debug builds are $BUNDLE_ID.dev
CASK_TOKEN="permissions-auditor"
TAP_DIR="packaging/homebrew-tools"
CASK_TEMPLATE="packaging/$CASK_TOKEN.rb.in"
ENTITLEMENTS="PermissionsAuditor/App/PermissionsAuditor.entitlements"
SIGN_IDENTITY="${PA_SIGN_IDENTITY:-Permissions Auditor Release Signing (self-signed)}"
SIGN_KEYCHAIN="${PA_SIGN_KEYCHAIN:-}"

die()  { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }
step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

VERSION="${1:-}"; [[ -n "$VERSION" ]] || usage
DRY_RUN=0
case "${2:-}" in
  "") ;;
  --dry-run) DRY_RUN=1 ;;
  *) usage ;;
esac
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version must look like 1.2.3, got '$VERSION'"
TAG="v$VERSION"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUILD_DIR="$ROOT/build/release"
DIST_DIR="$ROOT/dist"
APP="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"
ZIP="$DIST_DIR/$APP_NAME-$VERSION.zip"
CASK_OUT="$DIST_DIR/$CASK_TOKEN.rb"
KEYCHAIN_ARGS=()
[[ -n "$SIGN_KEYCHAIN" ]] && KEYCHAIN_ARGS=(--keychain "$SIGN_KEYCHAIN")

# ---------------------------------------------------------------------------------------------
step "Preflight"
for tool in xcodegen xcodebuild codesign ditto shasum git; do
  command -v "$tool" >/dev/null || die "$tool not found"
done
[[ -f "$CASK_TEMPLATE" ]] || die "missing $CASK_TEMPLATE"

if (( ! DRY_RUN )); then
  command -v gh >/dev/null || die "gh not found (brew install gh)"
  gh auth status >/dev/null 2>&1 || die "gh is not authenticated — run: gh auth login"
  # Homebrew downloads the zip without credentials: releasing from a private repository would push a
  # cask to the public tap that nobody can install (and that names the private repository).
  VISIBILITY="$(gh repo view "$REPO" --json visibility -q .visibility)" || die "can't read $REPO with gh"
  [[ "$VISIBILITY" == "PUBLIC" ]] \
    || die "$REPO is $VISIBILITY — make it public before releasing (--dry-run works either way)"
fi

security find-identity -p codesigning ${SIGN_KEYCHAIN:+"$SIGN_KEYCHAIN"} | grep -qF "$SIGN_IDENTITY" \
  || die "signing identity '$SIGN_IDENTITY' not found — run scripts/create-signing-identity.sh"

if (( ! DRY_RUN )); then
  [[ -z "$(git status --porcelain)" ]] || die "working tree is not clean — commit or stash first"
  [[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] || die "releases are cut from main"
  git fetch -q origin
  git merge-base --is-ancestor origin/main HEAD || die "main is behind origin/main — pull first"
  git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists locally"
  [[ -z "$(git ls-remote --tags origin "refs/tags/$TAG")" ]] || die "tag $TAG already exists on origin"
  [[ -e "$TAP_DIR/.git" ]] || die "tap submodule missing — run: git submodule update --init"
  git -C "$TAP_DIR" fetch -q origin
  git -C "$TAP_DIR" checkout -q main
  git -C "$TAP_DIR" merge -q --ff-only origin/main || die "tap main can't fast-forward to origin/main"
fi

CURRENT_BUILD="$(sed -nE 's/^ *CURRENT_PROJECT_VERSION: *"?([0-9]+)"?.*/\1/p' project.yml)"
[[ -n "$CURRENT_BUILD" ]] || die "CURRENT_PROJECT_VERSION not found in project.yml"
BUILD_NUMBER=$((CURRENT_BUILD + 1))
MODE="release"; (( DRY_RUN )) && MODE="dry run"
echo "version $VERSION (build $BUILD_NUMBER), identity: $SIGN_IDENTITY, mode: $MODE"

# ---------------------------------------------------------------------------------------------
step "Build"
mkdir -p "$BUILD_DIR" "$DIST_DIR"
xcodegen generate --spec project.yml --quiet
LOG="$BUILD_DIR/xcodebuild.log"
# Build ad-hoc (independent of anyone's local signing config), then re-sign below.
if ! xcodebuild -project "$APP_NAME.xcodeproj" -scheme "$SCHEME" -configuration Release \
      -destination 'generic/platform=macOS' -derivedDataPath "$BUILD_DIR" \
      MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
      CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
      clean build >"$LOG" 2>&1; then
  grep -E 'error:' "$LOG" | head -20 || tail -40 "$LOG"
  die "xcodebuild failed (full log: $LOG)"
fi
[[ -d "$APP" ]] || die "build product not found: $APP"
echo "architectures: $(lipo -archs "$APP/Contents/MacOS/$APP_NAME")"

# ---------------------------------------------------------------------------------------------
step "Sign"
codesign --force --options runtime --timestamp=none \
  --entitlements "$ENTITLEMENTS" ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} \
  --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"
DR="$(codesign -d -r- "$APP" 2>&1 | sed -n 's/^designated => //p')"
[[ "$DR" == "identifier \"$BUNDLE_ID\" and certificate leaf = H\""* ]] \
  || die "unexpected designated requirement: $DR"
echo "designated requirement: $DR"
plist() { /usr/libexec/PlistBuddy -c "Print $1" "$APP/Contents/Info.plist"; }
[[ "$(plist CFBundleIdentifier)" == "$BUNDLE_ID" ]] || die "bundle id is $(plist CFBundleIdentifier), expected $BUNDLE_ID"
[[ "$(plist CFBundleShortVersionString)" == "$VERSION" ]] \
  || die "Info.plist version is $(plist CFBundleShortVersionString), expected $VERSION"

# ---------------------------------------------------------------------------------------------
step "Package"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
CHECK_DIR="$(mktemp -d)"
ditto -x -k "$ZIP" "$CHECK_DIR"
codesign --verify --strict --deep "$CHECK_DIR/$APP_NAME.app" || die "signature broken inside the zip"
rm -rf "${CHECK_DIR:?}/$APP_NAME.app" && rmdir "$CHECK_DIR"
SHA256="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
sed -e "s/@VERSION@/$VERSION/g" -e "s/@SHA256@/$SHA256/g" "$CASK_TEMPLATE" >"$CASK_OUT"
echo "$ZIP"
echo "sha256 $SHA256"
echo "cask   $CASK_OUT"

if (( DRY_RUN )); then
  step "Dry run complete — nothing was committed, tagged or published"
  exit 0
fi

# ---------------------------------------------------------------------------------------------
step "Commit and tag $TAG"
sed -i '' -E \
  -e "s/^( *MARKETING_VERSION: *).*/\1\"$VERSION\"/" \
  -e "s/^( *CURRENT_PROJECT_VERSION: *).*/\1\"$BUILD_NUMBER\"/" \
  project.yml
git add project.yml
git commit -q -m "Release $TAG"
git tag -a "$TAG" -m "Permissions Auditor $VERSION"
git push -q origin HEAD:main
git push -q origin "$TAG"

# ---------------------------------------------------------------------------------------------
step "GitHub release"
NOTES="$(mktemp)"
cat >"$NOTES" <<EOF
## Install

\`\`\`sh
brew install --cask karpulix/tools/$CASK_TOKEN
\`\`\`

Or download \`$APP_NAME-$VERSION.zip\` below, move the app to \`/Applications\` and run:

\`\`\`sh
xattr -dr com.apple.quarantine /Applications/$APP_NAME.app
\`\`\`

Requires macOS 26 Tahoe. macOS 27 is not supported: it no longer lets apps read the per-user
privacy database, so there the app only shows a screen explaining this. Signed with the project's self-signed certificate (not notarized) —
see [About signing](https://github.com/$REPO#about-signing-and-gatekeeper).

EOF
gh release create "$TAG" "$ZIP" --repo "$REPO" --title "Permissions Auditor $VERSION" \
  --notes-file "$NOTES" --generate-notes
rm -f "$NOTES"

# ---------------------------------------------------------------------------------------------
step "Update Homebrew tap"
mkdir -p "$TAP_DIR/Casks"
cp "$CASK_OUT" "$TAP_DIR/Casks/$CASK_TOKEN.rb"
git -C "$TAP_DIR" add "Casks/$CASK_TOKEN.rb"
git -C "$TAP_DIR" commit -q -m "$CASK_TOKEN $VERSION"
git -C "$TAP_DIR" push -q origin HEAD:main

git add "$TAP_DIR"
git commit -q -m "Bump homebrew-tools: $CASK_TOKEN $VERSION"
git push -q origin HEAD:main

step "Released $TAG"
echo "https://github.com/$REPO/releases/tag/$TAG"
echo "brew update && brew upgrade --cask $CASK_TOKEN"
