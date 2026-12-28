# Check which MostlyText build reached the Mac

Use this after the [signing script](sign-notarize-dmg.sh) has produced
a production-channel rehearsal or candidate with the separate Sparkle
preferences domain introduced in [#483](https://github.com/Joncallim/mostlytext/pull/483).
Run it once before handoff, then again for each clean, migrated and
updated installation. A file match is one input to [#4](https://github.com/Joncallim/mostlytext/issues/4)
and [#8](https://github.com/Joncallim/mostlytext/issues/8). It does
not authorize publication.

## Before transfer

Use the reviewed tools on a Mac as a regular user. Keep the generated
`evidence` directory next to the signed DMG and `MostlyText-app.zip`.
Keep the original stapled app there for comparison. A replay of older
records without the original app reports `staged_app_compared: false`.
Keep the original signing, pre-staple log, symbols and Gatekeeper checks.

Set `RECORDS` to an existing private directory outside the checkout.
Set `CHECKOUT` to a clean checkout of the signed source and `IMAGE`
to the final, stapled DMG. Use the independently reviewed full Git
commit, Team ID, SHA-256 of the DMG and SHA-256 of the approved Base64
**public** key text without a trailing newline. Keep the selected values
in the release record. Deriving the expected values from whatever arrived
on the test Mac cannot establish the identity of that installation.

```sh
umask 077
set -C
check_mostlytext_installation() {
    python3 -B release/macos/verify_installation.py \
        --source "$CHECKOUT" --commit "$REVISION" --dmg "$IMAGE" \
        --dmg-sha256 "$IMAGE_SHA256" --team "$TEAM" --key-sha256 "$PUBLIC_KEY_SHA256" "$@"
}
check_mostlytext_installation > "$RECORDS/image-check.json" 2> "$RECORDS/image-check.log"
```

Use a fresh log directory outside the checkout for each attempt. Retain
the command, tool revision, environment, time, exit status, stdout and
stderr including the first failure. A nonzero exit blocks use of the
comparison. Without an installed record, the output says
`"installation": "NOT_RUN"`.

The command reads the existing release record, checks the checksum of
the stapled image before and after a private read-only mount, verifies
signatures and runs strict artifact compliance. It compares Apple’s app
and DMG job records with the signatures of both architectures of every
binary in the inventory. It also checks the DMG's own signature against
the image ticket. The app ZIP is hashed again. The **submitted** image
digest comes from Apple's log. The signer checked that digest before
stapling changed the image. Never use it as the final download hash.

## On the disposable Mac

Install normally, complete the intended journey and quit the app before
collecting each record. Use a different output file for each attempt.
Copy [installed_files.pl](installed_files.pl) from the reviewed revision
and verify its digest. It uses stock Perl modules and reads the app
without following links.

```sh
umask 077
set -C
/usr/bin/perl installed_files.pl /Applications/MostlyText.app > installed.json
```

Save the exit status, hash and raw JSON with the test record. Only use
a successful capture. Retain the observed executable path and CDHash,
the actual macOS launch and policy results, and separate evidence of
user state before and after the update. Keep private paths and documents
out of public receipts.

### Check a shared Applications folder

Finder preserves access modes when it copies an app. A build made with
a private file creation mask can therefore pass signature and content
checks while only the installer can launch it. This happened in
[private build 8](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-8143001042).

The release script checks the staged tree before signing. After signing,
it sets mode `0755` on directories, inventoried executables and the links
inside the app. Other regular files get `0644`. macOS checks the links
themselves when reading a signature. With a private creation mask, a second
user could read all the files but could not verify Sparkle.

The script checks both the staged app and the disk image copy. It rejects
shared files, shared link inodes and links that leave the app. It sets link
permissions without following the target. The Applications shortcut gets its
own creation mask. The surrounding build and evidence stay private.
On failure, preserve the logs and rebuild from a fresh output directory.
Do not change permissions on an installed candidate to qualify it.

After Finder installation and again after a Sparkle update, check from
a different unprivileged identity in the disposable guest. Require access
to the app and every real subdirectory, read access to resources, execute
access to all nine inventoried binaries and no write access. Read every
link with `readlink` and compare each destination against the signed app.
Run `codesign --verify --deep --strict --all-architectures /Applications/MostlyText.app`
as that second user. Retain any failed paths. This is a separate check from
the inventory below.
Keep actual launch and CLI tests in the protected test session.

## Back on the release Mac

Transfer the inventory as data. With the same inputs as before, run

```sh
check_mostlytext_installation --installed "$GUEST_RECORD" \
    > "$RECORDS/installed-check.json" 2> "$RECORDS/installed-check.log"
```

Require exit zero, `"installation": "MATCH"`, the expected build and
the recorded input digest. Compare the inventory digest with the earlier
image check. A mismatch blocks this handoff. Preserve the failed
comparison and locate the first difference before retrying.

The comparison covers the names, sizes and SHA-256 of regular files
and the literal destinations of symbolic links. It normalizes file
names to NFC, rejects collisions and ignores enumeration order. It
does not compare empty directories, permissions, timestamps or extended
attributes. It cannot prove the provenance of an untrusted report or
which process ran. Use trusted, stationary inputs and keep the mounted
image checks, installed launch, live UI, signed update and
[final candidate reruns](../../planning/RELEASE_SEQUENCE.md) distinct.
The command never opens the app or CLI, signs, uploads or publishes.

## Replayed private update on 24 December 2026

The [private update](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-7975223995)
and [installed files](https://github.com/Joncallim/mostlytext/issues/14#issuecomment-7969736740)
provided independent inputs. Both builds report version 1.0.0. They
have the same 609 file and link names but 71 different entries. On
macOS 26.5.1 the verifier read the retained DMGs and application ZIPs
and compared the guest records. The historical staged app copies had
already been removed. The original mounted records and archived
captures were retained.

| Build | Source commit | Final DMG SHA-256 |
|---|---|---|
| 6 | `4445eb894a561c97e5658500286e0d4533651b0a` | `cdc27ada2e5d8a9170445aa2a0b22175e22981d708414049f84fc6357ba60e85` |
| 7 | `07bd69548389510d4cb61b679801eb9dd6de941f` | `3bf0f75a19da2bb4cedf88a8d8b57cee8e6654521063e6b7cba28acbf770fbd2` |

All three inventories matched, including the separate migration
installation. Both images passed strict artifact compliance. All
18 architecture slices in each matched both sets of tickets and
the original mounted records. Running the guest collector against
the read-only images gave the same entries as the independent host
walker. The installed observations themselves came from the earlier
guest runs.

| Installed observation | SHA-256 of sorted file and link inventory |
|---|---|
| 6 clean | `9c173ee5a59cc2ff6ae2fae59a5873efc81ab79dfd621b08dfbba1cbe5c732ee` |
| 7 update and migration | `558d5f5b801f3b9590f952845ef6f8f923ab3dcb59d996b7056f32a6d7eeeef0` |

Swapping the two installation records in either direction failed at
`Contents/_CodeSignature/CodeResources` under `python3 -O`. No report
was accepted for either swap. The first unit run preceded the verifier
and failed import. During review the original comparison rejected
a valid change of case in an Apple job ID and accepted four nonfinite
number inputs. The fixtures passed after matching job IDs consistently
with the signer and rejecting nonfinite values. Keep the original
rehearsal limits, including the separate invalid-theme launch defect.
No new app launch or update occurred in this replay.
