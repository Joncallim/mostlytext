# Combined D2 browser and native source review package — 30 November 2026

## Owner summary

The local D2 source package now carries the additional source used by MostlyText's
native Quick Look renderer. The preparation script verifies the three new Go
module ZIPs, bridge, build recipe and notices against the actual linked archive.
This makes the material ready for independent source and rights review. It does
not approve the package for publication or clear the release compliance gate.

## Exact local result

Baseline `main`: `3c8fca8346ecdf3124fdbe8ad96f6665cf46b160`.
The retained local artifact is
`d2-source-review-native-final-20261130.tar.gz` under the owner Mac's
`CORTANA-Builds/mostlytext-issue14-rights-20261114/` directory on Fast SSD.

| Property | Value |
| --- | --- |
| Archive size | 250,916,484 bytes |
| Archive SHA-256 | `4b28630248fddb9a8036a3df79eb7e24154005fdcf73197f4a510d7ae479d20e` |
| Outer manifest SHA-256 | `a8902ab78f47fcb9059e56465ed7f3f1a0ea0a5ac6d0e3c3e55108d215ab865b` |
| Manifested files | 100, including 18 `native-source/` entries |
| Linked universal `libd2.a` SHA-256 | `98300dac2cad67f107e871eef4836a7e7ceeff2c40aa57661afe53707e97b35c` |
| Pinned native supplement SHA-256 | `964f19394e03ee66eaa5e6199728e516dca2ad558410897b1441c178081fe855` |

The base browser review archive remains unchanged (SHA-256
`07de46d856b3e7bbc1d455651fe7045be73083e1d072530e8a1cca99a7b65c02`).
The supplement was prepared from source head `bac81072439915ea1889b710c4ecb39486467d59`;
the builder checks its exact member set, per-file hashes and current repository
bytes. The outer package retains the original browser source, patches, font,
ELK/Brotli references, Go toolchain and 16 browser module ZIPs. Its native
directory adds the bridge, build recipe, module-closure evidence, current notices
and the three native-only ZIPs for goja, go-sourcemap/sourcemap and google/pprof.
The closure binds all 18 native modules: 15 match browser module ZIPs already in
the base package, and three match the new pinned ZIPs. The separate historical
browser Brotli module is not falsely included in the native closure.

Run `compliance/tools/prepare_d2_source_offer.py` with `--inputs`, `--base`,
`--publisher-browser`, `--native-supplement` and a new `--output` path to
rebuild the package. `--publisher-browser` is the original publisher resource
with SHA-256 `991a44779c91b74cbdf141228a6ba34592fe9b708fe19c221eba9ef4a7cfe33e`,
not the later font-corrected or split resource. The first local attempt passed
the later pre-split resource and was refused by the existing base verifier;
using the exact original publisher resource succeeded. `--verify-only` then
read back and matched all 100 current inputs without rewriting the archive.

## Validation and limits

The focused D2-offer tests passed 7/7, including altered-hash, altered-content,
duplicate-member and path-traversal refusals. The full compliance suite passed
357 tests. Ordinary compliance passed with zero unverified items. Strict release
compliance still reports ten failures for D2, Mermaid and Graphviz rights/source
review, source publication and exact-artifact work. No app runtime changed and
no native UI acceptance is inferred from this source-only package.

The independent reviewer still must assess nested/per-file obligations, ELK,
JavaScript Brotli and Go runtime history, font Reserved Font Name treatment and
correspondence to the final signed worker. Source-only publication requires the
owner's separate authorization, followed by anonymous retrieval and matching
digest receipts before any source-offer status can become verified. The archive
remains local and unpublished.
