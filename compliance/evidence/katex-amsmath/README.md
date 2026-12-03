# AMS-LaTeX adaptations in the Mermaid renderer

MostlyText retains KaTeX’s AMS-LaTeX adaptations and supplies their source
with the LPPL 1.3c licence, notices and adaptation record. The renderer
carries a source reference in its JavaScript licence trailer. The same
reference is available in Open Source Licences. This is a distribution
change. Removing the added notice yields the byte-identical predecessor.

## Code and source boundaries

Mermaid 11.17.2 inlines `dist/katex.mjs` from KaTeX 0.16.47. The npm
module is byte-identical to source-map slot 67. The editable input is
the pinned KaTeX source tree, including `src/macros.ts` and the KaTeX
function, symbol and style definitions referred to there.

The original AMS-LaTeX inputs come from the complete TeX Live 2017
amsmath distribution assembled from its source, run and documentation
volumes. Its file union contains all 32 names in the LaTeX Project's
reference manifest. The maintained 2017 Git snapshot independently
confirms the three exact macro expansions. That comparison identifies
the expression and grant. The exact source revision consulted by the
original KaTeX authors is unestablished.

| KaTeX group | Nature of the adaptation |
| --- | --- |
| AMS arrow macros | The `iff`, `implies` and `impliedby` expansions match AMS-LaTeX exactly. KaTeX compiles its macro registration into JavaScript. |
| AMS automatic ellipses | KaTeX chooses the ellipsis from its own token and math-symbol tables, with separate routes for punctuation, operators, integral markers and ordinary tokens. The TeX source uses `mdots@@`, TeX token lookahead and math-class dispatch. |
| Other cited AMS macro definitions | KaTeX uses its renderer for italic Greek capitals, stacked and boxed expressions, spacing and tags. Some retained command aliases translate the AMS definitions directly. |
| AMS operator names and environment references | The origin is retained for the named-limit expressions and the cited sizing, alignment and spacing behavior. KaTeX implements the rendering with its own JavaScript, HTML and MathML builders. The mapped array range also contains separately sourced Mathtools material. |

The [scope record](scope.json) identifies the original map and exact retained
byte ranges. The three exact expansions have separate entries. The matched
ranges include surrounding KaTeX instructions. The scope is a conservative
attribution record. The separately reviewed [base LaTeX and Mathtools
origins](../katex-latex-mathtools/README.md) share this source package.

## Local package and replay

`compliance/tools/prepare_mermaid_ams_offer.py` assembles the local package
from pinned inputs and validates the runtime, source scope and complete
AMS-LaTeX package manifest. Its output includes the unmodified AMS-LaTeX
volumes, complete KaTeX source, the exact readable npm module used by
Mermaid, and the same editable KaTeX files with the distribution notice
applied at the points recorded in `overlays.json`. Use `--related-inputs`
for the pinned base LaTeX, Mathtools, and reference works.

The exact assembly recipe for the shipped Mermaid resource is provided
with the current splices in `compliance/`. Extract
`package/dist/mermaid.min.js` from the pinned publisher npm package and
use it as the `--upstream` argument to the packaged
`patch_mermaid_remedies.py`. The script writes the current
`mermaid.min.js` with the reviewed distribution notice. This step replays
the MostlyText changes over the publisher output. The archive records
the exact publisher map digest, KaTeX entry and module hash in
`source-map/katex-binding.json`. The full publisher map is a verification
input obtained from the pinned npm package. The source offer carries the
KaTeX source and module. It omits unrelated publisher map entries,
including historical Mermaid code replaced in the distributed renderer.

Public source availability requires approved deployment followed by full
anonymous download verification. The local archive is not a retrieval
receipt. Signed-app resource and licence-window acceptance are separate.

## Upstream inputs

- [LaTeX Project amsmath comparison source](https://github.com/latex3/latex2e/tree/0cf17617a59288ea404791b50da04b4a0bf56cd9/required/amsmath)
- TeX Live 2017 amsmath [runtime](https://ftp.math.utah.edu/pub/tex/historic/systems/texlive/2017/tlnet-final/archive/amsmath.tar.xz),
  [source](https://ftp.math.utah.edu/pub/tex/historic/systems/texlive/2017/tlnet-final/archive/amsmath.source.tar.xz)
  and [documentation](https://ftp.math.utah.edu/pub/tex/historic/systems/texlive/2017/tlnet-final/archive/amsmath.doc.tar.xz)
- KaTeX 0.16.47 [editable source](https://github.com/KaTeX/KaTeX/tree/878a61be7743a8ec4ee725b0b5efa810b5167c79)
  and [published npm module](https://registry.npmjs.org/katex/-/katex-0.16.47.tgz)
- Mermaid 11.17.2 [editable source](https://github.com/mermaid-js/mermaid/tree/dcb694ddb58dc5ad3502e7e903cac05fd812eac3)
  and [published npm bundle](https://registry.npmjs.org/mermaid/-/mermaid-11.17.2.tgz)
