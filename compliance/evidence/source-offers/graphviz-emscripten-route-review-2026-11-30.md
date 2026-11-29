# Emscripten sysroot source-route review — 30 November 2026

This is local technical evidence for MostlyText #14. It is not an approved
corresponding-source offer, independent rights clearance or publication.

The 489-pair Graphviz linker union originally had 107 same-basename source
ambiguities. The preceding Graphviz Automake mapping selected routes for 16.
The new [Emscripten mapping](../graphviz-link-inputs/emscripten-build-rule-mapping.json)
selects one source route for each of the other 91: 82 default musl walk, five
explicit `libc` files, two compatibility files, one `libc_optz` file and one
`libdlmalloc` file. `libc.a(mktime.o)`, `pthread_sigmask.o`, `raise.o` and
`sigaction.o` select the Emscripten libc files; same-named musl files are
excluded by the pinned build rule. This covers source routing, not compiled
object bytes, optimizer retention, inline headers, per-file rights or JS glue.

The mapping is reproduced from Emscripten source revision
`263db4cffa6f9fc2ec514a70abac81362ea41849`, archive SHA-256
`d34ff1cb0ab99f74c0aefd4641f7a514754f2f6218d540d135ef1cf8467b08ba`.
Its `tools/system_libs.py` is 89,824 bytes, SHA-256
`9fb182d4f5aa9d74a321e1ba9697178aeaf8d7f642717b67ed566bcb05a48f0b`,
equal to the selected file in the verified compiler-image receipt. Each
selected source SHA also agrees with the already recorded 402-candidate image
comparison. The JSON mapping is 33,990 bytes, SHA-256
`d6761d6cb2182cf33a41e309c02ea45a37b6a52a7230f117b7683620c516b069`.

The local, unpublished review archive is:

- `/Volumes/Fast SSD/CORTANA-Builds/mostlytext-issue14-rights-20261114/graphviz-source-review-all-routes-20261130.tar.gz`
- 64,676,768 bytes; SHA-256 `d1798d1c34e3f11b9756c85b7d522c1d5f7a1af5f1fb09869605da6fd68be78e`
- 89 manifested inputs plus `manifest.json`, including both source-route
  mappings and their reproducer scripts.

The assembler rechecks the exact publisher sources, verified compiler-image
layers, source/image comparison, notices and both mappings before writing the
archive, then reads back all members. The earlier Graphviz-only package and
its [receipt](graphviz-build-rule-review-2026-11-30.md) remain unchanged.
The local package is not a compiler environment or public source offer.
The full compliance suite passed 361 tests and the ordinary tree check passed
with zero unverified items. The strict release check retained ten findings.
An independent technical reviewer replayed the 91 routes against the pinned
archive and found no material route or builder defect; the reviewer caught one
stale README sentence, which was corrected before this final archive. This
review is not a legal opinion.
Independent per-file/source completeness and rights review, source-only owner
authorization, stable hosting and anonymous retrieval remain required.
