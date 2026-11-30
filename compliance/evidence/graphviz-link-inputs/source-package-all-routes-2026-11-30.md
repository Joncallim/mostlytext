# Graphviz source routes and local review package — 30 November 2026

## Owner summary

The link-stage review now checks all 489 candidate archive members against
source-build evidence instead of leaving 382 with filename matches alone. It
does not prove compiled-object identity, post-optimizer retention, complete
per-file rights, or readiness to publish a corresponding-source offer.

## What changed

The existing Graphviz and Emscripten mappings cover the 107 ambiguous names.
`map_unique_build_rules.py` checks the remaining 382 single-name leads against
the pinned Graphviz 16.0.0 Automake lists, Expat 2.8.4 Automake/CMake lists,
and Emscripten `263db4cf` library source rules. The 193 Emscripten leads also
match the exact source files in the captured compiler image. The resulting
review index has 201 Graphviz, four Expat and 284 Emscripten pairs. Five VPSC
members have a source-list lead but no corroborated plugin-parent archive link;
the index marks them separately rather than inventing one.

The source-package assembler independently recomputes the 382 routes from the
pinned archives, compares the committed map, then recomputes the selected index.
It still checks notices, the SBOM, upstream source archives, compiler-image
inputs and the archive manifest. Tests reject an inline Automake comment being
misread as a source item, a missing aggregate link, altered source archives,
unexpected archive members and duplicate/traversal entries.

## Local result

The unpublished review archive is
`/Volumes/Fast SSD/CORTANA-Builds/mostlytext-issue14-rights-20261114/graphviz-source-review-all-routes-final-20261130.tar.gz`.
It contains 93 manifested files, is 64,737,157 bytes and has SHA-256
`5b33ed552edf854c0c2a6c5deb08e53741b4d86c1447e04833807e930959765d`.
The assembler's fresh build and separate `--verify-only` readback returned the
same complete receipt; the copied archive's hash was checked again. The prior
local archives and historical link receipts remain separate.

## Remaining review

The five VPSC parent links, direct/inline/template headers, generated parser
and Emscripten JavaScript inputs, compiled-object correspondence, optimizer
effects, per-file terms and CPL/EPL interpretation still need independent
review. Source-only publication requires separate owner authorization, then
anonymous retrieval and exact digest/size receipts. This archive is local
review material and changes no shipped renderer or compliance gate status.
