# Sparkle update-signing key runbook

MostlyText's updater (Sparkle 2.10.1) trusts an update only if it is signed
with one EdDSA (Ed25519) private key. This runbook says how that key is made,
kept, used, backed up, moved to another Mac, and replaced if it is lost or
leaks. Only the owner holds the private key. Nothing here ever goes into the
repository, CI, an issue, a pull request or a chat.

Sources: Sparkle's own documentation,
[Documentation](https://sparkle-project.org/documentation/) (keys and key
rotation) and [Publishing an update](https://sparkle-project.org/documentation/publishing/),
read on 11 December 2026. Recheck them when Sparkle is upgraded.

## What the key protects

`MacDown2/project.yml` sets, for the app:

- `SUPublicEDKey` from `MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY`: the public half.
- `SURequireSignedFeed: true`: the appcast itself must be signed, not only
  the update archive.
- `SUVerifyUpdateBeforeExtraction: true`: the archive is checked before it is
  unpacked.

With these settings the EdDSA key alone decides what installed copies
accept. Sparkle lets an update change its Developer ID signature as long as
the update is signed with this key, so the Developer ID certificate is not a
second lock. Anyone with the private key and control of the feed (or of
network traffic to it) can ship their own code to every user. Treat it like
the Developer ID private key, or more carefully.

## 1. Make the key (once, on the release Mac)

1. Download the Sparkle 2.10.1 release archive (the version the app ships)
   from the Sparkle project's GitHub releases page and unpack it. The tools
   are in its `bin` folder. Don't use tools from a different Sparkle version.
2. Or, after any Release build, use the copy Xcode already fetched:
   `find build -path '*artifacts*' -name generate_keys -type f`.
3. Run `generate_keys` with no options. It saves the private key in the
   login keychain and prints the public key (base64). If a key already
   exists it prints that key's public half instead of making a new one.
4. Copy the printed public key. It is safe to share.

## 2. Back it up (before the first release)

Sparkle warns that the key is erased if the keychain or the Mac is erased.
Keep two copies: the login keychain and the owner's password manager.

1. In Terminal, run `umask 077`, make a folder that is excluded from Time
   Machine and outside iCloud Drive, `cd` into it, then run
   `generate_keys -x mostlytext-sparkle-private-key`. This writes the private
   key to a file only you can read.
2. Attach that file to a password-manager item named
   "MostlyText Sparkle update key", with the public key and the date in the
   item's notes.
3. Delete the exported file and empty the Bin. If a Time Machine or other
   backup ran while the file existed, delete it from that backup too.
4. Check the backup once: on a second macOS user account or Mac, import it
   (step 5) and confirm `generate_keys` prints the same public key. Then, in
   Keychain Access on that account, delete Sparkle's private-key item (in
   Sparkle 2 it is named "Private key for signing Sparkle updates").

## 3. Put the public key into a build

The release script reads it from the environment:

```sh
MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY='<base64 public key>' \
  release/macos/sign-notarize-dmg.sh --release-candidate
```

A release candidate stops if the variable is missing or isn't a 32-byte
base64 key, and checks that the built app's `SUPublicEDKey` equals it. The
evidence records only its SHA-256 (`Sparkle public key sha256:` in
`summary.txt`). Record the public key itself in the release notes for 1.0 so
a later release can be checked against it. A closed beta has the updater off
and takes no key.

## 4. Sign a release

Use the tools from step 1 on the release Mac, after the DMG is notarised and
stapled, so the signature covers the exact bytes users download.

### First signed update rehearsal

Before publishing anything, check that the installed copy will trust the next
disk image and that the feed describes that exact image. The offline tool
`sparkle_update.py` reads **two trusted release output directories** produced
by `sign-notarize-dmg.sh --release-candidate`. Keep the staged apps, evidence
and stapled DMGs together. Do not substitute a closed beta, a dry run or an
untrusted download for either directory.

Both apps must use the same team and public key, the production channel,
the separate `app.mostlytext.MostlyText.Updates` preferences domain,
`https://mostlytext.app/appcast.xml`, macOS 26.0 and both required signature
flags. Use consecutive build numbers and never move the marketing version
backwards. The tool compares both app plists to the release summaries and
both disk images to the recorded hashes. For each build, the same checksum
file must bind the DMG, release summary and app Info.plist. Keep this
manifest with the trusted build receipts. Older manifests without those
entries cannot establish this link. Its receipt covers the update
signatures and metadata only. Keep the separate Developer ID, notarisation,
mounted-image, compliance and install checks.

**Owner signing step.** On the release Mac, set `PREVIOUS` and `TARGET` to
the two output directories, `SIGN_UPDATE` to the absolute path of
`bin/sign_update` from the locked Sparkle release and `DMG` to the stapled
DMG in `TARGET`. Use a fresh private output directory and the intended
download URL. The two calls to `sign_update` use the owner's Keychain.
The Python tool and its CryptoKit checks use public data only.

```bash
set -euo pipefail
umask 077
stage="$(mktemp -d)"
tool=release/macos/sparkle_update.py
url="https://mostlytext.app/rehearsal/$(basename "$DMG")"
signature="$("$SIGN_UPDATE" -p "$DMG")"
python3 "$tool" "$PREVIOUS" "$TARGET" --url "$url" \
  --archive-signature "$signature" --prepare "$stage/appcast.xml"
"$SIGN_UPDATE" -p "$stage/appcast.xml"
python3 "$tool" "$PREVIOUS" "$TARGET" --url "$url" \
  --verify "$stage/appcast.xml" > "$stage/verified.json"
cat "$stage/verified.json"
```

Preparation refuses to replace an existing feed. It makes a single, unsigned
item with no delta, remote notes or channel override. Only `verified-offline`
means the signatures on both the feed and the enclosed DMG passed against the
previous app's public key. The verifier expects the exact generated item and
the [Sparkle 2.10.1 signing block](https://github.com/sparkle-project/Sparkle/blob/ab7d71291238df6e0492143b120c9b696a35f603/common_cli/Signing.swift#L85-L102).
Keep the receipt and exact feed bytes. Never modify the signed file.

1. Arrange restricted test access to the production feed URL and the example
   `/rehearsal/` download path **before** using them. These commands do not
   create a route, grant access or upload anything. Keep public clients off
   the rehearsal response. Verify the returned feed and image hashes against
   the receipt from the test client.
2. On an isolated macOS 26 desktop, install the earlier app. Start it normally,
   quit and reopen it. On a fresh update domain, expect Sparkle to ask on
   this second launch. Record a choice to decline automatic checks and keep
   the manual update available. Seed preferences, themes, workspace roots
   and bookmarks, tabs, unsaved recovery text and recent documents. Save
   a state inventory and source hashes. Use the app's update command.
   Verify the new build and signature, then compare state, consent and file
   bytes. Quit and relaunch twice. Retain first failures. Rehearse the
   legacy import and development namespace migration separately.
3. Remove rehearsal routing and check public responses again. For the first
   public feed, use the reviewed GitHub Releases asset URL
   `https://github.com/Joncallim/mostlytext/releases/download/<tag>/<DMG name>`
   and repeat the feed steps in a fresh directory against the unchanged DMG.
   A URL change requires a new feed signature and a new check. Never promote
   rehearsal URLs. These commands do not confer publication approval.

The single-item tool is for the first update only. For an existing stable
feed retain its history and follow the general release procedure below.

**Credential-free regression.** Run from the repository root with the locked
Sparkle binary. The native test creates a random key in memory and supplies
it to the official signer through standard input. It checks a synthetic
archive, a signed XML round trip and refusal of incorrect keys and metadata.
It never calls the default Keychain signer.

```bash
SPARKLE_SIGN_UPDATE="$SIGN_UPDATE" python3 -m unittest discover \
  -s compliance/tests -p test_sparkle_update.py -v
```

### General release procedure

- Recommended: `generate_appcast` signs the archive and writes the appcast
  entries. Put the DMG, its release notes and the **current** `appcast.xml`
  in one folder so earlier versions stay in the feed, and pass
  `--download-url-prefix` with the GitHub release's download address, because
  the DMG is served from GitHub Releases while the appcast is served from
  mostlytext.app.
- By hand: `sign_update MostlyText-<version>-<build>.dmg` prints the
  `sparkle:edSignature` and `length` attributes for the appcast's
  `<enclosure>`.
- Because `SURequireSignedFeed` is on, sign the finished appcast too:
  `sign_update appcast.xml`. Release notes linked from the appcast need
  signing the same way unless they are embedded in it.
- Upload the appcast last, after the DMG and release notes are in place.

Complete the signed N to N+1 stateful update rehearsal before public
promotion. After separate approval, verify public asset downloads and
signatures before publishing the stable appcast. Confirm the live update
from a clean install of the preceding build before announcing the release.

## 5. Move to a new Mac

Get the file from the password manager, run
`generate_keys -f mostlytext-sparkle-private-key`, confirm the printed public
key matches the one in the release notes, then delete the file as in step 2.

## 6. If the private key leaks

Anyone holding the old key can sign updates that installed copies accept, so
move users to a new key quickly.

1. Stop publishing. Treat the feed host's credentials as exposed too and
   change them.
2. Make a new key pair and back it up (step 2). `generate_keys` keeps one
   key per keychain account, so use its `--account` option if the version
   has one (check `generate_keys --help`), or export the old key and remove
   it from the keychain first. Keep the old key for now.
3. Build a bridge release whose app carries the **new** public key and a
   **new** `SUFeedURL` (for example `https://mostlytext.app/appcast-2.xml`).
4. Sign the bridge DMG and the **old** appcast with the **old** key, and
   point the old appcast only at the bridge release. Copies that haven't
   updated yet still check the old feed against the old key, so they would
   reject anything signed with the new one.
5. Sign every later update, and the new appcast, with the new key. Tell
   `sign_update` and `generate_appcast` which key to use (`--account` or
   `--ed-key-file`), or they keep using the default one.
6. Leave the old feed in place, pointing at the bridge, for as long as old
   copies may still be in use. Retire the old key once that feed is frozen.
7. Write a short security note in the release notes saying that the signing
   key was replaced.

Keep the Developer ID certificate the same during this: Sparkle lets an
update change the code-signing identity or the EdDSA key, but not both.

## 7. If the private key is lost

Sparkle says a Developer ID-signed app can still be updated after the key is
lost, by key rotation: the update keeps the same Developer ID signature and
carries a new public key. With `SUVerifyUpdateBeforeExtraction` on, that only
works when the update archive is a Developer ID-signed disk image, which is
what the release script produces.

**Not yet verified for MostlyText:** with `SURequireSignedFeed` on, installed
copies also expect the appcast to be signed with the old key. Whether Sparkle
2.10.1 accepts a feed signed with the new key in this case has not been
tested. Until a rehearsal proves it, assume a lost key may leave existing
users without automatic updates, and that they would need to download the
next version by hand. That is why step 2 matters.

## Checklist before the first public release

- [ ] Key made on the release Mac with Sparkle 2.10.1's `generate_keys`.
- [ ] Backup in the password manager, and the restore checked.
- [ ] Public key recorded in the 1.0 release notes.
- [ ] Release candidate built with `MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY`.
- [ ] DMG and appcast signed; release notes signed or embedded.
- [ ] N to N+1 update tested on a clean install.
- [ ] Lost-key behaviour (section 7) rehearsed, or the risk accepted.
