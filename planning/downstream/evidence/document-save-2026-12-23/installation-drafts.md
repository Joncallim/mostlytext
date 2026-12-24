# Choosing the right draft after an interrupted installation

A prior session can identify a file without recording which editing
session produced its draft. For those records, restoring the wrong
version can look like lost text even when both files survived the move.
The installer now carries forward the original ordering, verifies it
before handoff and leaves older drafts in place when the current draft
has a lifetime identifier. It does not resave the original installation.

## Why a normal copy test missed this

The first fixture used FileManager. The real installer creates two
independent private files and writes them through file descriptors.
On the original path the last file written looked newest. In the
production startup test the newer UUID draft sorted before an older
draft with no UUID. Both copied timestamps changed. The restored tab
showed the older text, and the older file disappeared from the working
directory during relocation.

The regression now starts the production migration, opens the resulting
session with an ordinary tab store and compares exact UTF-8 bytes. The
text includes a leading U+FEFF, a combining mark and CRLF. The retained
copy, working draft, original tree, independent inodes and later edits
have separate checks.

## How recovery makes a decision

* New copies inherit their verified source modification time on the
  newly opened descriptor before synchronization. Check seconds and
  nanoseconds on each copy before publishing.
* For a previously published, unfinished migration the recorded plan
  can contain the correct times even if the older installer regenerated
  them. Keep the existing plan format and all content and ownership
  checks. A single draft has no competitor. Where the dates differ
  between multiple records, require a strict order consistent with
  the original, even for older records a later fallback could expose.
* The session can still point into the previous profile after preferences
  and files are complete. Before acknowledging those paths, check
  preserved competing records and the ones still in the working folder.
  An interrupted move can already have removed a working name. The
  recovery store verifies destinations and redirects. Never start this
  migration again after acknowledgement.
* Match direct filenames or a digest followed by a UUID only inside
  the same folder. A nested backup, a stray suffix and older sanitized
  filenames do not participate in the date comparison. Foundation
  can report the actual case of the parent in a directory listing.
  Require exact filename bytes and verify the same parent directory
  when the spelling differs. Never fold a document identifier.
* A managed session entry can refer to a raw URL or the URL used by
  the current document reader. Verify the possible keys, their
  lifetime, the recovery ledger and the exact destination before
  relocating anything. Keep conflicting records available for recovery.

## What failed and what passed

The first attempts below are retained. Tests in successive rows
overlap. All ran on 24 December 2026 UTC in a disposable Apple silicon
guest running macOS 26.6.2 (25G83). They cover the installer and
recovery paths in a Release harness. The installed, signed application
still needs its own upgrade and relaunch checks.

| Case | Initial result | Later result |
|---|---|---|
| Multiple source keys, version-one restoration, interrupted moves | The first relocation checks failed on a managed draft. Two additional lifetime controls failed after the first repair. | All 30 focused tests passed including the older session, independent copy and conflict cases. |
| Production copy order | Two tests reported four problems, including wrong restored text. | All 32 startup, bookmark and migration tests passed. |
| Lowercase parent and earlier copies | The lowercase parent and two safe resumes were blocked. The next run still failed on the lowercase parent. | The safe resumes passed. The alias needed a separate correction below. |
| Unrelated names and the interval after file completion | Two test methods found three false refusals and two missed reversals. | Both reversed orders were rejected and the three independent pairs passed. |
| Physical spelling | Both the direct lookup and the UUID copy failed on an existing lowercase directory. | Both passed, as did the negative control for a lossy name. |

At local integration tree `e5f98dd1b206521b7ff37b143567d4e790642b1b`
the package ran 19 tests in 1.576 s with all passing. The foreground
app harness passed 36 in 4.038 s, including the startup checks with
each folder spelling. The [issue receipt](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-8018521934)
identifies the two logs. The original source changes are in
[0ddf4e30](https://github.com/Joncallim/mostlytext/commit/0ddf4e303c83612f580a1934ffa783c5dcdc8980)
and its ancestors. That local integration included the update channel
changes from [#483](https://github.com/Joncallim/mostlytext/pull/483).

The package used Xcode 26.6, its pinned package graph and the owned
Swift Testing helper with parallel execution disabled. The app harness
compiled the actual startup and session owners into a test entry point.
No owner profile was used. The moved-file control exercises order
admission. Separate relocation tests exercise recovery and republishing
of the session itself. No test here establishes a successful migration
of a real user's profile.

## Folder identity on a case-sensitive volume

A final review found that two distinct directories could be grouped
together by digest. A plan-level test presented the same digest
under two different recorded parents. It failed on
`cf425c20d1cbc94e806d7092da478926825266ab`. The corrected key includes
the exact parent and digest. A locked Release selection of 20 package
tests then passed in 1.609 s on the same guest with the integration
tree `d7914020a85b8f6be2f43dbf1d9c78fa4efa2f36`. This is a test of
the recorded directory names. The guest's own volume was
case-insensitive.

The wider locked Release selection ran AppSettings, FileCore, Workspace,
CommandBridge and CommandLineSupport. The guest passed 947 tests in 146
suites in 85.303 s. It had neither the package source tree nor Xcode.
The two remaining source-only checks used the same test binary on
the build Mac with a temporary home. The compiled FileCore catalog
and scan for incorrect package string lookups both passed in 5.068 s.

The build used `swift build --configuration release --build-tests
--force-resolved-versions -Xswiftc -enable-testing`. Both selections
used the owned SwiftPM helper and `--testing-library swift-testing
--no-parallel`. The two checks selected separately were
`plainTextDisplayNameUsesTheCompiledFileCoreCatalog` and
`noPackageSourceLooksUpALocalisedStringInTheMainBundle`.

## Receipt digests

SHA-256 of the original local logs for the folder control and wider checks

```text
c476b147aca3c260b62efaab7f64e4936bd962c810bbe3fb4c28d01eff3d4ead  postfix84-pair98-case
f7723855e9b9f4863a754e32db17bc54947e70f58fe10d14925f03393ef1cd89  postfix84-safe99-install
2b800fcbdd9ccd11abb309e193cdd98b9288f1cc16c1828416092b9de9ed9966  postfix84-safe99-data
de3315be19926bc090f61b9883b0037288f8bbc6bcd458deda6b6d7ddf947d81  safe99-source.log
```
