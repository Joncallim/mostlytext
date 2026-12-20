# Mermaid js-yaml 4.3.3 and lodash-es 4.18.1 refresh — 13 December 2026

## Owner summary

The Mermaid 11.17.2 bundle carried two older libraries that the weekly
advisory check flags: js-yaml 4.3.0 (two denial-of-service advisories) and a
lodash-es 4.17.23 copy inside Mermaid's prebuilt parser (two lodash advisories).
This change moves both to their fixed releases without changing Mermaid itself.

- **js-yaml 4.3.3:** only two of the 26 bundled js-yaml files changed between
  4.3.0 and 4.3.3. The changed functions (merge-key budget, sequence-key limits,
  binary-key refusal and the ordered-map duplicate check) are spliced into the
  shipped bundle from the 4.3.3 sources, word for word, through the existing
  offline patcher. The other 24 files are byte-identical in both releases.
- **lodash-es 4.18.1 (parser copy):** no bytes change. All 227 lodash-es files in
  the parser are byte-identical in 4.18.1 except `compact.js` and
  `_setCacheHas.js`, which differ only in comments and minify to the same code
  with esbuild 0.25.12, the compiler that built the parser. The shipped code is
  therefore exactly what 4.18.1 produces, and the inventory now records it so.
  Neither of the two lodash advisories' functions (`_.unset`/`_.omit`/`_.pullAt`
  and `_.template`) is in this copy.

Mermaid reads front matter and node metadata with js-yaml's JSON schema, so
the merge and ordered-map paths were not reachable from diagrams. The fix is
still applied so the shipped code matches a fixed release.

Not covered: KaTeX 0.16.47 inside Mermaid (GHSA-238p-pmpm-9mq7) is fixed only
in KaTeX 0.18.2, outside Mermaid 11's `^0.16.47` range. It stays open for an
owner decision (Mermaid 12, a full bundle rebuild, or a risk decision). The
published Mermaid source map is left as it is; it is the record of the npm
artifact and still names the historical versions.

## Records

- [refresh.json](refresh.json) binds every mapped module of both packages to the
  reviewed [module map](../mermaid-11.17.2/module-notice-map.json), records the
  4.3.3 and 4.18.1 archive and registry digests, and names the two splices.
  `compliance/tools/install_mermaid_notices.py` pins it and projects the two
  inventory rows from it.
- The splice recipes are [yaml-merge-keys.js](../mermaid-remedies/yaml-merge-keys.js)
  (js-yaml 4.3.3 `lib/loader.js` lines 19–20 and 377–492) and
  [yaml-omap.js](../mermaid-remedies/yaml-omap.js) (`lib/type/omap.js` lines 8–35).
  The patcher binds them to the bundle's module-local helper names. Both
  replaced ranges map only to js-yaml 4.3.0 `lib/loader.js` and
  `lib/type/omap.js` in the published source map.

## Verification

| Check | Result |
|---|---|
| Patcher replay from the pinned npm bundle | Reproduces the shipped file, SHA256 `c5a6f27c…b585` |
| `node compliance/evidence/mermaid-remedies/test-remedies.cjs` | New merge-budget, key-limit, binary-key and omap controls pass |
| [replay/yaml-diff.cjs](replay/yaml-diff.cjs): bundled loader vs reference js-yaml, 16 documents × 3 option sets | Previous bundle: identical to 4.3.0, 11 differences from 4.3.3. New bundle: identical to 4.3.3 |
| [replay/render-diff.cjs](replay/render-diff.cjs): previous vs new bundle in jsdom | Flowchart with front matter, sequence, node-metadata flowchart and state diagram SVGs byte-identical (pie needs a browser) |
| `python3 -m unittest discover -s compliance/tests` | 452 tests OK |

The two replay scripts need jsdom (set `JSDOM_PATH`), the npm Mermaid 11.17.2
bundle and the js-yaml archives, so they are not part of offline CI. Native
WebKit rendering is covered by the normal macOS CI lanes on this change.
