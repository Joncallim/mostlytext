MostlyText 1.0.0 D2 corresponding source, revision 11

Use this version for the Go 1.27.5 D2 browser renderer (Preview and Export)
and the Go 1.27.5 universal macOS Quick Look library. Both builds use
preferred-source/mostlytext-d2-browser-source.tar.gz despite its historical
browser label. It contains the modified D2, ELK, Dagre, native module
overrides and font inputs. The Chroma patch is applied during the builds.
The companion notices and software bill of materials are distributed
separately. See the source headers, licences/, notices/NOTICE.txt and
native-source/notices/ for the applicable terms. D2's MPL 2.0 text is at
original-review/licences/D2-LICENSE.txt. MostlyText's MIT text is at
licences/MostlyText--MIT.txt.

The D2 baseline is https://github.com/d2lang/d2 at commit
581c91096b62d644fb5168313142c836b7e68e74. The unchanged browser loader
has its own reconstruction record in
evidence/d2-script-correspondence/browser-lineage.json. The 31 shared
diagram inputs in evidence/d2-script-correspondence/fixtures.json feed
the comparison in evidence/d2-native-go-1.27/compare-native.py. See that
directory's README.md for details and render.json for the recorded runs.

What changed

Revision 11 brings the Quick Look library onto the browser build's D2
source and Go toolchain, including the newer dependency versions,
Lodash 4.18.1 code, Intel IEEE CRC32 fallback and compress/flate change.
The native bridge is in evidence/d2-native-go-1.27/bridge and its recipe
is build/build-d2-native-quicklook-r11.sh. The native archive combines
Apple silicon and Intel builds. Neither compiled renderer is distributed
in this package. The runtime section of manifest.json identifies the
expected results. Its files section lists each other member and digest.

Every selected Go standard-library file is present in the preferred Go
source or under upstream/go1.27.5-generated/ for the dist-generated
zversion.go. The browser input list identifies the upstream SDK files.
The five transformations are recorded in preferred-source/browser-replay.json.
The native selection in evidence/d2-native-go-1.27/stdlib.tsv identifies
the final inputs. The additional BearSSL credit for both targets is
documented in evidence/d2-combined-offer-r11/bearssl.md.

Before going offline

Verify the download against the published SHA256SUMS, then extract the
archive into a new folder. Use Python 3 and an official Go 1.27.5 SDK.
The macOS host used Apple silicon, Xcode 26.6 (17F113), macOS SDK 26.5
and Apple clang 21.0.0 (clang-2100.1.1.101). The Go SDK for macOS was
obtained from this module ZIP:

  https://proxy.golang.org/golang.org/toolchain/@v/v0.0.1-go1.27.5.darwin-arm64.zip
  SHA-256 1d2284c0d7ad8581c9013f112bbcf7d5d920bb1eaaf81c504acc11f0b9d536a0

After extraction, GO_ROOT is the directory above bin/go. Set the files
under bin/ and pkg/tool/ executable if the ZIP tool omitted their modes.
The Linux amd64 toolchain identity is in preferred-source/browser-replay.json.

The preferred sources in preferred-source/go-modules/ exclude unused
fixtures. To satisfy Go's module checksum checks, save the original
upstream ZIPs in a new MODULE_INPUTS directory. The seeder verifies each
ZIP and confirms that removing only the stated fixtures yields the exact
source projection in this archive.

  regexp2.zip
  https://proxy.golang.org/github.com/dlclark/regexp2/@v/v1.11.4.zip
  freetype.zip
  https://proxy.golang.org/github.com/golang/freetype/@v/v0.0.0-20170609003504-e2365dfdc4a0.zip
  pprof.zip
  https://proxy.golang.org/github.com/google/pprof/@v/v0.0.0-20240927180334-d43a67379298.zip

Replay

Run one command from the extracted archive root. Supply absolute paths to
the original compressed archive, the three ZIPs' directory, the official
Go root and a new work directory. Use bash on macOS for both renderers:

  bash build/replay-macos.sh ARCHIVE MODULE_INPUTS GO_ROOT WORK

For only the browser renderer on Linux amd64 or macOS arm64 use:

  sh build/replay-browser.sh ARCHIVE MODULE_INPUTS GO_ROOT WORK

The browser recipe seeds the older unchanged Go dependencies and the
five updated module inputs from preferred-source/go-module-proxy-r10/.
It checks the country-code projection against x/text v0.45.0, applies
the Chroma Liberation Mono patch and installs the five preferred-source
Go files from preferred-source/go1.27.5-mostlytext.tar.gz into a private
SDK copy. The upstream SDK stays unchanged. The Mac recipe then uses
the same cache and modified SDK for the native build. Each command
checks the output against recorded hashes. WORK contains d2.wasm and,
after the Mac command, D2NativeQuickLook.xcframework.

History

The unpublished revision 10 was a browser-only preparation based on
published revision 9. history/revision-10/ preserves its original manifest,
instructions and copies of the earlier notices that named revision 9.
The inherited native-source/bridge, build/build-d2-native-quicklook.sh,
Go 1.24.6 sources and preferred-source/replay.json document earlier
native builds. Historical receipts refer to those exact revisions.
Use the revision 11 commands above for the current builds.
