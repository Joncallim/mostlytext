# LaTeX2e kernel, Mathtools and Plain TeX references in KaTeX

KaTeX contains LaTeX2e kernel and Mathtools adaptations distributed by Mermaid. The product
scope is bound to the original Mermaid publisher map and to the exact bundled
body. The [scope record](scope.json) identifies nine
ranges and distinguishes seven exact 2014 LaTeX expansions from nearby
KaTeX implementation. The separate [Mathtools comparison](mathtools-exact-matches.json)
identifies two exact expansions and thirteen complete TeX token sequences
inside KaTeX's HTML/MathML wrappers. These records describe code correspondence.
Publication and signed-app review require separate evidence.

The LaTeX base reference is the LaTeX2e 2014-05-01 distribution. The three
unmodified historical TeX Live volumes plus the intact upstream
`00readme.txt` account for the 149 named files in the distribution manifest.
The archived `README` differs from `00readme.txt` in trailing whitespace.
Both originals are retained. The package's legal notice names the LaTeX3
Project and individual authors and specifies LPPL 1.3c or later. The
2017 archive comparison documents the two manifest names absent from those
later volumes. The 2017 check does not supply the 2014 source identity.

Mathtools v1.21 is the 2018-01-08 work from the TeX Live 2017 archive.
The unchanged publisher volumes contain the documented source, style
and PDF. Its preamble specifies LPPL 1.3 or later. The matching local
DocStrip replay supplies the installer and driver declared in the source.
Starting from the unchanged DTX produced the archived style byte for byte.
Running the generated installer a second time changed only one empty
preamble comment in each generated member.

The colonequals section in KaTeX registers twelve compatibility names as
one-token expansions to Mathtools macros. The CTAN implementation has
its own definitions and a generator for its combined relations. Its original
DTX, PDF and locally regenerated companions are included as reference material.
The package's source specifies LPPL 1.3c or later. The name correspondence
does not identify copied colonequals implementation.

KaTeX's array handler cites LaTeX and notes that nccmath describes
the display-style `darray` environment. The original CTAN ncctools ZIP and its
licence/author notice are included for comparison. KaTeX selects display style
from the environment name in JavaScript, and has no equivalent of nccmath's
TeX alignment preamble or optional vertical positioning in the mapped handler.
The archived README's original-work and modification conditions remain intact.

The [Plain TeX record](plain-tex-reference.json) identifies two macro
references. Plain TeX's `mathstrut` applies a vertical phantom to one token,
and KaTeX groups that token explicitly. KaTeX uses its text and underline
operations for `underbar`. The original Plain TeX format file is included
byte for byte under its per-file copying terms. It is separate from
the TeXbook cited by KaTeX. KaTeX's character parsing uses JavaScript
operations and follows published input syntax.

The [rendering receipt](render-readback.json) records 46 formulas,
276 byte-equal results across HTML, MathML and combined output in display and
inline modes, and two matching parse rejections. It compares the exact KaTeX
npm module with the engine from the bundled Mermaid byte sequence. The scratch
probe inserts one assignment to expose the otherwise private engine and does
not patch a formula or shipping resource.

## Rebuild and inspect the source package

Run the [source assembler](../../tools/prepare_mermaid_ams_offer.py) from the
repository root with the original AMS inputs passed to `--inputs` and the
expanded paths named by [the pinned related-input manifest](package-inputs.json)
in `--related-inputs`. The final archive places the original related packages,
reproduced companions and scope records under `related/`. The assembler checks
the complete list of named LaTeX2e members, the required Mathtools source,
runtime and documentation members, every pinned input, the exact mapped
renderer bytes and the shared source-offer location.

The original Mathtools source describes the installation command
`tex mathtools.dtx`. The [DocStrip receipt](docstrip-readback.json) records
the exact historical DocStrip file from the TeX Live 2017 LaTeX runtime,
and inputs for running it with Tectonic 0.17.0 in Plain TeX mode. Replaying
the unchanged 2018 DTX with that setup reproduces the exact archived Mathtools
style file, along with the installer and driver in the package. The same
setup accepts `colonequals.dtx`. A second run from `mathtools.ins` changes
one empty preamble comment in each output. Source and PDF from the
historical publisher volumes remain separate from these locally generated files.

To regenerate the runtime receipt, pass the shipping Mermaid JS and the
official KaTeX 0.16.47 npm `dist/katex.mjs` to `node render-check.mjs`. This
runs the exact renderer's internal KaTeX entry point in a local Node context
with a small test-only export.

The [font metrics replay](font-metrics/README.md) verifies the additional
Computer Modern, AMSFonts, RSFS and KaTeX measurement inputs. This part
of the same source archive carries their original terms and the Apache
notice for the source-build mapping script.

## Original locations

- [TeX Live 2014 archive](https://ftp.math.utah.edu/pub/tex/historic/systems/texlive/2014/tlnet-final/archive/)
- [TeX Live 2017 archive](https://ftp.math.utah.edu/pub/tex/historic/systems/texlive/2017/tlnet-final/archive/)
- [Original LaTeX base 00readme.txt](https://github.com/latex3/latex2e/blob/314692a855703d284543ebab810148e1e5cbaddc/base/00readme.txt)
- [Mathtools](https://ctan.org/pkg/mathtools)
- [Colonequals](https://ctan.org/pkg/colonequals)
- [Plain TeX](https://ctan.org/pkg/plain)
- [Nccmath and ncctools](https://ctan.org/pkg/nccmath)
- [LPPL 1.3c](https://www.latex-project.org/lppl/lppl-1-3c/)
