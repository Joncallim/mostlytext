# Mermaid nested attribution and retained source review

The historical npm bundle SHA-256 is
`581ed7d74bd9048d0e3a91363927d72ef22942d7722546b27f7cc29e35390eb8`.
The corresponding outer map SHA-256 is
`43cd977e8e0f351d6c47d31302c564f1c21fdc1e0be0d9e46370ee5e23cea004`.
The map and the composed parser maps retain the existing technical
dispositions for the original 3,980 parser positions. The new splices cover
the identified Gantt, HSL and js-yaml fragments. The work below concerns
retained sources and their notices.

## EventListenerOptions in Cytoscape

The outer map ties 37 generated positions to lines 25661–25673 of Cytoscape
3.34.0's `dist/cytoscape.esm.mjs`. The mapped source SHA-256 is
`9ffbc8172ca3bd6723fba3513f96194f0e4c98225e00f380948f285869517803`.
Cytoscape cites and adapts the getter probe in the
[EventListenerOptions explainer](https://github.com/WICG/EventListenerOptions/blob/139eb342e1cccb71c9be849927566a2ab6657097/explainer.md#feature-detection).
The archived explainer SHA-256 is
`0839b1d49cd3204664d23901f745bfddf1ef376f78c08c9a1f37fab66fde01ae`.
The [WICG contributor grant](https://github.com/WICG/EventListenerOptions/blob/139eb342e1cccb71c9be849927566a2ab6657097/LICENSE.md)
identifies the [2015 W3C Software and Document License](https://www.w3.org/copyright/software-license-2015/).
The [installed notice](../../licenses/cytoscape-wicg-passive--W3C-20150513.txt)
includes the upstream licensing statement, the terms, and a description of
Cytoscape's changes. The renderer body remains unchanged.

## Dagre-d3 intersections in Mermaid

Mermaid credits Dagre-d3 in its own `rendering-elements/intersect/index.js`.
The outer map binds 629 positions in that directory to the index and six
intersection modules. Individual counts are 23 for the index, 21 for node,
83 for ellipse, 25 for circle, 186 for line, 203 for polygon, and 88 for
rectangle. Comparison with [Dagre-d3 0.6.4](https://github.com/dagrejs/dagre-d3/tree/92981c18fad518a605c838e58416d52663853136/lib/intersect)
shows CommonJS-to-ESM and other changes across the modules. The installed
[Dagre-d3 terms](../../licenses/mermaid-package-dagre-d3-es-7.0.14--1.txt)
already preserve Chris Pettitt's 2013 copyright and MIT grant.

The line intersection code carries an upstream Graphics Gems II credit.
Dagre-d3's JavaScript line coefficient and side tests, determinant and
rounding adjustment track [Mukesh Prasad's C source](https://github.com/erich666/GraphicsGems/blob/aed3c42de96bb34c6ed5d517040a86c93ff9e5f1/gemsii/xlines.c)
SHA-256 `490eead1d8a398ec323127dde7c7aca412b47e8a7c818d74d96262cf31235160`.
The source repository's [Graphics Gems grant](https://github.com/erich666/GraphicsGems/blob/aed3c42de96bb34c6ed5d517040a86c93ff9e5f1/LICENSE.md)
permits commercial and noncommercial use of this code as part of a program,
product or library. The [scoped notice](../../licenses/mermaid-intersection--Graphics-Gems.txt)
includes the author's name, source, applicable terms, and port details.
This analysis concerns only the retained line intersection port and the
Dagre-d3 terms for the surrounding intersection group.

## Other checked references

- The Langium `regexp-utils.ts` MDN citation is on a literal set. Its 25
  code units exactly match the set selected by JavaScript's `\s` across all
  65,536 BMP code units. The code implements the
  [ECMAScript lexical categories](https://tc39.es/ecma262/multipage/ecmascript-language-lexical-grammar.html#sec-white-space).
  The linked MDN explanation describes the category. The review found no
  matching JavaScript implementation there.
- The Chevrotain lexer citation explains using bitwise integer coercion.
  Its emitted expression computes Chevrotain's own character bucket, and
  the cited answer explains the operator.
- The CoSE-base `1.0.3` and `2.2.0` sources credit a cooling schedule.
  The linked page did not serve the cited material during review. The
  traceable contribution in these files is the temperature curve and the
  surrounding code uses layout-owned parameters and animation limits.
- The retained KaTeX `make_left_right` reference identifies the TeX
  delimiter-sizing formula. The KaTeX expression uses its own floating-point
  geometry and builders. Its MnSymbol reference identifies a font project
  [catalogued as public domain by CTAN](https://www.ctan.org/pkg/mnsymbol).

No additional matching borrowed JavaScript was established in these references.
That finding is limited to the reviewed references. The exact installed notice
and native Preview, Export and Quick Look checks remain release-artifact work.

## Dart Sass color mixing in Khroma

Khroma 2.1.0’s `dist/methods/mix.js` (mapped source SHA-256
`febb7516c6eb170a769d36d5e2702366b5a787a3e695ca6fa5f1b702049c60ac`)
cites Dart Sass’s [color routine at commit 7457d2e](https://github.com/sass/dart-sass/blob/7457d2e9e7e623d9844ffd037a070cf32d39c348/lib/src/functions/color.dart#L718-L756)
(source file SHA-256
`7ae31a5f5036f3b3bf2118f8b090c0887db6d33bbcaa425d8644399939381b5d`).
Both normalize the weight, incorporate the alpha difference, check the
singular case where their product equals −1, average the RGB channels, and
weight output opacity separately. Khroma substitutes its parser and RGBA
serializer for Sass’s types and rounding.

The historical Mermaid map ties 92 positions to lines 6–19 of the retained
function, with 102 positions for the whole mapped module. The emitted
function occupies original byte range `[27459, 27674)` (SHA-256
`04df2d34a17edf47956e917f7231f1ad23fbdff25ec4c62ede6e1803e171bc34`).
The unchanged surrounding-range proof preserves that body in the new
resource. Its scoped record distributes the exact upstream
[Google MIT text](https://github.com/sass/dart-sass/blob/7457d2e9e7e623d9844ffd037a070cf32d39c348/LICENSE)
and keeps Khroma’s package notice. The Dart Sass package is not present as a
dependency. The forward/reverse HSL replacement is reported separately.
