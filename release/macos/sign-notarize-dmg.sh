#!/usr/bin/env bash
# Build, sign, notarise and package MostlyText.app as a
# Developer ID DMG, and record evidence. Runs on the owner's Mac only.
#
# What it does, in order (stops at the first failure):
#   1. preflight  Team ID, Developer ID Application identity, notarytool profile
#   2. build      Release build of the app and CLI with the hardened runtime
#   3. sign-check seal Sparkle helpers and verify this Developer ID, the
#                 hardened runtime and a secure timestamp on every binary
#   3b. symbols   keep the Release dSYMs (not distributed) and check that their
#                 UUIDs match the app, Quick Look and CLI binaries
#   4. licences   compliance.py check --release --artifact against the built app
#   5. notarise   submit the app (including its CLI), wait, save logs, staple the app
#   6. dmg        build a DMG (app, MIT licence, /Applications link), sign, notarise, staple
#   7. verify     codesign, spctl, stapler validate, syspolicy_check
#
# The mode is a required argument, so failure tolerance is always a
# deliberate choice, never inferred from a file name or label:
#   --preflight-only     step 1 only. No build, no signing, no notarisation
#                        submission, and no repository changes. It does write
#                        its log and evidence to the git-ignored output folder.
#   --dry-run            the whole pipeline, as a pipeline proof. Known-incomplete
#                        release gates are recorded, not fatal: a failing
#                        licence check (step 4) or a notarisation log that
#                        can't be downloaded is written to the evidence as
#                        UNVERIFIED and the run continues. Never publish its output.
#   --release-candidate  the whole pipeline for a candidate that may be
#                        published. Requires a clean working tree. Any licence
#                        check failure stops the run before anything is sent to
#                        Apple, and a notarisation log that can't be downloaded
#                        stops it too. Used by E17.
#   --closed-beta        the same strict gates with an updater-disabled build
#                        for private, manual delivery after owner approval.
#
# Secrets never pass through this script or its logs. Signing uses the
# certificate already in the login keychain; notarisation uses a keychain
# profile created beforehand with `xcrun notarytool store-credentials`.
# Evidence records only certificate names, the Team ID, submission IDs,
# statuses and hashes.
#
# Usage:
#   TEAM_ID=ABCDE12345 NOTARY_PROFILE=mostlytext-notary \
#     release/macos/sign-notarize-dmg.sh --preflight-only|--dry-run|--release-candidate|--closed-beta
#
# Optional environment:
#   ENTITLEMENTS  path to an .entitlements file (default: none)
#   OUT           output directory (default: build/release-<UTC timestamp>)
#   MOSTLYTEXT_RELEASE_VERSION  numeric major.minor.patch (default from project.yml)
#   MOSTLYTEXT_BUILD_NUMBER     positive integer build number (default from project.yml)
#   MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY  base64 Sparkle public key (required for a
#                        release candidate; the private key is never passed here)

set -euo pipefail

: "${TEAM_ID:?set TEAM_ID to the Apple Developer Team ID}"
: "${NOTARY_PROFILE:?set NOTARY_PROFILE to the notarytool keychain profile name}"
ENTITLEMENTS="${ENTITLEMENTS:-}"
REQUESTED_VERSION="${MOSTLYTEXT_RELEASE_VERSION:-}"
REQUESTED_BUILD="${MOSTLYTEXT_BUILD_NUMBER:-}"
UPDATE_PUBLIC_ED_KEY="${MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY:-}"
DISTRIBUTION_CHANNEL=production
UPDATE_FEED_URL=https://mostlytext.app/appcast.xml
case "${1:-}" in
  --preflight-only)    MODE=preflight ;;
  --dry-run)           MODE=dry-run ;;
  --release-candidate) MODE=release-candidate ;;
  --closed-beta)
    MODE=closed-beta
    DISTRIBUTION_CHANNEL=closed-beta
    UPDATE_FEED_URL=
    UPDATE_PUBLIC_ED_KEY=
    ;;
  *) echo "usage: $0 --preflight-only|--dry-run|--release-candidate|--closed-beta" >&2; exit 2 ;;
esac

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SOURCE_PACKAGE_RESOLVED="$REPO/MacDown2/Packages/MacDownKit/Package.resolved"
SOURCE_PACKAGE_RESOLVED_REL="MacDown2/Packages/MacDownKit/Package.resolved"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="${OUT:-$REPO/build/release-$STAMP}"
EVIDENCE="$OUT/evidence"
DERIVED="$OUT/DerivedData"
APP_SCHEME="MacDown2" # internal Xcode target and build product
APP_NAME="MostlyText" # public app, ZIP, DMG and Finder name
APP_ARCHIVE_NAME="$APP_NAME-app.zip" # distinct from obsolete mostlytext.zip on case-insensitive volumes
CLI_NAME="mostlytext"
CLI_SCHEME="MostlyTextCLI" # distinct from the app scheme on case-insensitive volumes
mkdir -p "$EVIDENCE"
exec > >(tee -a "$EVIDENCE/run.log") 2>&1

step() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nSTOP: %s\n' "$*"; exit 1; }
record() { printf '%s\n' "$*" >> "$EVIDENCE/summary.txt"; }

# Leave room within the CLI's 64-byte identity limit and Sparkle's signed
# 64-bit integer comparison for each numeric version component.
valid_release_version() { [[ "$1" =~ ^[0-9]{1,18}\.[0-9]{1,18}\.[0-9]{1,18}$ ]]; }
valid_build_number() { [[ "$1" =~ ^[1-9][0-9]{0,17}$ ]]; }

[[ -z "$REQUESTED_VERSION" ]] || valid_release_version "$REQUESTED_VERSION" \
  || fail "MOSTLYTEXT_RELEASE_VERSION must be numeric major.minor.patch with up to 18 digits per component"
[[ -z "$REQUESTED_BUILD" ]] || valid_build_number "$REQUESTED_BUILD" \
  || fail "MOSTLYTEXT_BUILD_NUMBER must be a positive integer build number with up to 18 digits"

record "commit: $(git -C "$REPO" rev-parse HEAD)"
record "tree: $(git -C "$REPO" rev-parse HEAD^{tree})"
record "dirty: $(git -C "$REPO" status --porcelain | wc -l | tr -d ' ') changed paths"
record "macOS: $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
record "xcode: $(xcodebuild -version | tr '\n' ' ')"
record "team: $TEAM_ID"
record "mode: $MODE"
record "distribution channel: $DISTRIBUTION_CHANNEL"

# In dry-run mode a known-incomplete gate is recorded and the run continues;
# candidate builds stop on the same condition.
gate() {  # $1 message
  if [[ "$MODE" != "dry-run" ]]; then
    fail "$1"
  fi
  record "UNVERIFIED (dry run): $1"
  printf '\nUNVERIFIED (dry run, continuing): %s\n' "$1"
}

if [[ "$MODE" != "dry-run" && "$MODE" != "preflight" && -f "$SOURCE_PACKAGE_RESOLVED" ]] \
  && { ! git -C "$REPO" diff --quiet HEAD -- "$SOURCE_PACKAGE_RESOLVED_REL" \
       || ! git -C "$REPO" diff --cached --quiet -- "$SOURCE_PACKAGE_RESOLVED_REL"; }; then
  fail "the source Package.resolved differs from the committed lock before Xcode generation"
fi

if [[ "$MODE" != "dry-run" && "$MODE" != "preflight" && -n "$(git -C "$REPO" status --porcelain)" ]]; then
  fail "a release candidate must be built from a clean working tree; commit or stash first"
fi

if [[ "$MODE" != "preflight" ]]; then
  for phase in app dmg; do
    path="$EVIDENCE/notary-$phase-log.json"
    [[ ! -e "$path" && ! -L "$path" ]] || fail "existing notarisation log at $path; use a fresh OUT"
  done
  # A reused output directory may contain the unsupported standalone artifact
  # produced by older pipeline versions. Preserve it and require a fresh output.
  [[ ! -e "$OUT/$CLI_NAME.zip" && ! -L "$OUT/$CLI_NAME.zip" ]] \
    || fail "obsolete standalone CLI ZIP exists in the output directory; preserve it and use a fresh OUT"
fi

# ---------------------------------------------------------------- 1. preflight
step "Preflight: Developer ID Application identity for team $TEAM_ID"
IDENTITIES="$(security find-identity -v -p codesigning)"
IDENTITY_LINE="$(grep "Developer ID Application: .*($TEAM_ID)" <<<"$IDENTITIES" | head -n 1 || true)"
[[ -n "$IDENTITY_LINE" ]] || fail "no valid 'Developer ID Application: … ($TEAM_ID)' identity in the keychain. Create it first (brief step 0)."
IDENTITY="$(sed -E 's/.*"(Developer ID Application: [^"]+)".*/\1/' <<<"$IDENTITY_LINE")"
record "identity: $IDENTITY"
echo "Using: $IDENTITY"

step "Preflight: notarytool profile '$NOTARY_PROFILE'"
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null \
  || fail "notarytool profile '$NOTARY_PROFILE' is missing or rejected. Create it with xcrun notarytool store-credentials."
record "notary profile: present"

if [[ -n "$ENTITLEMENTS" ]]; then
  [[ -f "$ENTITLEMENTS" ]] || fail "ENTITLEMENTS file not found: $ENTITLEMENTS"
  record "entitlements: $ENTITLEMENTS ($(shasum -a 256 "$ENTITLEMENTS" | cut -d' ' -f1))"
else
  record "entitlements: none"
fi

if [[ "$MODE" == "preflight" ]]; then
  echo "Preflight passed. Nothing was built, signed or submitted. Evidence: $EVIDENCE"
  exit 0
fi

if [[ "$MODE" == "closed-beta" ]]; then
  record "updates: manual; no Sparkle feed or public key"
elif [[ -z "$UPDATE_PUBLIC_ED_KEY" ]] || ! python3 -c \
  'import base64,sys; s=sys.argv[1]; sys.exit(0 if len(base64.b64decode(s, validate=True)) == 32 else 1)' \
  "$UPDATE_PUBLIC_ED_KEY"; then
  gate "a valid 32-byte base64 Sparkle public update key is required for the release candidate"
else
  record "Sparkle public key sha256: $(printf '%s' "$UPDATE_PUBLIC_ED_KEY" | shasum -a 256 | awk '{print $1}')"
fi

# ---------------------------------------------------------------- 2. build
# XcodeGen recreates the project-local SwiftPM workspace.  Its generated
# Package.resolved is deliberately untracked, so copy the reviewed
# MacDownKit lock into that workspace before asking Xcode to build.  The
# helper also makes the expected generated-project location explicit.
PIN_XCODE_PACKAGES="$REPO/MacDown2/scripts/pin-xcode-package-versions.sh"
[[ -f "$SOURCE_PACKAGE_RESOLVED" ]] \
  || fail "the committed MacDownKit Package.resolved lock file is missing"
[[ -x "$PIN_XCODE_PACKAGES" ]] \
  || fail "the Xcode package pin helper is missing or not executable: $PIN_XCODE_PACKAGES"

# A release candidate must start from the reviewed repository lock.  Dry runs
# may intentionally exercise a dirty tree, but make that exception explicit
# in their evidence rather than presenting it as a committed resolution.
if ! git -C "$REPO" diff --quiet HEAD -- "$SOURCE_PACKAGE_RESOLVED_REL" \
  || ! git -C "$REPO" diff --cached --quiet -- "$SOURCE_PACKAGE_RESOLVED_REL"; then
  gate "the source Package.resolved differs from the committed lock before Xcode generation"
fi
SOURCE_PACKAGE_RESOLVED_SHA256="$(shasum -a 256 "$SOURCE_PACKAGE_RESOLVED" | awk '{print $1}')"
[[ -n "$SOURCE_PACKAGE_RESOLVED_SHA256" ]] \
  || fail "could not calculate the source Package.resolved digest"
record "source Package.resolved sha256: $SOURCE_PACKAGE_RESOLVED_SHA256"

step "Generate the Xcode project"
(cd "$REPO/MacDown2" && xcodegen generate)
"$PIN_XCODE_PACKAGES" \
  || fail "could not copy the committed Package.resolved into the generated Xcode workspace"

build() {  # $1 scheme, $2 "app" to apply ENTITLEMENTS
  local extra=()
  [[ -n "$ENTITLEMENTS" && "${2:-}" == "app" ]] && extra+=(CODE_SIGN_ENTITLEMENTS="$ENTITLEMENTS")
  [[ -n "$REQUESTED_VERSION" ]] && extra+=(MOSTLYTEXT_RELEASE_VERSION="$REQUESTED_VERSION")
  [[ -n "$REQUESTED_BUILD" ]] && extra+=(MOSTLYTEXT_BUILD_NUMBER="$REQUESTED_BUILD")
  # A custom distribution build must omit Xcode's injected debugging entitlement.
  # A distributed build must not export internal symbols for @testable tests,
  # whatever an Xcode default or a future project setting says.
  xcodebuild -project "$REPO/MacDown2/MacDown2.xcodeproj" -scheme "$1" \
    -configuration Release -destination 'platform=macOS' -derivedDataPath "$DERIVED" \
    -onlyUsePackageVersionsFromResolvedFile \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY="$UPDATE_PUBLIC_ED_KEY" \
    MOSTLYTEXT_DISTRIBUTION_CHANNEL="$DISTRIBUTION_CHANNEL" MOSTLYTEXT_UPDATE_FEED_URL="$UPDATE_FEED_URL" \
    ENABLE_HARDENED_RUNTIME=YES ENABLE_TESTABILITY=NO OTHER_CODE_SIGN_FLAGS=--timestamp \
    DEBUG_INFORMATION_FORMAT=dwarf-with-dsym \
    ${extra[@]+"${extra[@]}"} build
}
step "Release build: $APP_SCHEME"
build "$APP_SCHEME" app
step "Release build: $CLI_NAME"
build "$CLI_SCHEME"

# Do not package a release if either Xcode build rewrote or removed the
# generated workspace lock.  This is intentionally after both builds: it
# checks the resolution that produced every artifact below.
[[ "$(shasum -a 256 "$SOURCE_PACKAGE_RESOLVED" | awk '{print $1}')" == "$SOURCE_PACKAGE_RESOLVED_SHA256" ]] \
  || fail "the source Package.resolved changed during the Release builds"
"$PIN_XCODE_PACKAGES" --check \
  || fail "the generated Xcode workspace Package.resolved changed during the Release builds"

PRODUCTS="$DERIVED/Build/Products/Release"
BUILT_APP="$PRODUCTS/$APP_SCHEME.app"
APP="$OUT/$APP_NAME.app"
CLI="$PRODUCTS/$CLI_NAME"
EMBEDDED_CLI="$APP/Contents/MacOS/mostlytext-cli"
[[ -d "$BUILT_APP" && ! -L "$BUILT_APP" ]] || fail "app not produced at $BUILT_APP"
[[ ! -e "$APP" && ! -L "$APP" ]] || fail "public app already exists at $APP; use a fresh OUT"
ditto "$BUILT_APP" "$APP" || fail "could not stage the signed public app at $APP"
VERSION="$(defaults read "$APP/Contents/Info" CFBundleShortVersionString)" \
  && valid_release_version "$VERSION" || fail "invalid staged app release version"
BUILD="$(defaults read "$APP/Contents/Info" CFBundleVersion)" \
  && valid_build_number "$BUILD" || fail "invalid staged app build number"
[[ -z "$REQUESTED_VERSION" || "$VERSION" == "$REQUESTED_VERSION" ]] \
  || fail "staged app release version differs from the requested version"
[[ -z "$REQUESTED_BUILD" || "$BUILD" == "$REQUESTED_BUILD" ]] \
  || fail "staged app build number differs from the requested build"

verify_nested_version() {
  local info="$1"
  [[ "$(defaults read "$info" CFBundleShortVersionString)" == "$VERSION" \
    && "$(defaults read "$info" CFBundleVersion)" == "$BUILD" ]] \
    || fail "$2 version differs from the staged app"
}
provider="$APP/Contents/PlugIns/MostlyTextQuickLook.appex"
worker="$provider/Contents/XPCServices/MostlyTextQuickLookWorker.xpc"
verify_nested_version "$provider/Contents/Info" "Quick Look extension"
verify_nested_version "$worker/Contents/Info" "Quick Look worker"
for name_key in CFBundleName CFBundleDisplayName; do
  [[ "$(defaults read "$APP/Contents/Info" "$name_key")" == "$APP_NAME" ]] \
    || fail "staged public app $name_key is not $APP_NAME"
done
[[ "$(defaults read "$APP/Contents/Info" MostlyTextDistributionChannel)" == "$DISTRIBUTION_CHANNEL" ]] \
  || fail "staged app distribution channel differs from the requested channel"
STAGED_FEED_URL="$(defaults read "$APP/Contents/Info" SUFeedURL)" \
  || fail "staged appcast URL setting could not be read"
[[ "$STAGED_FEED_URL" == "$UPDATE_FEED_URL" ]] \
  || fail "staged appcast URL differs from the requested channel"
[[ "$(defaults read "$APP/Contents/Info" SUDefaultsDomain)" == app.mostlytext.MostlyText.Updates ]] \
  || fail "staged Sparkle preferences domain is missing or shared with app settings"
if [[ "$MODE" == "closed-beta" || -n "$UPDATE_PUBLIC_ED_KEY" ]]; then
  STAGED_UPDATE_PUBLIC_ED_KEY="$(defaults read "$APP/Contents/Info" SUPublicEDKey)" \
    || fail "staged Sparkle public key setting could not be read"
  [[ "$STAGED_UPDATE_PUBLIC_ED_KEY" == "$UPDATE_PUBLIC_ED_KEY" ]] \
    || fail "staged Sparkle public key does not match the requested channel"
fi
[[ "$(defaults read "$APP/Contents/Info" SUVerifyUpdateBeforeExtraction)" == 1 \
  && "$(defaults read "$APP/Contents/Info" SURequireSignedFeed)" == 1 ]] \
  || fail "staged Sparkle signature-verification flags are absent"
record "public app: $APP_NAME.app (staged from $APP_SCHEME.app)"
[[ -f "$CLI" && ! -L "$CLI" && -x "$CLI" ]] || fail "executable CLI not produced at $CLI"
[[ -f "$EMBEDDED_CLI" && ! -L "$EMBEDDED_CLI" && -x "$EMBEDDED_CLI" ]] \
  || fail "embedded executable CLI not produced at $EMBEDDED_CLI"
[[ -f "$APP/Contents/Frameworks/Sparkle.framework/Sparkle" ]] \
  || fail "the Sparkle update framework is missing from the staged app"
record "public CLI: $CLI_NAME (scheme $CLI_SCHEME)"
record "embedded CLI: Contents/MacOS/mostlytext-cli"
record "CLI installation: embedded app helper or explicit user-created symlink"
record "version: $VERSION ($BUILD)"
verify_bundle_id() {
  local actual
  actual="$(defaults read "$1/Contents/Info" CFBundleIdentifier)" && [[ "$actual" == "$2" ]] \
    || fail "unexpected bundle identity for $1"
}
BUNDLE_ID=app.mostlytext.MostlyText
verify_bundle_id "$APP" "$BUNDLE_ID"
verify_bundle_id "$provider" "$BUNDLE_ID.QuickLook"
verify_bundle_id "$worker" "$BUNDLE_ID.QuickLook.Worker"
record "bundle id: $BUNDLE_ID"

# ---------------------------------------------------------------- 3. sign-check
# Xcode signs MostlyText's targets and the embedded Sparkle framework, but
# a Release build can leave the SwiftPM binary's four Sparkle helpers ad-hoc.
# Sign that pinned layout inside out before checking every Mach-O.
step "Sign Sparkle's embedded helpers"
STAGE_APP="$REPO/release/macos/stage_app.py"
python3 -B "$STAGE_APP" check "$APP"
# Xcode signs this framework inside the worker. Check its canonical executable
# and metadata without re-signing it or replacing the enclosing XPC seal.
d2_name=MostlyTextQuickLookD2
d2_framework="$worker/Contents/Frameworks/$d2_name.framework"
d2_version="$d2_framework/Versions/A"
d2_binary="$d2_version/$d2_name"
d2_info="$d2_version/Resources/Info"
d2_id="$BUNDLE_ID.QuickLook.Worker.D2"
[[ -f "$d2_binary" && ! -L "$d2_binary" && -L "$d2_framework/$d2_name" \
    && "$d2_framework/$d2_name" -ef "$d2_binary" ]] || fail "invalid Quick Look D2 framework layout"
verify_nested_version "$d2_info" "Quick Look D2 framework"
[[ "$(defaults read "$d2_info" CFBundleIdentifier)" == "$d2_id" \
    && "$(defaults read "$d2_info" CFBundleExecutable)" == "$d2_name" \
    && "$(defaults read "$d2_info" CFBundlePackageType)" == FMWK ]] || fail "unexpected Quick Look D2 metadata"
sparkle="$APP/Contents/Frameworks/Sparkle.framework"
sparkle_version="$sparkle/Versions/B"
sparkle_helpers=(
  "$sparkle_version/Autoupdate"
  "$sparkle_version/Updater.app"
  "$sparkle_version/XPCServices/Downloader.xpc"
  "$sparkle_version/XPCServices/Installer.xpc"
)
for directory in "$APP/Contents" "$APP/Contents/Frameworks" "$sparkle" \
  "$sparkle/Versions" "$sparkle_version" "$sparkle_version/XPCServices"; do
  [[ -d "$directory" && ! -L "$directory" ]] || fail "unexpected Sparkle signing directory: $directory"
done
[[ -f "${sparkle_helpers[0]}" ]] || fail "expected Sparkle Autoupdate executable is missing"
for helper in "${sparkle_helpers[@]:1}"; do
  [[ -d "$helper" ]] || fail "expected Sparkle helper bundle is missing: $helper"
done
for helper in "${sparkle_helpers[@]}"; do
  [[ ! -L "$helper" ]] || fail "refusing a symlink at the Sparkle signing path: $helper"
done
for helper in "${sparkle_helpers[@]}"; do
  codesign --force --sign "$IDENTITY" --timestamp --options runtime \
    --preserve-metadata=identifier,entitlements "$helper"
done
codesign --force --sign "$IDENTITY" --timestamp --options runtime --preserve-metadata=identifier "$sparkle"
codesign --force --sign "$IDENTITY" --timestamp --options runtime \
  --preserve-metadata=identifier,entitlements "$APP"

# The private build's mask can leave both executables and newly written
# signatures accessible only to the installer. Keep that mask outside the app.
python3 -B "$STAGE_APP" permissions "$APP"
step "Check signatures"
codesign --verify --strict --all-architectures "$d2_framework"
codesign --verify --deep --strict --verbose=2 "$APP" 2>&1 | tee "$EVIDENCE/codesign-verify-app.txt"
codesign --verify --strict --verbose=2 "$CLI" 2>&1 | tee "$EVIDENCE/codesign-verify-cli.txt"
codesign -dvvv --xml --entitlements - "$APP" > "$EVIDENCE/codesign-display-app.txt" 2>&1
codesign -dvvv "$CLI" > "$EVIDENCE/codesign-display-cli.txt" 2>&1
: > "$EVIDENCE/macho-signatures.txt"
macho_count=0
# A process substitution can lose a failed traversal's exit status. Complete
# the scan first, then reconcile the exact paths with the release inventory.
find "$APP" "$CLI" -type f -print0 > "$EVIDENCE/candidate-files.nul" || fail "incomplete binary traversal"
: > "$EVIDENCE/checked-binaries.nul"
while IFS= read -r -d '' binary; do
  description="$(file -E -b "$binary")" && [[ -n "$description" ]] || fail "cannot classify $binary"
  [[ "$description" == Mach-O* ]] || continue
  rel="${binary#"$OUT"/}"
  rel="${rel#"$PRODUCTS"/}"
  arch_list="$(lipo -archs "$binary")" && [[ -n "$arch_list" ]] || fail "cannot read architectures for $rel"
  [[ "$arch_list" != *$'\n'* ]] || fail "unexpected architecture output for $rel"
  read -r -a architectures <<< "$arch_list"
  [[ -n "${architectures[0]:-}" ]] || fail "missing architectures for $rel"
  if [[ "$binary" == "$d2_binary" ]]; then
    [[ "${architectures[*]}" == "arm64 x86_64" || "${architectures[*]}" == "x86_64 arm64" ]] \
      || fail "expected both Quick Look D2 architectures"
  fi
  seen=" "
  for arch in "${architectures[@]}"; do
    [[ "$arch" =~ ^[A-Za-z0-9_]+$ && "$seen" != *" $arch "* ]] || fail "invalid architecture for $rel"
    seen+="$arch "
    info="$(codesign -dvv --arch "$arch" "$binary" 2>&1)" || fail "cannot read the signature for $rel ($arch)"
    grep -q "Authority=Developer ID Application: .*($TEAM_ID)" <<<"$info" || fail "$rel ($arch) is not signed with the Developer ID identity"
    grep -q 'Timestamp=' <<<"$info" || fail "$rel ($arch) has no secure timestamp"
    grep -Eq 'flags=0x[0-9a-f]+\(.*runtime' <<<"$info" || fail "$rel ($arch) lacks the hardened runtime"
    if [[ "$binary" == "$d2_binary" ]]; then
      grep -Fxq "Identifier=$d2_id" <<<"$info" && grep -Fxq "TeamIdentifier=$TEAM_ID" <<<"$info" \
        || fail "wrong Quick Look D2 signing identity ($arch)"
    fi
    codesign -d --arch "$arch" --xml --entitlements - "$binary" 2>/dev/null | python3 -c '
import plistlib, sys

data = sys.stdin.buffer.read()
grants = plistlib.loads(data) if data else {}
if sys.argv[1] == sys.argv[2] and grants != {}:
    sys.exit("unexpected Quick Look D2 entitlements")
if grants.get("com.apple.security.get-task-allow", False) is not False:
    sys.exit(1)
' "$binary" "$d2_binary" || fail "$rel ($arch) requests com.apple.security.get-task-allow or its entitlements could not be checked"
    echo "ok  $rel ($arch)" >> "$EVIDENCE/macho-signatures.txt"
  done
  macho_count=$((macho_count + 1))
  printf '%s\0' "$binary" >> "$EVIDENCE/checked-binaries.nul"
done < "$EVIDENCE/candidate-files.nul"
python3 - "$REPO/compliance/inventory.json" "$APP" "$CLI" "$EVIDENCE/checked-binaries.nul" <<'PYTHON'
import json, os, sys
from pathlib import Path

inventory, app, cli, checked = map(Path, sys.argv[1:])
paths = json.loads(inventory.read_bytes())["artifact"]["macho_files"]
expected = [os.fsencode(app / name) for name in paths] + [os.fsencode(cli)]
observed = checked.read_bytes().split(b"\0")
if not paths or observed[-1] != b"" or sorted(map(os.path.normpath, observed[:-1])) != sorted(map(os.path.normpath, expected)):
    raise SystemExit("Checked binary paths do not match the release inventory and CLI")
PYTHON
record "mach-o binaries checked: $macho_count"
record "mach-o architecture slices checked: $(wc -l < "$EVIDENCE/macho-signatures.txt" | tr -d ' ')"

# ---------------------------------------------------------------- 3b. symbols
# Keep the debug symbols so crash reports from this build can be read later.
# They are not distributed: the DMG holds only the app and the licence. Each
# shipped executable's UUIDs must match its dSYM, or the symbols are useless.
step "Keep debug symbols"
case "$MODE" in  # the DMG and the symbols archive share this, so they can't be mixed up
  release-candidate) BUILD_SUFFIX="" ;;
  closed-beta)       BUILD_SUFFIX="-closed-beta" ;;
  *)                 BUILD_SUFFIX="-dryrun" ;;
esac
DSYMS="$OUT/dSYMs"
DSYM_ARCHIVE="$OUT/$APP_NAME-$VERSION-$BUILD$BUILD_SUFFIX-dSYMs.zip"
mkdir -p "$DSYMS"
: > "$EVIDENCE/dsym-uuids.txt"
symbols_ok=1
uuids() { dwarfdump --uuid "$1" 2>>"$EVIDENCE/dsym-dwarfdump.stderr" | awk '$1 == "UUID:" {print $2, $3}' | sort; }
check_symbols() {  # $1 dSYM name in the build products, $2 shipped executable
  local dsym="$PRODUCTS/$1" expected actual
  if [[ ! -d "$dsym" || -L "$dsym" ]]; then
    echo "missing  $1 for ${2#"$OUT"/}" >> "$EVIDENCE/dsym-uuids.txt"; symbols_ok=0; return
  fi
  [[ -e "$DSYMS/$1" ]] || ditto "$dsym" "$DSYMS/$1" || fail "could not copy $1"
  expected="$(uuids "$2")" || expected=""
  actual="$(uuids "$DSYMS/$1")" || actual=""  # the copy that gets archived
  # Matching partial output is insufficient for the two required D2 slices.
  if [[ "$2" == "$d2_binary" && "$(awk '{print $2}' <<<"$expected" | LC_ALL=C sort)" != $'(arm64)\n(x86_64)' ]]; then
    expected=""
  fi
  if [[ -n "$expected" && "$expected" == "$actual" ]]; then
    echo "match    $1 ${2#"$OUT"/}: $(tr '\n' ' ' <<<"$expected")" >> "$EVIDENCE/dsym-uuids.txt"
  else
    echo "MISMATCH $1 ${2#"$OUT"/}" >> "$EVIDENCE/dsym-uuids.txt"; symbols_ok=0
  fi
}
executable() {  # an unreadable name leaves a path with no UUIDs, so it is reported as a mismatch
  local name
  name="$(defaults read "$1/Contents/Info" CFBundleExecutable 2>/dev/null)" || name=""
  echo "$1/Contents/MacOS/$name"
}
check_symbols "$APP_SCHEME.app.dSYM" "$(executable "$APP")"
check_symbols "MostlyTextQuickLook.appex.dSYM" "$(executable "$provider")"
check_symbols "MostlyTextQuickLookWorker.xpc.dSYM" "$(executable "$worker")"
check_symbols "$d2_name.framework.dSYM" "$d2_binary"
check_symbols "$CLI_NAME.dSYM" "$CLI"
check_symbols "$CLI_NAME.dSYM" "$EMBEDDED_CLI"
# Keep any other symbols the build made (a dynamic framework, say) too, so a
# crash in one can still be read; they have no shipped binary to check here.
for extra in "$PRODUCTS"/*.dSYM; do
  [[ -d "$extra" && ! -L "$extra" && ! -e "$DSYMS/${extra##*/}" ]] || continue
  ditto "$extra" "$DSYMS/${extra##*/}" || fail "could not copy ${extra##*/}"
  echo "kept     ${extra##*/} (not matched to a shipped binary)" >> "$EVIDENCE/dsym-uuids.txt"
done
ditto -c -k --keepParent "$DSYMS" "$DSYM_ARCHIVE" || fail "could not archive the debug symbols"
if (( symbols_ok )); then
  record "debug symbols: kept, UUIDs match (not distributed)"
else
  record "debug symbols: missing or mismatched, see dsym-uuids.txt"
  gate "debug symbols are missing or don't match the shipped binaries; see dsym-uuids.txt"
fi

# ---------------------------------------------------------------- 4. licences
# Before anything is sent to Apple: the built app must match the licence
# inventory's artifact contract (runtime resources, notices, licence) and all
# release rules. Stapling later adds only the notarisation ticket, which
# doesn't change these resources.
step "Licence gate against the built app"
git -C "$REPO" show HEAD:LICENSE > "$EVIDENCE/LICENSE" || fail "could not freeze the committed licence"
check_licence() {
  [[ -s "$1" && ! -L "$1" ]] && cmp -s "$EVIDENCE/LICENSE" "$1" || fail "distribution licence differs at $1"
}
check_licence "$REPO/LICENSE"
check_licence "$APP/Contents/Resources/LICENSE"
if python3 "$REPO/compliance/tools/compliance.py" check --release --artifact "$APP" \
     > "$EVIDENCE/compliance-artifact.txt" 2>&1; then
  record "licence gate: passed"
else
  record "licence gate: $(grep -c '^FAIL:' "$EVIDENCE/compliance-artifact.txt" || true) failure(s), see compliance-artifact.txt"
  gate "licence gate (compliance.py check --release --artifact) failed; see compliance-artifact.txt"
fi

# ---------------------------------------------------------------- 5. notarise
notary_response() {
  python3 - "$@" <<'PYTHON'
import hashlib, json, math, re, sys
from pathlib import Path

def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate response key")
        result[key] = value
    return result

def finite(value):
    raise ValueError("nonfinite response value")

def finite_float(value):
    number = float(value)
    if not math.isfinite(number):
        raise ValueError("nonfinite response number")
    return number

try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        value = json.load(handle, object_pairs_hook=unique, parse_constant=finite, parse_float=finite_float)
    if not isinstance(value, dict):
        raise ValueError("response is not an object")
    if len(sys.argv) == 4:
        if not isinstance(value.get("jobId"), str) or value["jobId"].lower() != sys.argv[2].lower():
            raise ValueError("log belongs to a different submission")
        if value.get("status") != "Accepted" or type(value.get("statusCode")) is not int or value["statusCode"] != 0:
            raise ValueError("log does not confirm acceptance")
        digest = hashlib.sha256()
        with Path(sys.argv[3]).open("rb") as archive:
            for block in iter(lambda: archive.read(1024 * 1024), b""):
                digest.update(block)
        if value.get("sha256") != digest.hexdigest():
            raise ValueError("notarization log does not match the submitted bytes")
        sys.exit(0)
    identity, status = value.get("id"), value.get("status")
    if not isinstance(identity, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]{0,127}", identity):
        raise ValueError("missing or unsafe submission identity")
    if not isinstance(status, str) or not re.fullmatch(r"[A-Za-z][A-Za-z ]{0,63}", status):
        raise ValueError("missing or unsafe submission status")
    print(identity + "\t" + status)
except (OSError, ValueError) as error:
    print("Invalid notarization response: " + str(error), file=sys.stderr)
    sys.exit(1)
PYTHON
}

notarise() {  # $1 file to submit, $2 evidence name
  local id status fields submit_status=0 log_status=0
  local response="$EVIDENCE/notary-$2-submit.json"
  # Capture before testing the exit: a rejected/failed wait can still return
  # a submission identity whose diagnostic log must be retained.
  if xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json \
      > "$response" 2> "$EVIDENCE/notary-$2-submit.stderr"; then
    submit_status=0
  else
    submit_status=$?
  fi
  printf '%s\n' "$submit_status" > "$EVIDENCE/notary-$2-submit.exitcode"
  record "notarisation submit $2: exit $submit_status"
  if fields="$(notary_response "$response" 2> "$EVIDENCE/notary-$2-response.stderr")"; then
    IFS=$'\t' read -r id status <<< "$fields"
  else
    fail "invalid notarisation response for $2 (submit exit $submit_status); see notary-$2-submit.json, .stderr, .exitcode and notary-$2-response.stderr"
  fi
  record "notarisation $2: $id $status"
  # Fetch Apple's log before judging the status: it explains a rejection.
  local log_ok=0 log="$EVIDENCE/notary-$2-log.json"
  [[ ! -e "$log" && ! -L "$log" ]] || fail "unexpected existing notarisation log for $2"
  xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" "$log" \
    2> "$EVIDENCE/notary-$2-log.stderr" || log_status=$?
  if (( log_status == 0 )) && [[ -f "$log" && -s "$log" && ! -L "$log" ]] &&
     notary_response "$log" "$id" "$1" 2>> "$EVIDENCE/notary-$2-log.stderr"; then
    log_ok=1
    record "notarisation log $2: captured"
  else
    record "notarisation log $2: NOT captured or not verified"
  fi
  printf '%s\n' "$log_status" > "$EVIDENCE/notary-$2-log.exitcode"
  [[ "$status" == "Accepted" ]] || fail "notarisation of $2 returned '$status' (submit exit $submit_status); see notary-$2-log.json and notary-$2-submit.json"
  (( submit_status == 0 )) || fail "notarisation submission command failed for $2 (exit $submit_status); see notary-$2-submit.json, .stderr and .exitcode"
  (( log_ok )) || gate "the notarisation log for $2 ($id) could not be downloaded or verified"
}
step "Notarise the app"
ditto -c -k --keepParent "$APP" "$OUT/$APP_ARCHIVE_NAME"
notarise "$OUT/$APP_ARCHIVE_NAME" app
xcrun stapler staple "$APP"
# The app's notarised bytes already include mostlytext-cli. Its public mostlytext
# command is an explicit user-created symlink to that embedded helper. A copied
# standalone binary cannot locate its containing app and is not distributed.

# ---------------------------------------------------------------- 6. dmg
DMG="$OUT/$APP_NAME-$VERSION-$BUILD$BUILD_SUFFIX.dmg"
step "Build the DMG"
STAGE="$OUT/dmg-stage"
rm -rf "$STAGE" && mkdir -p "$STAGE"
ditto "$APP" "$STAGE/$APP_NAME.app"
python3 -B "$STAGE_APP" permissions "$STAGE/$APP_NAME.app"
codesign --verify --deep --strict --all-architectures "$STAGE/$APP_NAME.app"
check_licence "$REPO/LICENSE"
check_licence "$STAGE/$APP_NAME.app/Contents/Resources/LICENSE"
install -m 0644 "$EVIDENCE/LICENSE" "$STAGE/LICENSE.txt"
check_licence "$STAGE/LICENSE.txt"
(umask 022; ln -s /Applications "$STAGE/Applications")
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
step "Notarise the DMG"
notarise "$DMG" dmg
xcrun stapler staple "$DMG"

# ---------------------------------------------------------------- 7. verify
step "Verify"
{
  echo "## stapler validate app";  xcrun stapler validate "$APP"
  echo "## stapler validate dmg";  xcrun stapler validate "$DMG"
  echo "## spctl exec (app)";      spctl --assess --type execute --verbose=4 "$APP"
  echo "## spctl open (dmg)";      spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG"
  echo "## codesign verify (dmg)"; codesign --verify --verbose=2 "$DMG"
  if command -v syspolicy_check >/dev/null; then
    echo "## syspolicy_check distribution"; syspolicy_check distribution "$APP"
  fi
} 2>&1 | tee "$EVIDENCE/verify.txt"

step "Hashes"
# The DMG is the distributable. Retain the notarisation vehicle, separate
# build product and actual embedded helper hashes as non-distributed evidence.
{
  shasum -a 256 "$DMG"
  echo "# not distributed: release metadata, notarisation vehicle, compiled CLI, embedded helper and debug symbols"
  # Keep the source and update identity in the same manifest as the stapled DMG.
  shasum -a 256 "$EVIDENCE/summary.txt" "$APP/Contents/Info.plist"
  shasum -a 256 "$OUT/$APP_ARCHIVE_NAME" "$CLI" "$EMBEDDED_CLI" "$DSYM_ARCHIVE"
} | tee "$EVIDENCE/SHA256SUMS"

echo
echo "Done ($MODE). DMG: $DMG"
if [[ "$MODE" == "dry-run" ]] && grep -q '^UNVERIFIED' "$EVIDENCE/summary.txt"; then
  echo "Dry run recorded UNVERIFIED items (see summary.txt). This output is not a release."
fi
echo "Evidence: $EVIDENCE (contains no secrets; review before committing)"
