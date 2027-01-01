"""Behavioural tests for release/macos/sign-notarize-dmg.sh.

The script only does real work on a Mac, but its control flow (which mode
tolerates which failure) can be tested anywhere bash runs. Each test copies
the script into a throwaway git repository, puts stub versions of the Apple
tools and of compliance.py on PATH, and runs it.

The invariant under test: --dry-run records an incomplete release gate as
UNVERIFIED and continues; --release-candidate stops on the same condition,
and stops on a failing licence gate before anything is sent to Apple.

Run: python3 -m unittest discover -s compliance/tests
"""

from __future__ import annotations

import os
import json
import shutil
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / "release/macos/sign-notarize-dmg.sh"
PIN_SCRIPT = REPO / "MacDown2/scripts/pin-xcode-package-versions.sh"

STUBS = {
    "security": 'echo \'  1) ABCDEF "Developer ID Application: Test Owner (TEAMID1234)"\'',
    "sw_vers": 'echo 26.0',
    "xcodegen": "mkdir -p MacDown2.xcodeproj",
    "spctl": "true",
    "syspolicy_check": 'echo "syspolicy_check $*" >> "$CALLS"; exit "${SYSPOLICY_STATUS:-0}"',
    "find": textwrap.dedent("""\
        if [ "${FIND_FAILURE:-}" = partial ]; then
          printf '%s\\0' "$1/Contents/MacOS/MacDown2"
          exit 12
        fi
        [ "${FIND_FAILURE:-}" != empty ] || exit 0
        exec /usr/bin/find "$@"
        """),
    "file": textwrap.dedent("""\
        for last in "$@"; do :; done
        case "$last" in
          */mostlytext-cli)
            [ "${FILE_FAILURE:-}" != error ] || exit 16
            if [ "${FILE_FAILURE:-}" = skipped ]; then echo data; exit 0; fi;;
        esac
        case "$last" in
          */Contents/MacOS/*|*/B/Sparkle|*/B/Autoupdate|*/A/MostlyTextQuickLookD2|*/mostlytext) echo Mach-O;;
          *) echo data;;
        esac"""),
    "lipo": 'echo "${FIXTURE_ARCHS-arm64 x86_64}"',
    # One UUID per slice, named after the binary. STALE_DSYM=<name> gives that
    # dSYM a different UUID, as if it came from another build; STALE_EXEC=<file>
    # does the same to one shipped executable only.
    "dwarfdump": textwrap.dedent("""\
        shift
        for f in "$@"; do
          [ -e "$f" ] || exit 1
          b="$(basename "$f")"; n="${b%%.*}"
          [ "$n" = mostlytext-cli ] && n=mostlytext
          case "$f" in
            *.dSYM) [ "${STALE_DSYM:-}" = "$n" ] && n="stale-$n";;
            *) [ "${STALE_EXEC:-}" = "$b" ] && n="stale-$n";;
          esac
          printf 'UUID: UUID-%s-A (arm64) %s\\n' "$n" "$f"
          if [ "${D2_PARTIAL_UUID:-0}" = 1 ] && [ "$n" = MostlyTextQuickLookD2 ]; then continue; fi
          printf 'UUID: UUID-%s-X (x86_64) %s\\n' "$n" "$f"
        done"""),
    "shasum": textwrap.dedent("""\
        shift 2
        for f in "$@"; do
          if grep -q 'rewritten by xcodebuild' "$f"; then digest=1111
          elif grep -q 'altered before release' "$f"; then digest=2222
          else digest=0000
          fi
          echo "$digest  $f"
        done"""),
    "defaults": ('case "$3" in CFBundleShortVersionString) cat "$2.release-version";; '
                 'CFBundleVersion) cat "$2.build-number";; '
                 'MostlyTextDistributionChannel) cat "$2.channel";; '
                 'SUFeedURL) cat "$2.feed";; '
                 'SUDefaultsDomain) printf "%s" "${STAGED_DEFAULTS_DOMAIN-app.mostlytext.MostlyText.Updates}";; '
                 'SUPublicEDKey) cat "$2.key";; '
                 'SUVerifyUpdateBeforeExtraction|SURequireSignedFeed) echo 1;; '
                 'CFBundlePackageType) echo FMWK;; '
                 'CFBundleExecutable) case "$2" in */MostlyTextQuickLookD2.framework/*) echo MostlyTextQuickLookD2; exit;; esac; '
                 'bundle="$(basename "$(dirname "$(dirname "$2")")")"; '
                 'case "$bundle" in MostlyText.app|MacDown2.app) echo MacDown2;; *) echo "${bundle%.*}";; esac;; '
                 'CFBundleIdentifier) case "$2" in '
                 '*/MostlyTextQuickLookD2.framework/*) key=d2; id=app.mostlytext.MostlyText.QuickLook.Worker.D2;; '
                 '*/MostlyText.app/*/MostlyTextQuickLookWorker.xpc/*) key=worker; id=app.mostlytext.MostlyText.QuickLook.Worker;; '
                 '*/MostlyTextQuickLook.appex/*) key=provider; id=app.mostlytext.MostlyText.QuickLook;; '
                 '*) key=app; id=app.mostlytext.MostlyText;; esac; '
                 'if [ "${WRONG_ID:-}" = "$key" ]; then echo com.example.Wrong; else echo "$id"; fi;; '
                 'CFBundleName|CFBundleDisplayName) if [ "${WRONG_APP_NAME:-0}" = 1 ]; then echo MacDown2; '
                 'else echo MostlyText; fi;; *) echo com.example.App;; esac'),
    "codesign": textwrap.dedent("""\
        echo "codesign $*" >> "$CALLS"
        case "$*" in
          *--force*Installer.xpc) [ "${FAIL_SPARKLE_SIGNING:-0}" != 1 ] || exit 1;;
          *--verify*MostlyTextQuickLookD2.framework) [ "${D2_INVALID_SEAL:-0}" != 1 ] || exit 1;;
          *--arch*x86_64*--entitlements*MostlyTextQuickLookD2)
            if [ "${D2_ENTITLEMENT:-0}" = 1 ]; then
              printf '%s\\n' '<plist version="1.0"><dict><key>com.apple.security.network.client</key><true/></dict></plist>'
            fi;;
          *-dvv*--arch*MostlyTextQuickLookD2)
            printf '%s\\n' "Identifier=${D2_SIGNED_ID-app.mostlytext.MostlyText.QuickLook.Worker.D2}" \\
              "TeamIdentifier=${D2_TEAM-TEAMID1234}" "Authority=Developer ID Application: Test Owner (TEAMID1234)" \\
              "Timestamp=now" "flags=0x10000(runtime)" >&2;;
          *--arch*x86_64*--entitlements*mostlytext-cli)
            if [ "${DEBUG_ENTITLEMENT:-0}" = 1 ]; then
              printf '%s\\n' '<plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>'
            fi;;
          *-d*) printf "Authority=Developer ID Application: Test Owner (TEAMID1234)\\nTimestamp=now\\nflags=0x10000(runtime)\\n" >&2;;
        esac
        true"""),
    "hdiutil": textwrap.dedent("""\
        while [ $# -gt 1 ]; do
          if [ "$1" = -srcfolder ] && [ -f "$2/LICENSE.txt" ]; then
            echo "hdiutil create includes LICENSE.txt" >> "$CALLS"
          fi
          shift
        done
        touch "$1"
        """),
    "ditto": 'echo "ditto $*" >> "$CALLS"; if [ "$1" = -c ]; then for last in "$@"; do :; done; touch "$last"; else cp -R "$1" "$2"; fi',
    "xcodebuild": textwrap.dedent("""\
        if [ "$1" = -version ]; then echo "Xcode 26.0"; exit 0; fi
        echo "xcodebuild $*" >> "$CALLS"
        while [ $# -gt 0 ]; do
          case "$1" in
            -derivedDataPath) dd="$2"; shift;;
            -project) project="$2"; shift;;
            -scheme) scheme="$2"; shift;;
            MOSTLYTEXT_DISTRIBUTION_CHANNEL=*) channel="${1#*=}";;
            MOSTLYTEXT_UPDATE_FEED_URL=*) feed="${1#*=}";;
            MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY=*) key="${1#*=}";;
            MOSTLYTEXT_RELEASE_VERSION=*) release_version="${1#*=}";;
            MOSTLYTEXT_BUILD_NUMBER=*) build_number="${1#*=}";;
          esac
          shift
        done
        if [ "${XCODE_REWRITES_LOCK:-0}" = 1 ]; then
          workspace="$(dirname "$project")/MacDown2.xcodeproj/project.xcworkspace/xcshareddata/swiftpm"
          mkdir -p "$workspace"
          printf 'rewritten by xcodebuild\\n' > "$workspace/Package.resolved"
        fi
        if [ "${XCODE_REWRITES_SOURCE_AND_WORKSPACE_LOCK:-0}" = 1 ]; then
          source="$(dirname "$project")/Packages/MacDownKit/Package.resolved"
          workspace="$(dirname "$project")/MacDown2.xcodeproj/project.xcworkspace/xcshareddata/swiftpm"
          printf 'rewritten by xcodebuild\\n' > "$source"
          mkdir -p "$workspace"
          cp "$source" "$workspace/Package.resolved"
        fi
        out="$dd/Build/Products/Release"; mkdir -p "$out"
        if [ "$scheme" = MacDown2 ]; then
          contents="$out/MacDown2.app/Contents"
          mkdir -p "$contents/MacOS"
          provider="$contents/PlugIns/MostlyTextQuickLook.appex/Contents"
          worker="$provider/XPCServices/MostlyTextQuickLookWorker.xpc/Contents"
          mkdir -p "$contents/MacOS" "$provider/MacOS" "$worker/MacOS"
          touch "$contents/MacOS/MacDown2" "$provider/MacOS/MostlyTextQuickLook" \\
            "$worker/MacOS/MostlyTextQuickLookWorker"
          d2="$worker/Frameworks/MostlyTextQuickLookD2.framework"
          mkdir -p "$d2/Versions/A/Resources"
          touch "$d2/Versions/A/MostlyTextQuickLookD2"
          ln -s A "$d2/Versions/Current"
          if [ "${D2_MISSING_ALIAS:-0}" != 1 ]; then
            ln -s Versions/Current/MostlyTextQuickLookD2 "$d2/MostlyTextQuickLookD2"
          fi
          for dsym in MacDown2.app.dSYM MostlyTextQuickLook.appex.dSYM MostlyTextQuickLookWorker.xpc.dSYM \\
            MostlyTextQuickLookD2.framework.dSYM; do
            [ "${MISSING_DSYM:-}" = "$dsym" ] || mkdir -p "$out/$dsym/Contents/Resources/DWARF"
          done
          [ -z "${EXTRA_DSYM:-}" ] || mkdir -p "$out/$EXTRA_DSYM/Contents/Resources/DWARF"
          for bundle in "$contents" "$provider" "$worker" "$d2/Versions/A/Resources"; do
            printf '%s' "${release_version:-0.1.0}" > "$bundle/Info.release-version"
            printf '%s' "${build_number:-7}" > "$bundle/Info.build-number"
          done
          if [ -n "${STAGED_PROVIDER_BUILD:-}" ]; then
            printf '%s' "$STAGED_PROVIDER_BUILD" > "$provider/Info.build-number"
          fi
          if [ -n "${STAGED_D2_BUILD:-}" ]; then
            printf '%s' "$STAGED_D2_BUILD" > "$d2/Versions/A/Resources/Info.build-number"
          fi
          printf '%s' "${STAGED_CHANNEL-${channel:-production}}" > "$contents/Info.channel"
          if [ "${UNREADABLE_FEED:-0}" != 1 ]; then
            printf '%s' "${STAGED_FEED-${feed-https://mostlytext.app/appcast.xml}}" > "$contents/Info.feed"
          fi
          printf '%s' "${STAGED_KEY-${key-$MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY}}" > "$contents/Info.key"
          sparkle="$contents/Frameworks/Sparkle.framework"
          version="$sparkle/Versions/B"
          for helper in Updater.app XPCServices/Downloader.xpc XPCServices/Installer.xpc; do
            if [ "${MISSING_SPARKLE_INSTALLER:-0}" = 1 ] && [ "$helper" = XPCServices/Installer.xpc ]; then continue; fi
            exe="${helper##*/}"
            mkdir -p "$version/$helper/Contents/MacOS"
            touch "$version/$helper/Contents/MacOS/${exe%.*}"
          done
          mkdir -p "$contents/Resources"
          cp "$(dirname "$project")/../LICENSE" "$contents/Resources/LICENSE"
          if [ "${WRONG_PACKAGED_LICENSE:-}" = yes ]; then echo changed > "$contents/Resources/LICENSE"; fi
          touch "$version/Sparkle" "$version/Autoupdate"
          ln -s B "$sparkle/Versions/Current"
          ln -s Versions/Current/Sparkle "$sparkle/Sparkle"
          if [ "${ESCAPING_SPARKLE_VERSIONS:-0}" = 1 ]; then
            mv "$sparkle/Versions" "$dd/outside-sparkle-versions"
            ln -s "$dd/outside-sparkle-versions" "$sparkle/Versions"
          fi
          if [ "${MISSING_EMBEDDED_CLI:-0}" != 1 ]; then
            touch "$out/MacDown2.app/Contents/MacOS/mostlytext-cli"
            if [ "${NONEXECUTABLE_EMBEDDED_CLI:-0}" != 1 ]; then chmod +x "$out/MacDown2.app/Contents/MacOS/mostlytext-cli"; fi
          fi
        elif [ "$scheme" = MostlyTextCLI ]; then
          touch "$out/mostlytext"; chmod +x "$out/mostlytext"
          [ "${MISSING_DSYM:-}" = mostlytext.dSYM ] || mkdir -p "$out/mostlytext.dSYM/Contents/Resources/DWARF"
        else echo "Unknown build scheme: $scheme" >&2; exit 65; fi"""),
    "xcrun": textwrap.dedent("""\
        echo "xcrun $*" >> "$CALLS"
        case "$1 $2" in
          "notarytool submit")
            case "$3" in *.dmg) stage=dmg;; */mostlytext.zip) stage=cli;; *) stage=app;; esac
            if [ "$stage" = "${NOTARY_FAIL_STAGE:-app}" ]; then
              if [ "${NOTARY_RESPONSE+x}" = x ]; then printf '%s' "$NOTARY_RESPONSE"
              else printf '{"id": "sub-1", "status": "%s"}\\n' "${NOTARY_STATUS:-Accepted}"
              fi
              printf '%s' "${NOTARY_DIAGNOSTIC:-}" >&2
              exit "${NOTARY_SUBMIT_EXIT:-0}"
            fi
            printf '{"id": "sub-1", "status": "Accepted"}\\n';;
          "notarytool log")
            if [ "${NOTARY_LOG_FAILS:-0}" = 1 ]; then echo 'fixture log diagnostic' >&2; exit 1; fi
            for last in "$@"; do :; done
            if [ "${CHANGE_LICENSE_DURING_NOTARY:-}" = yes ]; then echo changed > "$FIXTURE_LICENSE"; fi
            case "$last" in
              *notary-dmg-log.json) stage=dmg;;
              *) stage=app;;
            esac
            if [ "$stage" = "${NOTARY_FAIL_STAGE:-app}" ]; then
              [ "${NO_LOG_FILE:-}" != yes ] || exit 0
              if [ "${FIXTURE_LOG+x}" = x ]; then printf '%s' "$FIXTURE_LOG" > "$last"; exit 0; fi
            fi
            printf '{"jobId":"SUB-1","status":"Accepted","statusCode":0,"sha256":"e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"}' > "$last";;
        esac
        true"""),
}

FAKE_COMPLIANCE = textwrap.dedent("""\
    import os, sys
    if __name__ != "__main__":
        from pathlib import Path
        from runpy import run_path
        tools = Path(os.environ["RELEASE_TEST_COMPLIANCE_TOOLS"])
        sys.path.insert(0, str(tools))
        resolve_artifact_link = run_path(str(tools / "compliance.py"))["resolve_artifact_link"]
    elif os.environ.get("COMPLIANCE_FAILS") == "1":
        print("FAIL: example release-gate failure")
        sys.exit(1)
    else:
        print("compliance check (release): passed")
    """)


class ReleaseScriptModeTests(unittest.TestCase):
    def setUp(self) -> None:
        if shutil.which("bash") is None or shutil.which("git") is None:
            self.skipTest("needs bash and git")
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.repo = base / "repo"
        (self.repo / "release/macos").mkdir(parents=True)
        (self.repo / "compliance/tools").mkdir(parents=True)
        (self.repo / "MacDown2").mkdir()
        shutil.copy(SCRIPT, self.repo / "release/macos/sign-notarize-dmg.sh")
        shutil.copy(SCRIPT.with_name("stage_app.py"), self.repo / "release/macos")
        shutil.copyfile(REPO / "LICENSE", self.repo / "LICENSE")
        shutil.copyfile(REPO / "compliance/inventory.json", self.repo / "compliance/inventory.json")
        (self.repo / "compliance/tools/compliance.py").write_text(FAKE_COMPLIANCE)
        package_dir = self.repo / "MacDown2/Packages/MacDownKit"
        package_dir.mkdir(parents=True)
        (package_dir / "Package.resolved").write_text('{"pins": []}\n')
        pin_script = self.repo / "MacDown2/scripts/pin-xcode-package-versions.sh"
        pin_script.parent.mkdir()
        shutil.copy(PIN_SCRIPT, pin_script)
        pin_script.chmod(0o755)
        (self.repo / ".gitignore").write_text("build/\nMacDown2/MacDown2.xcodeproj/\n")
        bin_dir = base / "bin"
        bin_dir.mkdir()
        for name, body in STUBS.items():
            stub = bin_dir / name
            stub.write_text("#!/usr/bin/env bash\n" + body + "\n")
            stub.chmod(0o755)
        self.calls = base / "calls.log"
        self.calls.touch()
        git = ["git", "-C", str(self.repo)]
        subprocess.run([*git, "init", "-q"], check=True)
        subprocess.run([*git, "add", "-A"], check=True)
        subprocess.run([*git, "-c", "user.name=t", "-c", "user.email=t@e", "commit", "-qm", "init"], check=True)
        self.env = {**os.environ, "PATH": f"{bin_dir}{os.pathsep}{os.environ['PATH']}", "CALLS": str(self.calls),
                    "FIXTURE_LICENSE": str(self.repo / "LICENSE"), "TEAM_ID": "TEAMID1234", "NOTARY_PROFILE": "profile", "OUT": str(base / "out"),
                    "RELEASE_TEST_COMPLIANCE_TOOLS": str(REPO / "compliance/tools"),
                    "MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY": "BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwc="}
        self.out = base / "out"

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def run_script(self, *args: str, **env: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(["bash", str(self.repo / "release/macos/sign-notarize-dmg.sh"), *args],
                              env={**self.env, **env}, capture_output=True, text=True, timeout=60)

    def summary(self) -> str:
        return (self.out / "evidence/summary.txt").read_text()

    def test_mode_is_required(self) -> None:
        result = self.run_script()
        self.assertEqual(result.returncode, 2)
        self.assertIn("usage:", result.stderr)

    def test_private_build_mask_does_not_lock_the_app_to_the_installer(self) -> None:
        result = subprocess.run(
            ["bash", str(self.repo / "release/macos/sign-notarize-dmg.sh"), "--release-candidate"],
            env=self.env, capture_output=True, text=True, timeout=60, umask=0o077,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        programs = json.loads((self.repo / "compliance/inventory.json").read_bytes())["artifact"]["macho_files"]
        for parent in [self.out, self.out / "dmg-stage"]:
            app = parent / "MostlyText.app"
            for path in [app, *app.rglob("*")]:
                if path.is_symlink():
                    with self.subTest(copy=parent.name, link=path.name):
                        self.assertEqual(stat.S_IMODE(path.lstat().st_mode) & 0o555, 0o555)
                    continue
                relative = path.relative_to(app).as_posix()
                expected = 0o755 if path.is_dir() or relative in programs else 0o644
                self.assertEqual(stat.S_IMODE(path.stat().st_mode), expected, str(path))
            framework = app / "Contents/Frameworks/Sparkle.framework"
            self.assertEqual(os.readlink(framework / "Sparkle"), "Versions/Current/Sparkle")
            self.assertEqual(os.readlink(framework / "Versions/Current"), "B")
        shortcut = self.out / "dmg-stage/Applications"
        self.assertEqual(os.readlink(shortcut), "/Applications")
        self.assertEqual(stat.S_IMODE(shortcut.lstat().st_mode) & 0o555, 0o555)
        for path in [self.out, self.out / "evidence", self.out / "evidence/summary.txt"]:
            self.assertEqual(path.stat().st_mode & 0o077, 0, str(path))

    def test_packaging_never_changes_a_linked_private_file(self) -> None:
        app = self.out / "MostlyText.app"
        app.mkdir(parents=True)
        outside = self.out / "private"
        outside.write_text("private evidence")
        outside.chmod(0o600)
        member = app / "resource"
        for link in (os.symlink, os.link):
            with self.subTest(link=link.__name__):
                link(outside, member)
                result = subprocess.run(
                    [sys.executable, "-B", str(SCRIPT.with_name("stage_app.py")), "permissions", str(app)],
                    capture_output=True, text=True, timeout=20,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("staged app", result.stderr)
                self.assertEqual(stat.S_IMODE(outside.stat().st_mode), 0o600)
                member.unlink()

        # A link can resolve inside the app but share its own inode with
        # another directory. Updating its mode would change the other copy.
        (app / "data").write_text("public")
        member.symlink_to("data")
        other = self.out / "other-link"
        os.link(member, other, follow_symlinks=False)
        self.assertTrue(os.path.samestat(member.lstat(), other.lstat()))
        original = other.lstat().st_mode
        for phase in ("check", "permissions"):
            with self.subTest(phase=phase):
                result = subprocess.run(
                    [sys.executable, "-B", str(SCRIPT.with_name("stage_app.py")), phase, str(app)],
                    capture_output=True, text=True, timeout=20,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("unshared staged app link", result.stderr)
                self.assertEqual(other.lstat().st_mode, original)

    def test_explicit_candidate_version_names_the_signed_package(self) -> None:
        result = self.run_script("--closed-beta", MOSTLYTEXT_RELEASE_VERSION="1.2.3", MOSTLYTEXT_BUILD_NUMBER="43")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertTrue((self.out / "MostlyText-1.2.3-43-closed-beta.dmg").is_file())
        self.assertIn("version: 1.2.3 (43)", self.summary())

    def test_invalid_build_number_stops_before_building(self) -> None:
        result = self.run_script("--closed-beta", MOSTLYTEXT_BUILD_NUMBER="0")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("positive integer build number", result.stdout)
        self.assertFalse((self.out / "DerivedData").exists())

    def test_overflowing_version_numbers_stop_before_building(self) -> None:
        for settings in (
            {"MOSTLYTEXT_RELEASE_VERSION": "9" * 64 + ".1.2"},
            {"MOSTLYTEXT_BUILD_NUMBER": "9223372036854775808"},
        ):
            with self.subTest(settings=settings):
                result = self.run_script("--closed-beta", **settings)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("18 digits", result.stdout)
                self.assertFalse((self.out / "DerivedData").exists())

    def test_mismatched_quick_look_version_stops_before_notarization(self) -> None:
        result = self.run_script("--closed-beta", STAGED_PROVIDER_BUILD="6")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Quick Look extension version differs", result.stdout)
        self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_preflight_builds_signs_and_submits_nothing(self) -> None:
        result = self.run_script("--preflight-only")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertFalse((self.out / "DerivedData").exists())
        self.assertNotIn("notarytool submit", self.calls.read_text())
        self.assertNotIn("codesign ", self.calls.read_text())

    def test_release_candidate_refuses_a_missing_update_key_before_build(self) -> None:
        result = self.run_script("--release-candidate", MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY="")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("valid 32-byte base64 Sparkle public update key", result.stdout)
        self.assertFalse((self.out / "DerivedData").exists())

    def test_closed_beta_clears_production_update_values_and_labels_the_dmg(self) -> None:
        result = self.run_script("--closed-beta")
        self.assertEqual(result.returncode, 0, result.stdout)
        info = self.out / "MostlyText.app/Contents"
        self.assertEqual((info / "Info.channel").read_text(), "closed-beta")
        self.assertEqual((info / "Info.feed").read_text(), "")
        self.assertEqual((info / "Info.key").read_text(), "")
        self.assertTrue((self.out / "MostlyText-0.1.0-7-closed-beta.dmg").is_file())
        self.assertIn("licence gate: passed", self.summary())

    def test_sparkle_helpers_and_enclosing_bundles_are_signed_inside_out(self) -> None:
        result = self.run_script("--closed-beta")
        self.assertEqual(result.returncode, 0, result.stdout)
        calls = self.calls.read_text().splitlines()
        submitted_app = next(index for index, call in enumerate(calls) if call.startswith("xcrun notarytool submit"))
        signs = [line for line in calls[:submitted_app] if line.startswith("codesign --force")]
        sparkle = self.out / "MostlyText.app/Contents/Frameworks/Sparkle.framework"
        paths = [sparkle / "Versions/B" / name for name in (
            "Autoupdate", "Updater.app", "XPCServices/Downloader.xpc", "XPCServices/Installer.xpc",
        )]
        paths.extend((sparkle, self.out / "MostlyText.app"))
        self.assertEqual(len(signs), len(paths))
        for call, path in zip(signs, paths, strict=True):
            self.assertTrue(call.endswith(f" {path}"), call)
            self.assertIn("--timestamp --options runtime", call)
            metadata = "identifier" if path == sparkle else "identifier,entitlements"
            self.assertIn(f"--preserve-metadata={metadata} ", call)
            self.assertNotIn("--deep", call)

    def test_missing_or_failed_sparkle_helper_prevents_notarisation(self) -> None:
        for env_name in ("MISSING_SPARKLE_INSTALLER", "FAIL_SPARKLE_SIGNING"):
            with self.subTest(env_name=env_name):
                self.reset_release_evidence()
                result = self.run_script("--closed-beta", **{env_name: "1"})
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertNotIn("notarytool submit", self.calls.read_text())
                self.assertFalse(list(self.out.glob("*.dmg")))

    def test_escape_from_staged_sparkle_cannot_reach_codesign(self) -> None:
        result = self.run_script("--closed-beta", ESCAPING_SPARKLE_VERSIONS="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Unsafe staged app link before signing", result.stdout)
        self.assertNotIn("codesign --force", self.calls.read_text())
        self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_distribution_rejects_debug_entitlement_in_one_cli_slice(self) -> None:
        result = self.run_script("--closed-beta", DEBUG_ENTITLEMENT="1")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("mostlytext-cli (x86_64)", result.stdout)
        self.assertIn("com.apple.security.get-task-allow", result.stdout)
        self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_candidate_refuses_staged_metadata_from_the_wrong_channel(self) -> None:
        for mode, settings, message in (
            ("--closed-beta", {"UNREADABLE_FEED": "1"}, "staged appcast URL setting could not be read"),
            ("--closed-beta", {"STAGED_CHANNEL": "production"}, "staged app distribution channel"),
            ("--closed-beta", {"STAGED_FEED": "https://mostlytext.app/appcast.xml"}, "staged appcast URL"),
            ("--closed-beta", {"STAGED_KEY": "stale public key"}, "staged Sparkle public key"),
            ("--release-candidate", {"STAGED_CHANNEL": "closed-beta"}, "staged app distribution channel"),
            ("--release-candidate", {"STAGED_FEED": ""}, "staged appcast URL"),
            ("--release-candidate", {"STAGED_DEFAULTS_DOMAIN": "app.mostlytext.MostlyText"},
             "staged Sparkle preferences domain"),
            ("--release-candidate", {"STAGED_DEFAULTS_DOMAIN": ""}, "staged Sparkle preferences domain"),
        ):
            with self.subTest(mode=mode, settings=settings):
                self.reset_release_evidence()
                result = self.run_script(mode, **settings)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stdout)
                self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_closed_beta_enforces_the_strict_candidate_gates(self) -> None:
        for settings, message in (
            ({"COMPLIANCE_FAILS": "1"}, "STOP: licence gate"),
            ({"NOTARY_LOG_FAILS": "1"}, "STOP: the notarisation log for app"),
        ):
            with self.subTest(settings=settings):
                self.reset_release_evidence()
                result = self.run_script("--closed-beta", **settings)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stdout)
                if "COMPLIANCE_FAILS" in settings:
                    self.assertNotIn("notarytool submit", self.calls.read_text())
                self.assertFalse(list(self.out.glob("*.dmg")))

    def test_release_builds_use_and_preserve_the_committed_xcode_package_lock(self) -> None:
        result = self.run_script("--release-candidate")
        self.assertEqual(result.returncode, 0, result.stdout)
        source = self.repo / "MacDown2/Packages/MacDownKit/Package.resolved"
        workspace = (self.repo / "MacDown2/MacDown2.xcodeproj/project.xcworkspace/"
                     "xcshareddata/swiftpm/Package.resolved")
        self.assertEqual(workspace.read_text(), source.read_text())
        builds = [line for line in self.calls.read_text().splitlines() if line.startswith("xcodebuild ")]
        self.assertEqual(len(builds), 2)
        schemes = [build.split("-scheme ", 1)[1].split()[0] for build in builds]
        self.assertEqual(set(schemes), {"MacDown2", "MostlyTextCLI"})
        self.assertEqual(len({scheme.casefold() for scheme in schemes}), 2)
        self.assertTrue(all("-onlyUsePackageVersionsFromResolvedFile" in build for build in builds))
        self.assertTrue(all("CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO" in build for build in builds))
        self.assertTrue(all("ENABLE_HARDENED_RUNTIME=YES" in build for build in builds))
        self.assertTrue(all("ENABLE_TESTABILITY=NO" in build for build in builds))
        self.assertTrue(all("DEBUG_INFORMATION_FORMAT=dwarf-with-dsym" in build for build in builds))
        self.assertTrue((self.out / "MostlyText.app/Contents/MacOS/mostlytext-cli").is_file())
        self.assertTrue((self.out / "MostlyText-app.zip").is_file())
        self.assertFalse((self.out / "mostlytext.zip").exists())
        self.assertIn("public app: MostlyText.app", self.summary())
        calls = self.calls.read_text()
        self.assertIn("ditto ", calls)
        self.assertIn("MostlyText-app.zip", calls)

    def test_existing_public_app_is_preserved_and_blocks_reused_output(self) -> None:
        app = self.out / "MostlyText.app"
        app.mkdir(parents=True)
        sentinel = app / "user-file"
        sentinel.write_text("preserve me")
        result = self.run_script("--dry-run")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("public app already exists", result.stdout)
        self.assertEqual(sentinel.read_text(), "preserve me")
        self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_staged_public_app_rejects_old_display_name_before_notarisation(self) -> None:
        result = self.run_script("--release-candidate", WRONG_APP_NAME="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("staged public app CFBundleName is not MostlyText", result.stdout)
        self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_release_build_stops_before_notarisation_when_xcode_rewrites_the_lock(self) -> None:
        result = self.run_script("--release-candidate", XCODE_REWRITES_LOCK="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Package.resolved changed during the Release builds", result.stdout)
        self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_release_build_stops_when_xcode_rewrites_source_and_workspace_locks(self) -> None:
        result = self.run_script("--release-candidate", XCODE_REWRITES_SOURCE_AND_WORKSPACE_LOCK="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("source Package.resolved changed during the Release builds", result.stdout)
        self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_altered_initial_source_lock_is_unverified_for_dry_run_and_fatal_for_release_candidate(self) -> None:
        source = self.repo / "MacDown2/Packages/MacDownKit/Package.resolved"
        source.write_text("altered before release\n")
        dry_run = self.run_script("--dry-run")
        self.assertEqual(dry_run.returncode, 0, dry_run.stdout)
        self.assertIn("UNVERIFIED (dry run): the source Package.resolved differs", self.summary())
        self.assertEqual(
            (self.repo / "MacDown2/MacDown2.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved").read_text(),
            source.read_text(),
        )
        shutil.rmtree(self.out, ignore_errors=True)
        shutil.rmtree(self.repo / "MacDown2/MacDown2.xcodeproj", ignore_errors=True)
        release_candidate = self.run_script("--release-candidate")
        self.assertNotEqual(release_candidate.returncode, 0)
        self.assertIn("source Package.resolved differs from the committed lock", release_candidate.stdout)
        self.assertFalse((self.repo / "MacDown2/MacDown2.xcodeproj").exists())

    def test_release_build_stops_before_xcodegen_when_committed_lock_is_missing(self) -> None:
        (self.repo / "MacDown2/Packages/MacDownKit/Package.resolved").unlink()
        result = self.run_script("--dry-run")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("committed MacDownKit Package.resolved lock file is missing", result.stdout)
        self.assertFalse((self.repo / "MacDown2/MacDown2.xcodeproj").exists())

    def test_binary_inventory_handles_a_trailing_output_separator(self) -> None:
        result = self.run_script("--release-candidate", OUT=str(self.out) + "/")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("mach-o binaries checked: 11", self.summary())
        self.assertIn("mach-o architecture slices checked: 22", self.summary())

    def test_private_d2_framework_is_required_and_checked_before_submission(self) -> None:
        for setting in ({"WRONG_ID": "d2"}, {"STAGED_D2_BUILD": "6"}, {"D2_MISSING_ALIAS": "1"},
                        {"D2_INVALID_SEAL": "1"}, {"D2_SIGNED_ID": "com.example.Wrong"}, {"D2_TEAM": "OTHER12345"},
                        {"D2_ENTITLEMENT": "1"}, {"FIXTURE_ARCHS": "arm64"}, {"D2_PARTIAL_UUID": "1"},
                        {"MISSING_DSYM": "MostlyTextQuickLookD2.framework.dSYM"}, {"STALE_DSYM": "MostlyTextQuickLookD2"}):
            with self.subTest(setting=setting):
                self.reset_release_evidence()
                result = self.run_script("--closed-beta", **setting)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_candidate_requires_complete_scanning_and_per_binary_checks(self) -> None:
        for setting in ({"FIND_FAILURE": "partial"}, {"FIND_FAILURE": "empty"}, {"FILE_FAILURE": "error"},
                        {"FILE_FAILURE": "skipped"}, {"FIXTURE_ARCHS": "  "}, {"FIXTURE_ARCHS": "arm64 arm64"}):
            with self.subTest(setting=setting):
                self.reset_release_evidence()
                result = self.run_script("--release-candidate", **setting)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_wrong_identity_or_packaged_licence_stops_before_submission(self) -> None:
        for setting in ({"WRONG_ID": "app"}, {"WRONG_ID": "provider"}, {"WRONG_ID": "worker"},
                        {"WRONG_PACKAGED_LICENSE": "yes"}):
            with self.subTest(setting=setting):
                self.reset_release_evidence()
                result = self.run_script("--closed-beta", **setting)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_licence_change_after_submission_stops_before_packaging(self) -> None:
        result = self.run_script("--release-candidate", CHANGE_LICENSE_DURING_NOTARY="yes")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("licence", result.stdout)
        self.assertNotIn("hdiutil create", self.calls.read_text())
        self.assertEqual(self.calls.read_text().count("notarytool submit"), 1)

    def test_stale_log_file_is_never_reused_or_overwritten(self) -> None:
        log = self.out / "evidence/notary-app-log.json"
        log.parent.mkdir(parents=True)
        log.write_text("historical")
        result = self.run_script("--release-candidate")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(log.read_text(), "historical")
        self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_success_exit_needs_a_matching_submission_log(self) -> None:
        valid = {"jobId": "sub-1", "status": "Accepted", "statusCode": 0,
                 "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"}
        invalid = [json.dumps({**valid, key: value}) for key, value in (
            ("jobId", "other"), ("status", "Invalid"), ("statusCode", False), ("sha256", "a" * 64))]
        invalid.extend(["", "not JSON", "{}", '{"status":"Invalid",' + json.dumps(valid)[1:]])
        for variant in [{"NO_LOG_FILE": "yes"}, *[{"FIXTURE_LOG": text} for text in invalid]]:
            with self.subTest(variant=variant):
                self.reset_release_evidence()
                result = self.run_script("--release-candidate", **variant)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("the notarisation log for app", result.stdout)
                self.assertNotIn("notarisation log app: captured", self.summary())
                self.assertNotIn("stapler staple", self.calls.read_text())
        self.reset_release_evidence()
        result = self.run_script("--closed-beta", NOTARY_FAIL_STAGE="dmg", NO_LOG_FILE="yes")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("the notarisation log for dmg", result.stdout)
        self.assertFalse((self.out / "evidence/SHA256SUMS").exists())
        self.reset_release_evidence()
        result = self.run_script("--dry-run", FIXTURE_LOG="{}")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("UNVERIFIED (dry run): the notarisation log for app", self.summary())

    def test_dry_run_records_failed_licence_gate_and_log_as_unverified_and_continues(self) -> None:
        result = self.run_script("--dry-run", COMPLIANCE_FAILS="1", NOTARY_LOG_FAILS="1")
        self.assertEqual(result.returncode, 0, result.stdout)
        summary = self.summary()
        self.assertIn("UNVERIFIED (dry run): licence gate", summary)
        self.assertIn("notarisation log app: NOT captured", summary)
        self.assertIn("UNVERIFIED (dry run): the notarisation log for app", summary)
        self.assertTrue((self.out / "MostlyText-0.1.0-7-dryrun.dmg").exists())

    def test_release_candidate_stops_on_licence_gate_before_contacting_apple(self) -> None:
        result = self.run_script("--release-candidate", COMPLIANCE_FAILS="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("STOP: licence gate", result.stdout)
        self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_release_candidate_stops_when_notarisation_log_is_missing(self) -> None:
        result = self.run_script("--release-candidate", NOTARY_LOG_FAILS="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("STOP: the notarisation log for app", result.stdout)

    def test_rejected_notarisation_stops_every_mode_and_keeps_the_log(self) -> None:
        for mode in ("--dry-run", "--release-candidate"):
            with self.subTest(mode=mode):
                shutil.rmtree(self.out, ignore_errors=True)
                result = self.run_script(mode, NOTARY_STATUS="Invalid")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("returned 'Invalid'", result.stdout)
                self.assertTrue((self.out / "evidence/notary-app-log.json").exists())

    def reset_release_evidence(self) -> None:
        shutil.rmtree(self.out, ignore_errors=True)
        self.calls.write_text("")

    def test_nonzero_rejected_submit_preserves_response_diagnostic_and_log_at_every_phase(self) -> None:
        for mode in ("--dry-run", "--release-candidate"):
            for number, phase in enumerate(("app", "dmg"), 1):
                with self.subTest(mode=mode, phase=phase):
                    self.reset_release_evidence()
                    result = self.run_script(mode, NOTARY_FAIL_STAGE=phase, NOTARY_STATUS="Invalid",
                                             NOTARY_SUBMIT_EXIT="65", NOTARY_DIAGNOSTIC="fixture rejected")
                    evidence = self.out / "evidence"
                    self.assertNotEqual(result.returncode, 0)
                    self.assertTrue((evidence / f"notary-{phase}-submit.json").is_file())
                    self.assertIn('"Invalid"', (evidence / f"notary-{phase}-submit.json").read_text())
                    self.assertEqual((evidence / f"notary-{phase}-submit.stderr").read_text(), "fixture rejected")
                    self.assertEqual((evidence / f"notary-{phase}-submit.exitcode").read_text(), "65\n")
                    self.assertTrue((evidence / f"notary-{phase}-log.json").is_file())
                    self.assertEqual(self.calls.read_text().count("notarytool submit"), number)
                    self.assertFalse((evidence / "SHA256SUMS").exists())
                    self.assertNotIn("Done (", result.stdout)

    def test_nonzero_submit_cannot_pass_even_when_the_response_claims_accepted(self) -> None:
        for mode in ("--dry-run", "--release-candidate"):
            for phase in ("app", "dmg"):
                with self.subTest(mode=mode, phase=phase):
                    self.reset_release_evidence()
                    result = self.run_script(mode, NOTARY_FAIL_STAGE=phase, NOTARY_SUBMIT_EXIT="72")
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("submission command failed", result.stdout)
                    self.assertTrue((self.out / f"evidence/notary-{phase}-log.json").is_file())
                    self.assertNotIn("Done (", result.stdout)

    def test_transport_and_non_json_failures_keep_raw_evidence_without_guessing_an_id(self) -> None:
        for mode in ("--dry-run", "--release-candidate"):
            for response in ("", "not-json"):
                with self.subTest(mode=mode, response=response):
                    self.reset_release_evidence()
                    result = self.run_script(mode, NOTARY_RESPONSE=response, NOTARY_SUBMIT_EXIT="69",
                                             NOTARY_DIAGNOSTIC="fixture transport failure")
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("invalid notarisation response", result.stdout)
                    evidence = self.out / "evidence"
                    self.assertEqual((evidence / "notary-app-submit.json").read_text(), response)
                    self.assertEqual((evidence / "notary-app-submit.stderr").read_text(), "fixture transport failure")
                    self.assertEqual((evidence / "notary-app-submit.exitcode").read_text(), "69\n")
                    self.assertTrue((evidence / "notary-app-response.stderr").read_text())
                    self.assertNotIn("notarytool log", self.calls.read_text())

    def test_malformed_response_fields_duplicate_keys_and_unsafe_ids_stop_before_log_request(self) -> None:
        responses = ['{}', '[]', '{"id": 1, "status": "Accepted"}',
                     '{"id": "sub-1", "status": true}', '{"id": "--help", "status": "Accepted"}',
                     '{"id": "sub-1", "id": "sub-2", "status": "Accepted"}',
                     '{"id": "sub-1", "status": "Invalid", "status": "Accepted"}',
                     '{"id": "sub-1", "status": "Accepted", "value": NaN}',
                     '{"id": "sub-1", "status": "Accepted", "value": 1e999}',
                     '{"id": "", "status": "Accepted"}',
                     '{"id": "sub-1", "status": "Accepted\\nforged"}']
        for response in responses:
            with self.subTest(response=response):
                self.reset_release_evidence()
                result = self.run_script("--release-candidate", NOTARY_RESPONSE=response)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("invalid notarisation response", result.stdout)
                self.assertNotIn("notarytool log", self.calls.read_text())
                self.assertEqual((self.out / "evidence/notary-app-submit.json").read_text(), response)

    def test_nonzero_submit_and_log_failure_remain_fatal_in_dry_run(self) -> None:
        result = self.run_script("--dry-run", NOTARY_STATUS="Invalid", NOTARY_SUBMIT_EXIT="65", NOTARY_LOG_FAILS="1")
        self.assertNotEqual(result.returncode, 0)
        evidence = self.out / "evidence"
        self.assertEqual((evidence / "notary-app-submit.exitcode").read_text(), "65\n")
        self.assertEqual((evidence / "notary-app-log.exitcode").read_text(), "1\n")
        self.assertIn("fixture log diagnostic", (evidence / "notary-app-log.stderr").read_text())
        self.assertNotIn("Done (", result.stdout)

    def test_success_records_submission_and_log_stream_status_for_both_distribution_phases(self) -> None:
        result = self.run_script("--release-candidate")
        self.assertEqual(result.returncode, 0, result.stdout)
        for phase in ("app", "dmg"):
            for command in ("submit", "log"):
                self.assertEqual((self.out / f"evidence/notary-{phase}-{command}.exitcode").read_text(), "0\n")
                self.assertEqual((self.out / f"evidence/notary-{phase}-{command}.stderr").read_text(), "")

    def test_valid_response_metadata_is_preserved_without_narrowing_the_protocol(self) -> None:
        response = '{"id":"sub-1","status":"Accepted","message":"done","info":{"n":1}}'
        result = self.run_script("--release-candidate", NOTARY_RESPONSE=response)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual((self.out / "evidence/notary-app-submit.json").read_text(), response)

    def test_release_candidate_requires_a_clean_tree(self) -> None:
        (self.repo / "untracked.txt").write_text("dirty\n")
        result = self.run_script("--release-candidate")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("clean working tree", result.stdout)

    def test_release_candidate_passes_when_every_gate_passes(self) -> None:
        result = self.run_script("--release-candidate")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("licence gate: passed", self.summary())
        self.assertNotIn("UNVERIFIED", self.summary())
        self.assertTrue((self.out / "MostlyText-0.1.0-7.dmg").exists())
        sums = (self.out / "evidence/SHA256SUMS").read_text()
        self.assertNotIn("mostlytext.zip", sums.split("# not distributed")[0])
        self.assertIn("MostlyText-0.1.0-7.dmg", sums.split("# not distributed")[0])
        private = sums.split("# not distributed")[1]
        self.assertIn("MostlyText.app/Contents/Info.plist", private)
        self.assertIn("evidence/summary.txt", private)
        self.assertIn("syspolicy_check distribution ", self.calls.read_text())

    def test_matching_debug_symbols_are_kept_but_not_distributed(self) -> None:
        result = self.run_script("--release-candidate")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("debug symbols: kept, UUIDs match (not distributed)", self.summary())
        uuids = (self.out / "evidence/dsym-uuids.txt").read_text().splitlines()
        self.assertEqual(len(uuids), 6)
        self.assertTrue(all(line.startswith("match ") for line in uuids), uuids)
        self.assertTrue(any(line.startswith("match    MostlyTextQuickLookD2.framework.dSYM ")
                            and "/Versions/A/MostlyTextQuickLookD2:" in line for line in uuids), uuids)
        for name in ("MacDown2.app.dSYM", "MostlyTextQuickLook.appex.dSYM",
                     "MostlyTextQuickLookWorker.xpc.dSYM", "MostlyTextQuickLookD2.framework.dSYM", "mostlytext.dSYM"):
            self.assertTrue((self.out / "dSYMs" / name).is_dir(), name)
        archive = "MostlyText-0.1.0-7-dSYMs.zip"
        self.assertTrue((self.out / archive).is_file())
        sums = (self.out / "evidence/SHA256SUMS").read_text()
        self.assertNotIn(archive, sums.split("# not distributed")[0])
        self.assertIn(archive, sums.split("# not distributed")[1])
        staged = [path.name for path in (self.out / "dmg-stage").iterdir()]
        self.assertEqual(sorted(staged), ["Applications", "LICENSE.txt", "MostlyText.app"])

    def test_other_debug_symbols_from_the_build_are_kept_too(self) -> None:
        result = self.run_script("--release-candidate", EXTRA_DSYM="MacDownKitCore.framework.dSYM")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertTrue((self.out / "dSYMs/MacDownKitCore.framework.dSYM").is_dir())
        self.assertIn("kept     MacDownKitCore.framework.dSYM (not matched to a shipped binary)",
                      (self.out / "evidence/dsym-uuids.txt").read_text())

    def test_missing_or_stale_debug_symbols_are_unverified_for_dry_run_and_fatal_for_candidates(self) -> None:
        cases = {
            "MISSING_DSYM": ("MostlyTextQuickLook.appex.dSYM", "missing  MostlyTextQuickLook.appex.dSYM for "),
            "STALE_DSYM": ("mostlytext", "MISMATCH mostlytext.dSYM "),
            # Only the copy embedded in the app differs from the CLI build product.
            "STALE_EXEC": ("mostlytext-cli", "MISMATCH mostlytext.dSYM MostlyText.app/Contents/MacOS/mostlytext-cli"),
        }
        for variable, (value, line) in cases.items():
            with self.subTest(variable=variable):
                shutil.rmtree(self.out, ignore_errors=True)
                self.calls.write_text("")
                dry_run = self.run_script("--dry-run", **{variable: value})
                self.assertEqual(dry_run.returncode, 0, dry_run.stdout)
                self.assertIn("UNVERIFIED (dry run): debug symbols are missing or don't match", self.summary())
                self.assertIn(line, (self.out / "evidence/dsym-uuids.txt").read_text())
                self.assertTrue((self.out / "MostlyText-0.1.0-7-dryrun-dSYMs.zip").is_file())
                for mode in ("--release-candidate", "--closed-beta"):
                    shutil.rmtree(self.out, ignore_errors=True)
                    self.calls.write_text("")
                    result = self.run_script(mode, **{variable: value})
                    self.assertNotEqual(result.returncode, 0, result.stdout)
                    self.assertIn("STOP: debug symbols are missing or don't match", result.stdout)
                    self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_closed_beta_dmg_stages_the_canonical_mit_licence(self) -> None:
        previous_umask = os.umask(0o077)
        try:
            result = self.run_script("--closed-beta")
        finally:
            os.umask(previous_umask)
        self.assertEqual(result.returncode, 0, result.stdout)
        licence = self.out / "dmg-stage/LICENSE.txt"
        self.assertTrue(licence.is_file())
        self.assertEqual(stat.S_IMODE(licence.stat().st_mode), 0o644)
        self.assertIn("hdiutil create includes LICENSE.txt", self.calls.read_text())
        self.assertEqual(licence.read_bytes(), (REPO / "LICENSE").read_bytes())
        self.assertIn("MIT License", licence.read_text())
        self.assertIn("MacDown", licence.read_text())

    def test_missing_or_nonexecutable_embedded_cli_stops_before_notarisation(self) -> None:
        for failure in ("MISSING_EMBEDDED_CLI", "NONEXECUTABLE_EMBEDDED_CLI"):
            with self.subTest(failure=failure):
                shutil.rmtree(self.out, ignore_errors=True)
                result = self.run_script("--release-candidate", **{failure: "1"})
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("embedded executable CLI not produced", result.stdout)
                self.assertNotIn("notarytool submit", self.calls.read_text())

    def test_public_and_embedded_cli_names_are_recorded_and_packaged(self) -> None:
        result = self.run_script("--release-candidate")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertFalse((self.out / "mostlytext.zip").exists())
        products = self.out / "DerivedData/Build/Products/Release"
        self.assertTrue((products / "mostlytext").is_file())
        self.assertTrue(os.access(products / "mostlytext", os.X_OK))
        self.assertFalse((products / "macdown2").exists())
        self.assertIn("public CLI: mostlytext (scheme MostlyTextCLI)", self.summary())
        self.assertIn("embedded CLI: Contents/MacOS/mostlytext-cli", self.summary())
        self.assertIn("Contents/MacOS/mostlytext-cli", (self.out / "evidence/SHA256SUMS").read_text())

    def test_cli_is_distributed_only_with_its_containing_application(self) -> None:
        result = self.run_script("--release-candidate")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertFalse((self.out / "mostlytext.zip").exists())
        sums = (self.out / "evidence/SHA256SUMS").read_text()
        public = sums.split("# not distributed")[0]
        self.assertIn("MostlyText-0.1.0-7.dmg", public)
        self.assertNotIn("mostlytext", public)
        self.assertIn("Contents/MacOS/mostlytext-cli", sums.split("# not distributed")[1])
        self.assertIn("CLI installation: embedded app helper or explicit user-created symlink", self.summary())
        self.assertEqual(self.calls.read_text().count("notarytool submit"), 2)

    def test_obsolete_standalone_cli_zip_is_preserved_and_refused(self) -> None:
        self.out.mkdir(parents=True)
        artifact = self.out / "mostlytext.zip"
        original = b"previous distribution must be preserved"
        artifact.write_bytes(original)
        result = self.run_script("--release-candidate")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("standalone CLI ZIP", result.stdout)
        self.assertEqual(artifact.read_bytes(), original)
        self.assertNotIn("xcodebuild ", self.calls.read_text())
        self.assertNotIn("notarytool", self.calls.read_text())

    def test_distribution_check_failure_stops_before_final_hashes(self) -> None:
        for mode in ("--dry-run", "--release-candidate"):
            with self.subTest(mode=mode):
                shutil.rmtree(self.out, ignore_errors=True)
                result = self.run_script(mode, SYSPOLICY_STATUS="70")
                self.assertEqual(result.returncode, 70, result.stdout + result.stderr)
                self.assertIn("syspolicy_check distribution ", self.calls.read_text())
                self.assertFalse((self.out / "evidence/SHA256SUMS").exists())
                self.assertNotIn("Done (", result.stdout)


if __name__ == "__main__":
    unittest.main()
