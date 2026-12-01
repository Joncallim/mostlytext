# Graphviz colour data, HTML entities and compound-edge clipping

The active WebAssembly contains one complete table of 2,515 named colours
and one complete table of 252 HTML entity names and code points. The
[byte-level receipt](generated-data.json) binds the name pointers and all
numeric values to the exact rebuilt renderer's initial memory. Reproduce it
with `verify-generated-data.py GRAPHVIZ-SOURCE.tar.gz VIZ-GLOBAL.js xorg-reference-rgb.txt`.

| Source route | Active entries | Attribution and scope |
| --- | ---: | --- |
| `lib/common/brewer_colors` | 1,689 | The file's complete ColorBrewer 1.1 terms and its Cynthia Brewer acknowledgment are distributed. The renderer retains Graphviz's original generator. |
| `lib/common/color_names` | 679 | The [pinned X.Org RGB data](https://gitlab.freedesktop.org/xorg/app/rgb/-/tree/2b2019cabfe5697f54fde2f95c5d00395909458f) reproduces the Graphviz records after lowering/removing name whitespace, changing two grey values and adding three local transparent values. Preserve the complete X.Org COPYING, including both grants. The current exact reference does not identify which X.Org revision Graphviz originally consulted. |
| `lib/common/svgcolor_names` | 147 | Every name and RGB value matches the dated [SVG 1.1 Recommendation colour table](https://www.w3.org/TR/2003/REC-SVG11-20030114/types.html#ColorKeywords). Graphviz implements the specified values using the `/svg/` prefix and alpha 255. The W3C attribution and document notice accompany these implementation data. The source package excludes the specification prose. |
| HTML 4.01 Latin 1, Symbol and Special entity files | 252 | The original [W3C DTD entity files](https://www.w3.org/TR/1999/REC-html401-19991224/sgml/intro.html) contain 96, 124 and 32 records, respectively. Both previous browser-saved copies of the Recommendation chapter are omitted from the new source archive. Both generators use the verbatim source data and preserve the ISO 1986 notices plus the W3C Software Notice. The production generator reproduced the entire 4,751-byte header, including all 252 initializers. |

## Graphviz optional POV scene colours

The published Graphviz source explicitly traced its 122-name table to POV-Ray
3.6. All 122 case-normalized names appear as declarations in the
[official 3.6.1 archive](https://www.povray.org/download/index-3.6.php).
The original `include/colors.inc` SHA-256 is
`107d74fc045b4a534862ed3e428f6cef26982f562063f29347d69c27a218eca7`.
The old table also appears as one complete pointer array in the deployed
predecessor's initial WebAssembly memory. Later POV-Ray releases publish
different terms for their support files.

The new Graphviz source omits the table. The optional scene writer now uses
Graphviz's existing numeric colour converter, including its existing unknown
colour handling. The renderer's current compiled memory has no instance of the
old table. MostlyText's Preview, Export and Quick Look use SVG.
The [renderer comparison](../graphviz-label-remedy/colour-origin-result.json)
checks five SVG fixtures across eight engines, including HTML entities,
ColorBrewer, SVG and X11 names, compound edges and external labels. All
40 outputs and diagnostics match exactly. Malformed input followed by valid
input succeeds. A low-level POV test still produces a valid scene, with
numeric RGB in place of the old external symbolic colour.

The [renderer build](https://github.com/Joncallim/mostlytext/actions/runs/46625899468)
and [link build](https://github.com/Joncallim/mostlytext/actions/runs/46625898786)
produced the same active backend. A prior build with only the POV change
produced all five outputs byte-identically, proving that the source-only
entity replacement changes no emitted bytes.

## Compound edges

Graphviz `lib/dotgen/compound.c` explicitly credits *Graphics Gems*
pp. 411–415 and code pp. 791–795. Its `countVertCross` and
`countHorzCross` adapt Philip J. Schneider's sign-transition count.
The matching `FindRoots` from the [official pinned Graphics Gems source](https://github.com/erich666/GraphicsGems/blob/aed3c42de96bb34c6ed5d517040a86c93ff9e5f1/gems/NearestPoint.c)
uses recursive subdivision; Graphviz changes the termination and clipping
rules for cubic cluster boundaries. The [official repository grant](https://github.com/erich666/GraphicsGems/blob/aed3c42de96bb34c6ed5d517040a86c93ff9e5f1/LICENSE.md)
permits use in software and is retained in the notice. The record covers
those adapted code paths.
