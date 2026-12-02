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
- CoSE-base’s shared temperature update uses the mathematical schedule marked
  3 in Brian Luke’s [archived 2016 article](https://web.archive.org/web/20161031204200id_/http://www.btluke.com:80/simanf1.html)
  and its [formula diagram](https://web.archive.org/web/20161031204200id_/http://www.btluke.com/cool03.gif).
  The archived panel presents a plotted power curve and equations for the
  exponent and temperature. CoSE-base scales the temperature difference by
  100 before taking its logarithm, scales the resulting decrement back down,
  applies its layout-specific multiplier and clamps to its minimum.
  The retained executable ranges implement these calculations in CoSE-base's
  own layout code under the existing CoSE-base notice.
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

## CoSE-base cooling-schedule readback

The cited [2016 article](https://web.archive.org/web/20161031204200id_/http://www.btluke.com:80/simanf1.html)
has SHA-256 `1e0d83c15f77d281bde8a1b6fa813c934784c0c5687b796d5130b03331bdee76`.
The [2004 author copy](https://web.archive.org/web/20041029184520id_/http://fconyx.ncifcrf.gov/~lukeb/simanf1.html)
also links `cool03.gif` as schedule 3. The 280×280 chart downloaded through the
2016 article has SHA-256 `04e047c748a03f56d592aab7cf827262e23608507e7ef888c7dab4daabe497f8`.
It expresses `T(i) = T(0) - i^A` with
`A = ln(T(0) - T(N)) / ln(N)`. That comparison covers the stated mathematical
method. The archived images and article remain linked reference material.

The publisher map binds 30 emitted positions to the temperature update at
line 450 of CoSE-base 1.0.3 and 30 to line 317 of 2.2.0. Each publisher
expression is 143 bytes at SHA-256
`800ff04328a8ab813ee4875ac9f6a8c617742e52aca789568839785cd6e7430d`.
The two ranges in the renderer at `878638bd` retain that exact digest and
occupy byte spans `[1811651, 1811794)` and `[3321479, 3321622)`.
This source readback leaves renderer bytes and the CoSE-base notice intact.
