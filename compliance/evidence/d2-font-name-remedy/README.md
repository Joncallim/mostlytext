# D2 default font name replacements

D2's preferred source contains five Adobe-derived TrueType files that differ
from the selected publisher files and still use Adobe's reserved name. The
browser and native builds use replacements for those five files. Glyph,
layout and metric data are preserved. Naming records, the TrueType checksum
adjustment and any invalidated signature are the only tables allowed to change.
Original copyright and OFL metadata remain. Three full-font data URIs and their
Brotli versions follow the renamed TrueType files. The four Adobe publisher
fallback WOFFs remain byte-identical.

The exact eleven changed input files, their predecessor and replacement hashes,
and both renderer digests are recorded in [manifest.json](manifest.json).
[font-files.zip](font-files.zip) is the deterministic source patch. Apply it
to a fresh checkout of the pinned D2 commit with
`python3 compliance/tools/apply_d2_font_remedy.py <checkout>`.
The tool checks all predecessor files before changing any of them.
The original format and publisher files remain in the pre-change D2 source.

To regenerate the patch, copy the pinned D2 source to a fresh local directory
named `d2-source`. Use [rename.py](rename.py) from its parent directory with
FontTools 4.61.1 and Node 26.11.1. The manifest pins the pure Python wheel.
Compare the eleven resulting files to the manifest. The normal offline
[Go WASM recipe](../d2-font-replacement/README.md) and the repository's native
Quick Look build script use the same patched D2 source and patched Chroma.
The WASM loader and native interface are unchanged. A second build from fresh
archives reproduced the shipped browser WASM and both native slices byte for
byte using the checked-in source patch and locked Go inputs. An archive-only
native replay seeded a fresh cache from all 19 source ZIPs and produced the
same universal archive. See the source archive README for its build paths.

Three synthetic fixtures were exercised first on the predecessor and then on
the replacement: a flow graph, Unicode labels, and a Go code block. The
browser harness and arm64 native entry point each preserve complete SVG
structure, geometry and text apart from the encoded fonts. The exported SVG
is still subject to the separate document-embedding review under the
[SIL OFL FAQ](https://openfontlicense.org/ofl-faq/). An injected subsetting failure exercised the full-font fallback path on all
five changed faces. Each returned the exact registered data URI. Verification
on the final installed, signed app remains separate.
