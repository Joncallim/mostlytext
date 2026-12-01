# Graphviz fallback text widths

Graphviz 16.0.0 uses fixed-width tables when its text-layout plug-ins are
unavailable. In the MostlyText renderer, these tables affect how Graphviz sizes
and positions labels. Each row contains 128 signed measurements and sentinel
values indexed by ASCII code. The table audit counts 11 families and 44 styles.

Ben Hansell introduced all 44 tables in
[Graphviz MR !2237](https://gitlab.com/graphviz/graphviz/-/merge_requests/2237),
merged at `7aa0dcc03ea20b544b2463d97fe4a78af699589c`. The 44 numeric arrays
match from the introduction through the exact 16.0.0 source revision
`06fff22d8e1a2aead6de0042e5e5ec2f7749be29` and the compiled renderer's initial
WebAssembly memory. The contribution and its source archive retain the Graphviz
project licence and attribution. The [historical table receipt](spacing-tables.json)
records the source identities and memory offsets for the preceding renderer.
The [current receipt](../graphviz-label-remedy/current-spacing-tables.json)
finds all 44 exact bodies in the replacement, each 608 bytes earlier in memory.
Equal tables can have multiple matching offsets.

## Independent width measurements

[The font reference ledger](spacing-font-references.json) records the matching
released font files and their byte hashes. Measure printable ASCII (32–126)
with `swift measure-font-widths.swift file.ttf …`. Compare by cross-multiplying
the recorded units per em. The 3,040 measurements across all four styles of
Liberation Serif, Sans and Mono, Nunito, DejaVu Sans, Open Sans, Carlito and
DMCA Sans Serif match. The author of DMCA Sans Serif describes drawing distinct
outlines while choosing the same monospaced advance as Consolas. The measured
advance is 1126/2048 in all four faces. Historic Gelasio matches 379 of 380 Georgia widths, with Bold Italic
`j` differing by one font unit. Exact open-reference equivalence for Georgia's
last width and for the Trebuchet MS and Verdana families is still open.

These are independent comparisons. The input filenames in the Graphviz
source identify certain original fonts. A matching open substitute identifies
a reproduction route without changing the recorded source history. The
linked data confirmed by this test is a set of numeric widths, not glyph
outlines or a standalone font file. The width test does not decide third-party
rights for collection or extraction. The scoped owner-approved VPSC licence
election is separate from this data.

The [U.S. Copyright Office guidance](https://www.copyright.gov/help/faq/faq-protect.html)
distinguishes facts and methods from creative expression and compilations.
[Microsoft's redistribution FAQ](https://learn.microsoft.com/en-us/typography/fonts/font-faq)
addresses font software. Use the exact array evidence to avoid inferring a
font-software distribution claim from the family names alone.

## Exact measurements for Georgia, Trebuchet MS and Verdana

The three remaining families match the corresponding fonts supplied by
macOS 26.5.1 (build 25F80). Core Text returned the exact 1,140 printable
ASCII advances from the installed Georgia, Trebuchet MS and Verdana
faces, across regular, bold, italic and bold italic. Each of their 12
arrays also carries the same Graphviz missing-value sentinel at every
control position. The [system-font receipt](spacing-system-font-reference.json)
records the matching counts and font hashes. The earlier open-reference
differences remain as comparisons. The measured match identifies a
source of every number and does not imply that the original contributor
used those exact font binaries. [Apple's macOS font list](https://support.apple.com/en-sg/122869)

The shipped table is the original Graphviz contribution and the values
are independently reproducible single-glyph advances. The comparison uses
locally installed fonts only. Neither the published Graphviz renderer nor
the corresponding-source review package was changed to carry the installed
font software or outlines. This closes the numerical comparison for the
three families without substituting different geometry. It provides no
separate authority to redistribute the original fonts.

Replay with `python3 verify-system-font-widths.py RELEASED.c` on the recorded
macOS build. Compare stdout to the JSON receipt. No font file is copied
into the source package.

## Reproduce the shipped table comparison

Obtain the two source files above using the upstream commit references and
run `verify-spacing-tables.py INTRODUCED.c RELEASED.c VIZ-GLOBAL.js`. The
checker rejects changed source hashes and missing shipped tables. The receipt
records numeric identity only. The exact renderer still requires the normal
native and signed-candidate checks.
