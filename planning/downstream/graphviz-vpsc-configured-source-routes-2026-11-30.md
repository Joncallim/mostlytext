# Graphviz VPSC source routes

The source-review index now accounts for the five remaining Graphviz VPSC
candidates with a pinned build rule. This gives the independent reviewer a
concrete route from each captured neato plugin member to its source library.

On baseline `53dc692c`, the offer assembler checked the VPSC source list but
looked only for direct paths in the plugin's link file. Graphviz 16.0.0's
`configure.ac` sets and substitutes `IPSEPCOLA_LIBS` when IPSEPCOLA is enabled.
The installed neato plugin's `libgvplugin_neato_layout_la_LIBADD` uses that
variable. The five members in the pre-optimizer link union are `blocks.o`,
`csolve_VPSC.o`, `generate-constraints.o`, `solve_VPSC.o` and `variable.o`.
The checker now records the source list, link rule and configure input digests.

The new regression failed on the baseline and passes with the substitution
check. Negative controls reject a commented path, a commented variable, a
wrong library and a missing substitution. Exactly five of the 489 candidate
dispositions change. Their source and notice identities are preserved.
Independent source review confirmed the routes. The focused offer suite passed
19 tests.

The unpublished review archive
`graphviz-source-review-vpsc-route-verified-20261130.tar.gz` contains 93
manifested files. It is 64,737,509 bytes and has SHA-256
`dc191b13ee053799905eae41609238710de69205b974f67f63fa14025f0bc4ce`.
The prior archives and historical link records are preserved.

The conditional rules and captured link union support file provenance.
Compiled-object equivalence, optimized retention, exact per-file terms,
generated and inline inputs, and independent rights conclusions remain review
items. The source offer still requires approval, publication and anonymous
download evidence. No strict release check is cleared by this change.
