# Graphviz build-rule source review — 30 November 2026

This is a local, unpublished source-review packet for MostlyText #14. It does
not approve a corresponding-source offer, decide per-file rights, or authorize
publication.

## Scope and result

The original link-stage union contains 489 archive/member pairs. A basename
scan gave 382 unique and 107 multiple source candidates. The new pinned
Automake/source-symbol mapping narrows all 16 multiple Graphviz pairs to one
source route each. Six repeated names require both a build rule and a unique
symbol in the captured linker map; three generated C objects
also retain their `.y` or `.l` source inputs. The remaining 91 multiple pairs
belong to Emscripten sysroot archives. The mapping does not reproduce the
historical compiler objects or settle inline/header, generated glue, final
optimized-retention, licence or source-publication obligations.

Local review archive:

- Path: `/Volumes/Fast SSD/CORTANA-Builds/mostlytext-issue14-rights-20261114/graphviz-source-review-build-rules-20261130.tar.gz`
- Size: 64,670,152 bytes
- SHA-256: `3cd5af93aa50448ab3baba2f11203d11000543a3d5a001843cb3f6ba60d7ffbc`
- Contents: 87 manifested inputs plus `manifest.json`, including the new
  `build-rule-mapping.json` and its replay script. The mapping member SHA-256 is
  `a718815b3554be9f12edaef35e2213f1b42020c45d6d7c5159dc53f33947e3e9`.

The assembler reread the pinned Graphviz, Viz.js and Expat sources, the pinned
Emscripten source and verified compiler-image layers. It recomputed the mapping,
verified its equality with the committed record, checked scoped notices and
reproduction evidence, then read back every archive member. The link receipt
verifier and 22 focused link/offer tests passed. The full compliance suite passed
358 tests before the final two symbol controls; the final focused selection
passed 23 tests. Ordinary `compliance.py check` passed with zero unverified items.
Strict `check --release` retained ten failures for independent rights/source
review, publication and anonymous retrieval. No renderer bytes or notices were
changed by this packet.

An independent read-only source review found two aggregate-library collisions
in the first mapping. Both were corrected with unique linker/source symbols,
then the reviewer found no further material route or package-builder defect in
the revised 16-object map. This model review is technical, not a rights opinion.

Before any source-only publication, a separate reviewer must complete the
remaining compiler/runtime source and rights audit, decide the CPL/EPL and
other per-file terms, inspect the complete intended package, and obtain the
separate source-archive authorization required by `compliance/ARCHIVE_PLAN.md`.
