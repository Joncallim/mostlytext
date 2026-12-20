# KaTeX option and macro handling in Mermaid

20 December 2026 · [GHSA-238p-pmpm-9mq7](https://github.com/advisories/GHSA-238p-pmpm-9mq7)

KaTeX 0.16.47 can read inherited values when processing renderer options,
setting metadata and macro definitions. The advisory assumes another source
can supply those values. The bundled module failed the inherited-option
control below. That observation alone establishes no path from a Markdown file
to prototype pollution in MostlyText.

Mermaid 11.17.2 selects KaTeX `^0.16.47`. The first fixed upstream release,
0.18.2, falls outside that range. This distribution backports the
[upstream checks](https://github.com/KaTeX/KaTeX/commit/0adf7e77db6915d991803b29699f82b1ccf8d4f4)
to the existing module. Both the dependency inventory and the scanner still
identify KaTeX 0.16.47.

## Scope and attribution

The two [recorded spans](spans.json) map only to source 67 in the
[Mermaid npm archive](https://registry.npmjs.org/mermaid/-/mermaid-11.17.2.tgz).
Using `source_map_evidence.mapped_positions` on the paired bundle and map gave
the following results. Offsets are half-open byte ranges in the npm bundle.
Line numbers refer to the published KaTeX `dist/katex.mjs`.

| Recipe | Original byte range | Map positions | Lines | Change |
|---|---|---:|---|---|
| [Settings](katex-settings.js) | [249724, 249923) | 57 | 250–260 | Only own options, defaults and processors apply. |
| [Namespace](katex-namespace.js) | [480847, 481666) | 165 | 13622–13704 | Lookups, undo and group restoration use own entries. Preserve local and global scope. |

The recipes adapt [Settings.ts](https://github.com/KaTeX/KaTeX/blob/0adf7e77db6915d991803b29699f82b1ccf8d4f4/src/Settings.ts)
and [Namespace.ts](https://github.com/KaTeX/KaTeX/blob/0adf7e77db6915d991803b29699f82b1ccf8d4f4/src/Namespace.ts)
to plain JavaScript. The [patcher](../../tools/patch_mermaid_remedies.py)
binds them to the original local identifiers. The old namespace constructor,
error handling for an unbalanced group, null deletion behavior and defaults
are retained. The [MIT license at the fix](https://github.com/KaTeX/KaTeX/blob/0adf7e77db6915d991803b29699f82b1ccf8d4f4/LICENSE)
is byte-identical to the [bundled notice](../../licenses/mermaid-package-katex-0.16.47--1.txt)
for Khan Academy and other contributors. These spans do not modify TeX macros,
font tables, the AMS source offer or the distribution notice.

| Input or output | SHA-256 |
|---|---|
| Mermaid 11.17.2 npm tarball | `6ad2f42c3fc26bbf9e45cbb6d11898972573ea52b33a5f4ff51952899f950ffd` |
| Original minified file | `581ed7d74bd9048d0e3a91363927d72ef22942d7722546b27f7cc29e35390eb8` |
| Original map | `43cd977e8e0f351d6c47d31302c564f1c21fdc1e0be0d9e46370ee5e23cea004` |
| KaTeX module in map | `09a78a9812d1e7d3ace85033512e6a450127b9554ef281b4b6567408694c6e36` |
| Upstream Settings.ts | `3aaff892c4bc75195b3607176d41a1de682e7e01f10f85c9d451d247c4fd9f80` |
| Upstream Namespace.ts | `ea3e7f8e0aa100c5639120ad4590b7ff7a9592afca8a766badc1f59dfaab4f43` |
| Upstream and distributed MIT license | `766ccc1f306c885aa45542a9846bbd0a505b27a0374f146778171c2254ce18e3` |
| [Prior distribution](https://github.com/Joncallim/mostlytext/blob/62c69050dd493f8ec6f4012e509239d9aa6877e2/MacDown2/Packages/MacDownKit/Sources/DiagramRendering/Resources/mermaid.min.js) | `c5a6f27ce82ed4e5f31dd9f053c55664332eff0499f4d067ba7cff168625b585` |
| Patched distribution | `a0ac2c6e4db4a1a3e4ef6b37a4ba99b0e50ac0381320fbad962fa26d219d30b6` |

## Reproduction

From the repo root, use the extracted npm bundle as `UPSTREAM` and a copy of
the prior distribution as `PREVIOUS`. For the last optional comparison, set
`JSDOM_PATH` to a local jsdom 27.4.0 installation. The other checks use the
standard libraries of Node and Python.

```sh
python3 compliance/tools/patch_mermaid_remedies.py --upstream "$UPSTREAM"
node compliance/evidence/mermaid-remedies/test-remedies.cjs
node compliance/evidence/mermaid-remedies/test-katex.cjs "$PREVIOUS"
python3 -m unittest discover -s compliance/tests -p test_osv_watch.py
node compliance/evidence/mermaid-js-yaml-lodash-refresh/replay/render-diff.cjs \
  "$PREVIOUS" MacDown2/Packages/MacDownKit/Sources/DiagramRendering/Resources/mermaid.min.js
```

The first run on the prior distribution returned `true` for inherited trust
where the default must be `false`. The patched module passed that check,
settings metadata, macro lookup, nested restoration and global writes.
All 12 clean rendering comparisons matched byte for byte across MathML and
combined HTML/MathML. The test exposes the actual module in memory only.

The first jsdom comparison lacked `structuredClone` for pie on both sides.
The replay now supplies that API and a MathML capability marker, rejects
render errors and checks that both math diagrams contain MathML. Seven SVGs
matched byte for byte with stubbed geometry. This does not verify WebKit
layout, the signed Quick Look worker or installed-app behavior.

The [source-offer regression](../../tests/test_mermaid_remedies.py) translates
the historical npm byte offsets through all 29 replacements and verifies all
10 AMS and 10 related LaTeX/Mathtools ranges against their published hashes.
The original archive receipts remain tied to the original distribution.
The [TeX replay](../katex-latex-mathtools/render-check.mjs) compared the patched
resource with the 0.16.47 publisher module. All 276 outputs from 46 fixtures
were byte-identical and both error cases matched, reproducing the
[recorded readback](../katex-latex-mathtools/render-readback.json).
The [metrics replay](../katex-latex-mathtools/font-metrics/read-distributed-metrics.mjs)
matched all five fields for 2,038 glyphs against the publisher module and
`src/fontMetricsData.js` from [KaTeX 0.16.47](https://registry.npmjs.org/katex/-/katex-0.16.47.tgz).

The [OSV check](../../tools/osv_watch.py) still queries the published version.
Its live KaTeX lookup returned the single advisory above. It classifies this
fix separately from owner acceptances only for the exact package selection,
inventory and shipped bytes. The tests keep missing or altered bytes, a stale
binding, another copy and other advisories open. Review the backport whenever
the Mermaid bundle changes.
