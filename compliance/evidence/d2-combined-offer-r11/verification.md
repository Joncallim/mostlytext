# D2 revision 11 local source verification

On 20 December 2026 two independent invocations of the assembler produced
identical archives and reports. The macOS replay from the extracted archive
rebuilt both the browser module and the universal Quick Look library.
The rebuilt WebAssembly file and every file in the rebuilt XCFramework
matched the repository byte for byte.

| Item | Bytes or members | SHA-256 |
| --- | ---: | --- |
| Published revision 9 input | 147,546,978 | `ac045a3ec64df0ef3614987857552e05d056bbaa03b004c7b46a6e67289df6a2` |
| Unpublished revision 10 input | 200,116,388 | `54dd7870332f0b8c8981437c25881fae41866a5a062ce9f0e837bc1fe08225b5` |
| Shared D2 preferred source | 5,709,841 | `9c27074e7669e7e85dbcbff6e37f139ee9e9836e7e103e234a86ad415c187c6a` |
| `mostlytext-1.0.0-r11-d2-source.tar.gz` | 200,259,895 | `ec3708b36741036abba0091e96e71192856b2a4d90eafed5287eca27369181b0` |
| Internal `manifest.json` | 483 entries | `6fb0a5d9a225da045c1c613f122f238f3cba3a2a73bc060d3a30980bfde02f61` |

## Reconstruct the archive

The local run used Python 3.15.0 with zlib 1.2.12. Use a clean Go 1.27.5
checkout, the five module proxy downloads and the recompressed Dagre
script from the [browser preparation tool](../../tools/prepare_d2_browser_offer.py).
The pinned Go commit is `f5502b774a978526436e7e00b1ddcdd37467d183`.
Run these commands from the repository root with fresh output paths.

```sh
python3 -I compliance/tools/prepare_d2_browser_offer.py \
  --previous "$R9" --go-tree "$GO_TREE" --module-download "$MODULES" \
  --dagre-br "$DAGRE_BR" --output "$R10"
python3 -I compliance/tools/prepare_d2_combined_offer.py \
  --previous "$R10" --output "$R11"
python3 -m unittest discover -s compliance/tests -p 'test_d2_*offer_r1*.py'
```

All 16 focused tests passed. Controls rejected the wrong predecessor,
stale source locations, invalid native slice layouts, missing or altered
Go inputs and an altered supplemental notice.

An additional inspection using Python's tar reader outside the assembler
checked all 484 unique, sorted regular files. Each path was relative with
no parent traversal. Modes were 0644, owner IDs and times were zero, and
every non-manifest member matched its recorded length and SHA-256. All
462 predecessor files were accounted for. The earlier manifest, README,
two D2 notices and Goja notice remain under `history/revision-10/`.
The three active notices match the repository and use the revision 11
source location. The active source set includes the [BearSSL credit](bearssl.md).

## Replay both renderers

Follow [the packaged instructions](README.txt) with the three original
module ZIPs, official Go 1.27.5 macOS arm64 SDK and a fresh work directory.
The Go proxy for seeding is a local directory. The Go builds disable
remote module fetching. Source coverage checks compared all 1,150 browser
and 1,406 native standard-library selections with the supplied preferred
source, accounting for the recorded SDK edits and generated version file.

The first macOS control using revision 10's Linux script produced the
expected WebAssembly bytes and then failed at its final checksum command.
The macOS utility required an explicit standard-input argument.
The revision 11 script uses `sha256sum -c -`. The portable browser control
passed in a path containing spaces. The combined archive replay then passed
in a separate directory with a fresh SDK copy and module cache.

| Checked file | SHA-256 |
| --- | --- |
| Unchanged browser loader, checked against the predecessor | `d2dcda2735c3e30c340b54b069c9f7c0be13f24d9a61d455763c34e9e659f84b` |
| Rebuilt `d2.wasm` | `bdcdf8ceb9026ca0530fcc958848723e001710f42fbbce846bd4716c8a01974e` |
| Rebuilt `libd2.a` | `bacac41973a6a4d672577bdcf6e3b9bd8d477589470a61bce4ff0ddcac443b94` |
| Intel slice | `b4228410b43ee60f3a621a1647f2a4c804ff24caf27f1a3f14375d0fad4683ae` |
| Apple silicon slice | `9d80fe6f5164da87d0429f62d0c3e868ec43041414450ac6a46a90c4f94427ee` |
| Rebuilt C header | `bcb9db95f6edf84b0fe27426610b2d4d0ac5448d4599611df3d354e7c78f69c1` |

The packaged [native comparison](../d2-native-go-1.27/README.md)
ran against the previous library and this fresh reconstruction. All 35
cases passed for each library on both architectures. Every field except
elapsed time matched the [reference run](../d2-native-go-1.27/render.json),
including raw SVG hashes, decoded font comparisons, exit codes and sizes.
This covered the direct bridge and excluded Finder and worker deadlines.

This receipt sits outside the archive to avoid a circular digest.
It covers local source and renderer checks. Publication approval,
anonymous download verification and signed app checks remain separate.
