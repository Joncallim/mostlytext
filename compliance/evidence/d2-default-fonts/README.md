# Default diagram fonts in D2

This page and its exact-byte reader record the predecessor of the
[default font name remedy](../d2-font-name-remedy/README.md). The current
browser and native builds use renamed versions of the five differing
Adobe-derived TrueType faces. The original inputs below remain pinned for
reproduction and comparison.

The D2 browser WebAssembly embeds the ten exact Brotli font payloads from the
pinned D2 source. The arm64 and x86_64 native Quick Look slices each contain
one copy of each corresponding encoded payload and TrueType file. The audit
also distinguishes these families from the separate Chroma Liberation Mono.

[The font record](fonts.json) lists the exact names, vendor terms, versions,
file digests and source comparisons. The app now reproduces the full publisher
OFL notices. Fuzzy Bubbles carries no Reserved Font Name in its published
licence. Regular and Semibold Source Code Pro and Semibold Source Sans Pro
match their selected Adobe TrueType references byte for byte. The five other
Adobe faces differ and still identify as Source. Some have fewer glyphs. The
comparison does not establish where those changes were made or whether another
original Adobe build matches those bytes. The current build applies the name remedy to the five differing TrueType faces.

The first offline check assumed Chroma's Liberation Mono would appear in the
generated code diagram's SVG. It did not. The actual code fixture emits
document-sized Source Code Pro Regular and Bold WOFFs with the Source names
and OFL metadata. Keep exported document subsets distinct from unmodified
font conversion and from the full files supplied inside the app. The former
has a separate embedding analysis under
[SIL OFL FAQ sections 1.11 and 1.12](https://openfontlicense.org/ofl-faq/).
The separate browser metric comparison of the official Liberation Mono TTF
against its unchanged-table WOFF matched width and glyph bounds on six
strings; it does not demonstrate the font used in the ordinary code SVG.

Run `python3 compliance/evidence/d2-default-fonts/verify_fonts.py
/path/to/d2-source-581c9109.tar.gz` to recheck the font set against the pinned
source and both predecessor renderer inputs in the pre-remedy checkout.
