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

Then do the N to N+1 update test from the clean-install plan before
announcing the release. A signature mistake shows up there as an update the
installed app refuses.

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
