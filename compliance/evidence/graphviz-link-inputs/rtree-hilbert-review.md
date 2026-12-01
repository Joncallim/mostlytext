# Graphviz R-tree and Hilbert source receipt

Technical review, 1 December 2026. The evidence covers matching source and the recorded WebAssembly link stage.

## Exact source and link boundary

The review compares the pinned Graphviz 16.0.0 and published Viz.js 3.30.0 source assets with the captured link records.

| Archive member | Graphviz 16.0.0 source | Pinned source SHA-256 | CODE bytes in backend.map |
| --- | --- | --- | ---: |
| libgvc.a(index.o) | lib/label/index.c | 32d0a190ba2c03025a278f511135a2fab445e0bcd0b5ad1fa637409f379379d7 | 1,912 |
| libgvc.a(node.o) | lib/label/node.c | 28ad22f16c58090abb937d09b1d826ce7e16fdddbb06d89ca4637a66e0597002 | 1,373 |
| libgvc.a(rectangle.o) | lib/label/rectangle.c | 47ae233688434a2b19affc83dd0863f22d35cc327911444ffd085ec63b283e19 | 567 |
| libgvc.a(split.q.o) | lib/label/split.q.c | a837194fa4cbfb1c64894e395606f4b8168ab13ac94d148114ab4b17a8e2c516 | 2,698 |
| libgvc.a(xlabels.o) | lib/label/xlabels.c | e70afe9fd948503b15388f1a266f37f0fca79fd65ec5377d4befe539753eb830 | 5,833 |

The four R-tree object inputs account for 6,550 CODE bytes in the recorded wasm-ld backend.map at lines 3241-3292. The xlabels input includes the rest of the labeler as well as the Hilbert routine. The final optimized retention still needs verification. The evidence result.json explicitly excludes final optimized retention and independent rights clearance. The selected-source index maps all five object names to the listed source paths; why-extract.tsv lines 189-193 records extraction.

Graphviz lib/label/index.h SHA-256 68bca82d917b74f887644b77c480a0816a4e2d5a0e41ecf43741166ad79bae20 is a direct header of the selected R-tree sources. Its lines 17-30 identify the archived Antonin Guttman implementation, say only the quadratic splitter is used, say Graphviz made cosmetic changes, and assert that per Antonin there is no copyright. The file preserves the maintainer’s account. The original communication remains unavailable.

## R-tree original-source trail

Archived directory: https://web.archive.org/web/20030210112132id_/http://www.es.ucsc.edu/~tonig/rtrees/

Archived source archive: https://web.archive.org/web/20030210112132id_/http://www.es.ucsc.edu/~tonig/rtrees/src.tar

The retrieved src.tar was 229,376 bytes, SHA-256 06801f9b7486c105c7e060201c92ca8a751cfef99afe627d5e565991191ea026. It contains the original 1985 C files and src/README (2,183 bytes, SHA-256 d8ca118b76fd167864cae5adc6a181a7063190ab47e07d5edce686e31cfb4aba). The archived directory is a plain file index. Its parent personal page contains no permission statement. A scan of every regular archive member found no copyright, license/licence, permission, or public-domain statement. The archive also contains layout test data, so preserving it privately for provenance does not justify publishing the whole archive or fixtures.

Non-comment source token matching between this archive and the exact Graphviz tar yielded longest shared runs of 46 tokens (index.c), 66 (node.c), 23 (rectangle.c), and 36 (split.q.c). These matches corroborate the derivation described in the Graphviz header.

The statement first appears in Graphviz’s initial external-label commit https://gitlab.com/graphviz/graphviz/-/commit/24c4a1ce2994b624ba680c74a33aef60ec16de21 , authored by Emden Gansner on 2011-07-29. That commit adds lib/label/index.h and the four R-tree C files with its initial xlabel implementation. Its commit message only says “Add initial implementation of external labels.” GitLab issue and merge-request searches for Guttman and Antonin yielded no corresponding public discussion. The original author statement remains the missing grant evidence.

The only external calls from Graphviz 16.0.0 to the R-tree API are in lib/label/xlabels.c: RTreeOpen at line 53, RTreeClose at 65, RTreeSearch at 320, RTreeLeafListFree at 350, and RTreeInsert at 536. A scan of other Graphviz C sources found no further call sites. Search traverses internal branch slots in ascending order and prepends leaf hits, then the labeler consumes the resulting list. The nine-slot intersection array can replace a previous overlapping candidate based on query order, so matching only the set of hits is insufficient to claim output equivalence.

The author page at https://superliminal.com/sources/ offers broad use of its R-tree C/C++ implementations, and its https://superliminal.com/sources/RTree.zip and RTreeTemplate.zip are separate possible implementation leads. They explicitly derive from Guttman/Stonebraker's original code and have different APIs and split metrics. They are not established as an independent, behavior-equivalent drop-in or as a direct grant from the original author.

## Hilbert routine and text boundary

Graphviz 16.0.0 lib/label/xlabels.c lines 80-129 credits Henry S. Warren Jr.'s Hacker's Delight site and says the routine is adapted from lams1.c. The archived first-party code file is https://web.archive.org/web/20141017062657id_/http://www.hackersdelight.org/hdcodetxt/hilbert/lams1.c.txt (2,510 bytes, SHA-256 8319d355bcd76a43aede1b4b2865a64135b17dba1c470de2fd1d4f2d4d306a75). The actual Hilbert loop has closely corresponding arithmetic and control flow with Graphviz-specific signature/cast changes. Original lines 5-29 and Graphviz lines 86-110 are 25 exact consecutive lines of explanatory comment, including a table and closing comment marker; the longest exact run is 26 lines with the following blank line.

The archived first-party permissions page at https://web.archive.org/web/20141008043743id_/http://www.hackersdelight.org/permissions.htm expressly allows use, copying, modification and distribution of site code without attribution. It separately reserves site textual material and pictures. The same 1,008-byte page was captured before the Graphviz commit at https://web.archive.org/web/20080930121802id_/http://www.hackersdelight.org/permissions.htm . The code permission materially advances the Hilbert branch. Whether the long copied explanatory comment falls within the code grant or the reserved textual material remains an unresolved interpretation. Preserve the distinction; do not label the entire file cleared.

## Finite acceptance proof and next steps

1. For R-tree provenance, obtain and preserve a direct, reviewable original-author permission/public-domain statement applicable to the archived C source, or route a documented owner decision on this unresolved chain. The 2011 Graphviz assertion alone is not independently verifiable. The current-source receipt can be added to the private evidence without copying the original archive.
2. If R-tree is replaced, implement an independently sourced implementation behind the five calls above; retain explicit rectangle and hit ordering semantics. Compare candidate hit sequence and label placement on seeded diagrams, including fewer and more than 64 objects, split/tie/duplicate rectangles, dense overlaps, external labels, and forced labels. Run renderer regression tests and verify an exact final build and source-offer route. The Superliminal version is an investigation lead, not yet a verified replacement.
3. For Hilbert, a bounded source-only remedy is to replace the long explanatory comment with a short independently written explanation and retain the source credit. Verify the exact built wasm and JavaScript hashes against the intended baseline; update the source offer to contain the patched source and the permissions receipt. If bytes change, review the changed artifact instead of claiming a comment-only binary effect.
4. Re-run selected-source and compiler/header closure, notices, source-offer preparation, and final optimized artifact mapping after any change. Record which source archive and patch produced the exact distributed bytes. Keep human/owner rights interpretation explicit before public source publication or release.
