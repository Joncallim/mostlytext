# D2 fonts embedded in exported diagrams

Four [fixed inputs](fixtures.json) exercised the exact bundled browser worker
and WASM and the arm64 and x86_64 libraries statically linked by Quick Look.
The [receipt](receipt.json) binds the fixture bytes, each SVG and each
embedded WOFF to their SHA-256 digests.

| Fixture | WOFFs per renderer | Coverage |
| --- | ---: | --- |
| Historical text and code | 4 | Prior reference with accented text and a CJK label |
| Markdown and code | 7 | Sans regular, semibold, bold and italic, plus mono regular, bold and italic |
| Mono labels | 3 | Plain and bold mono styling and the shared sans bold style |
| Sketch | 3 | Fuzzy Bubbles regular, bold and the regular face used for italic |

The 51 embedded fonts have identical bytes on all three renderer paths for
each fixture and style. Both native SVGs also match byte for byte per fixture.
The verifier checks that the name records are identical to each final,
overlaid input TTF, including copyright, licence and licence URL. It checks
each PostScript identifier and requires a nonempty, strict subset of the
source cmap. All Adobe-derived emitted identifiers use the 'Mostly' names.
The scoped CSS aliases contain the diagram ID and the style. The sketch
fonts retain the Fuzzy Bubbles credits and licence. The shipped package
also carries the OFL notices for the source fonts.

SIL's [OFL FAQ on embedding and redistribution](https://openfontlicense.org/ofl-faq/)
permits document-specific embedding. Because the SVG data URIs are extractable,
this check applies the naming and attribution controls for redistributed
font data as well. It verifies the bytes emitted by these fixtures.
Installed rendering, the signed app's licence UI and the final Preview,
Export and Quick Look checks remain release prerequisites.

## Replay

Run [replay.sh](replay.sh) from the matching MostlyText repository checkout
with the final D2 source's overlaid `d2renderers/d2fonts/ttf` directory and a
new output directory. The source-only package contains the fixtures and
receipt. Replay also needs the exact browser resources and universal native
library from the repository. The script verifies these digests, links the
same bridge once per architecture and writes the SVGs and receipt.
The replay used Xcode 26.6 (17F113), Node 26.11.1 and FontTools 4.61.1 on
macOS arm64 with Rosetta. The browser worker's only fetch was the local WASM.
The native tool calls the bridge directly and does not launch a GUI app.

The first draft of the Markdown fixture used a reserved keyword as a node
ID. Both the browser compiler and native bridge rejected it. The next
draft also changed the style key and was rejected. Renaming the node while
preserving `style.italic` corrected the fixture. Neither rejection involved
font handling. Their original fixture manifests have SHA-256
`fdb91f5fd81ef9c3d9980fccec150382b1b892677505f90f67aa5c04151c84d1` and
`26ff3e68a12b2ce3a0facf70f5a6ddc65c3755048603d0eaa024ae3faa5e4c3e`.
