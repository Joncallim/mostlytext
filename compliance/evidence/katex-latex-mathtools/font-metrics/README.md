# KaTeX glyph metrics in Mermaid

The pinned KaTeX 0.16.47 source archive contains the generator and the
matching unmodified TrueType inputs. The renderer includes the generated
JavaScript metrics. Its fontMetricsData values are verified against the
publisher module and the active compiled Mermaid object.

Extract upstream/katex-source.tar.gz at the top level of the source
package and enter its KaTeX source directory. The generator scripts are
under src/metrics, and the TrueType inputs are under fonts. Run the
original build recipe from src/metrics with Perl JSON 4.02 and
FontTools 4.21.1. Supply kpsewhich with the pinned TeX Live 2017
TFM collection using the exact members of the related/original/font-metrics
archives listed in [the replay receipt](source-replay-inputs.json). Each
archived generator and TrueType file is checked against its inner digest.
The script loads 13 Computer Modern metrics, three AMSFonts metrics and one
Ralph Smith Formal Script metric. The recorded result starts with 1,972
mapped glyphs and adds or adjusts 66 rows using the original KaTeX
TrueType inputs. The final 2,038 rows have five fields each across 18 font
families. The FontTools reference wheel used in the offline replay has
SHA-256 3e990e6de10c2d708fa79f1d0d93022d7e5fae1ff8cb94f69ee8d916e2512df8.

To set up the isolated replay, obtain the FontTools wheel from
[PyPI](https://pypi.org/project/fonttools/4.21.1/#files), verify its SHA-256
above, install it into a dedicated environment, and use that interpreter
for the original script chain. Extract the 17 listed TFM files to one
directory. Use the standard kpsewhich with TEXFONTS set to that directory,
or a local executable that returns the exact path when given a TFM filename.

    perl mapping.pl | python3 extract_tfms.py | python3 extract_ttfs.py |
      python3 format_json.py --width > fontMetricsData.rebuilt.js
    node /path/to/related/font-metrics/read-distributed-metrics.mjs /path/to/mermaid.min.js \
      /path/to/fontMetricsData.rebuilt.js /path/to/katex.mjs

The reproducible output matches KaTeX's src/fontMetricsData.js byte for
byte. The JavaScript test exposes the private compiled metrics table in
a scratch VM and compares every value. A local corruption control changed
one field while preserving downstream test access and was refused.

The source offer includes the unchanged historical font metric inputs
and their terms. The 20 original KaTeX TrueType files remain in the
upstream KaTeX archive with their original name table metadata. The
source-build mapping script marks its adaptation of MathJax-dev's
makeFF as Apache-2.0. The exact comparison records 816 lines in
unchanged blocks of at least five lines. The copying revision remains
undetermined. The full Apache licence and the scoped modification credit
accompany the KaTeX source package.

- [KaTeX metrics source and generator](https://github.com/KaTeX/KaTeX/tree/878a61be7743a8ec4ee725b0b5efa810b5167c79/src/metrics)
- [MathJax generator reference](https://github.com/mathjax/MathJax-dev/blob/c385ab91ea8839ca30319b3ec9e746e1c817a92f/fonts/OTF/TeX/makeFF)
- [Computer Modern](https://ctan.org/pkg/cm)
- [AMSFonts](https://ctan.org/pkg/amsfonts)
- [Ralph Smith Formal Script](https://ctan.org/pkg/rsfs)
