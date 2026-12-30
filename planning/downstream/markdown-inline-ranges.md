# Faster Markdown highlighting after a structural edit

Large Markdown files could show the new text for several seconds before
highlighting returned. The parser now collects inline paragraphs in a single
set. It keeps all the gaps between paragraphs and the existing UTF-16 offsets.
This removes repeated copying during a full parse. It leaves the block grammar,
its tree reuse behaviour and the product limits unchanged.

## Reproduction and decision

The [installed build 9 run](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8203073075)
recorded a 4.078 s middle indentation, 3.906 s end newline and 4.728 s and
5.082 s returns to the highlighting limit. The end of each interval was the
first completed remote capture showing the expected colour. These upper bounds
include transport and capture. The typed text was visible earlier.

A process sample during readmission caught `LanguageLayer.addNewSublayer` in
`IndexSet.formUnion`. Repeated unions grew more expensive as the number of
disjoint inline paragraphs increased. With 46,512 separated ranges, the
optimized wrapper test went from 3.523 s to 0.004 s for the same assertions.
It also compares sparse, empty, overlapping and adjacent intervals.

[SwiftTreeSitter #2](https://github.com/Joncallim/SwiftTreeSitter/pull/2)
uses in-place range insertion at revision
`20472eedac08e56edc53a214a3789963d1bd84a0`.
[Neon #3](https://github.com/Joncallim/Neon/pull/3) at
`7d4b09b85c22f353d2abfa05504cd0b88a8e9144` aligns the adapter's requirement.
Both direct consumers need the same revision. Mixed pins failed resolution.
The C runtime remains at `1884982a`. The grammar package's manifest digest,
notices, inventory, component identifiers and reviewed CI comparison were
updated. The grammar sources, queries and BSD licence texts are unchanged.

## Full document comparison

Three runs per file and pin pair on the same Apple silicon Mac in Release.
The earlier pair used SwiftTreeSitter `7cf83c59` and Neon `e0d2f7fb`.
The second cycle reversed file order. Each measurement begins at entry to
`MarkdownSectionParser.snapshot` and ends when the tree including the inline
layer is ready. Cache construction and comparison are outside that interval.

| Markdown | UTF-8 bytes | UTF-16 units | Inline ranges | Earlier median | New median |
| --- | ---: | ---: | ---: | ---: | ---: |
| Repeated headings, code and bold | 1,000,008 | 1,000,008 | 46,512 | 2,906.78 ms | 645.35 ms |
| 12,481 headings | 1,048,576 | 1,048,576 | 24,962 | 894.39 ms | 286.09 ms |
| Unicode paragraphs with CRLF | 1,263,823 | 1,100,000 | 23,406 | 1,793.29 ms | 1,326.13 ms |

All [nine pairs](evidence/markdown-ranges-2026-12-29.csv) matched. The digest
covers each layer's depth, range count and syntax tree expression, all included
byte and point boundaries, then capture names and clipped ranges in 1,700-unit
windows starting at zero, the midpoint and 1,700 units before the end. Each
cache result also matched the full snapshot query for that window. This samples
styles. It does not inspect every painted character or prove the historical
[#19 trigger](https://github.com/Joncallim/mostlytext/issues/19).

## Repeat the focused checks

From `MacDown2/Packages/MacDownKit`, use a serial optimized run on an idle Mac.

```sh
swift test -c release --force-resolved-versions --no-parallel --filter MarkdownInjectionCoverageTests
MACDOWN_VIEWPORT_BUDGET_BENCH=1 swift test -c release --force-resolved-versions --no-parallel \
  --filter MarkdownInjectionCoverageTests.separatedUnicodeParagraphs
swift test -c release --force-resolved-versions --no-parallel --filter HighlightPerformanceTests
```

The normal regression checks 256 paragraphs. The explicit large run checks
46,512. It verifies every range against the literal text, then checks the
positions of both the bold and code styles at the start, middle and end.
The local large run used 976,752 UTF-16 units. This extra workload has no
new time threshold.

The existing 1 MB full-highlight test measures the block parser and highlight
query. It took 238.33 ms in a fresh process and 246.11 ms in the 36-test
Release selection. The 500 ms ceiling, 400 ms parser regression ceilings and
8 ms synchronous viewport budget remain separate. The first historical
[504.85 ms miss](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8134243545)
stands. The [50 ms edit-to-visible target](https://github.com/Joncallim/mostlytext/issues/18)
is still open for 1.0.1. Significant editing delays, stale colour and lost
input still require action for 1.0.
