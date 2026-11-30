# Graphviz generated parser source and binary evidence

The app's pinned Viz.js wrapper contains a 1,001,066-byte WebAssembly payload
with SHA-256
`f33777bcb9d25f5d9a8181f1553dea793bff5e80a47ba0a7520ef9b7c6996078`. The
same payload decodes from the separately reproduced npm backend. Reassembling
the 406 active WASM data segments into memory zero yields 21 exact, unique table
matches from the three generated Graphviz sources, seven apiece. Checking
contiguous bytes in the serialized data section loses tables split at zero
bytes. The existing archive extraction and linker maps independently identify
`libcgraph.a(grammar.o)`, `libcgraph.a(scan.o)` and
`libgvc.a(libcommon_C_la-htmlparse.o)`.

The pinned Graphviz 16.0.0 tar contains both the preferred `grammar.y`,
`htmlparse.y` and `scan.l` inputs and the five generated C and header files.
The three preferred inputs identify the AT&T EPL-2.0 grant. The two generated
Bison C files identify 3.8.2 and the `yacc.c` skeleton. They and their two
generated interfaces carry the same Bison output grant and exception as the
existing application notice, with the two interfaces using the header-specific
description. The DOT scanner identifies Flex 2.6.4 and binds to `scan.l` through
its emitted line directives. The tagged upstream [Flex COPYING](https://raw.githubusercontent.com/westes/flex/v2.6.4/COPYING)
gives a distinct generated-scanner grant. Its other conditions cover
redistributions of the generator itself and do not displace Graphviz's
own grant in the scanner specification.

The unpublished all-routes package already contains the exact Graphviz source tar
and both Bison notices. The package also contains the companion receipt, verifier and tagged Flex COPYING. The evidence establishes
each original generated route and exact retained initialization tables. It does
not establish function-by-function correspondence, resolve other native inputs
or dispose of an independent licence question outside these three routes.

To reproduce, run `verify-generated-parsers.py` with the repository root, the
pinned Graphviz source archive and tagged Flex COPYING. A separately conducted
negative check rejected truncated WASM data, a mutated table byte and a repeated
table witness.
