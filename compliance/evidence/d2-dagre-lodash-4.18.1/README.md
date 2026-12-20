# Lodash 4.18.1 in D2's Dagre (browser build)

## Owner summary

D2 lays out Dagre diagrams with an embedded copy of the Dagre JavaScript
library, which bundles 238 Lodash 4.17.15 modules. Five Lodash advisories
apply to 4.17.15 (GHSA-29mw-wpgm-hmr9, GHSA-35jh-r3h4-6jhm,
GHSA-p6mc-m468-83gw, GHSA-r5fr-rjxr-66jc, GHSA-xxjr-mmjv-4gpg). This change
refreshes the Lodash code inside the browser renderer `d2.wasm` to 4.18.1.
Diagram output is unchanged: every fixture renders to byte-identical SVG.

The native Quick Look archive (`libd2.a`) embeds the same Dagre script and is
not rebuilt here, because that build needs Apple clang on a Mac. Until it is
rebuilt with `dagre-lodash.patch`, the inventory keeps a separate 4.17.15 row
(`d2-js-lodash`) for it, so the dependency advisory check still reports the
five advisories. The browser module is now `d2-browser-js-lodash` at 4.18.1.

| | Before | After |
|---|---|---|
| Lodash in browser Dagre | 4.17.15 | 4.18.1 |
| `dagre.js` SHA-256 | `4508e073…` (277,242 bytes) | `60519ef8…` (278,910 bytes) |
| `dagre.js.br` SHA-256 | `edd88807…` | `da054eab…` |
| `d2.wasm` SHA-256 | `35cfcf35…` | `5ecaa32d…` |

## What changed in the script

Of the 238 Lodash module bodies, 229 are identical in 4.18.1. Nine changed and
are replaced with their 4.18.1 sources: `_baseClone`, `_baseOrderBy`,
`_baseSet`, `_equalArrays`, `_equalObjects`, `_setCacheHas`, `filter`,
`sortBy` and `toNumber`. The 4.18.1 `toNumber` needs two modules that 4.17.15
did not have, `_baseTrim` and `_trimmedEndIndex`; they are appended as
Browserify modules 289 and 290. Every existing module keeps its number, and
`_baseClone` and `_baseOrderBy` gain dependencies on modules already in the
bundle (`keysIn`, `_baseGet`, `isArray`).

The replacement follows Dagre's own build. `uglify-js` 3.6.0 (the version in
Dagre 0.8.5's lockfile) with `--comments '@license'`, as in Dagre's Makefile,
reproduces the publisher `dist/dagre.min.js` byte for byte from
`dist/dagre.js`. The tool makes the Lodash changes in the readable
`dist/dagre.js`, minifies it the same way, checks that every unchanged module
comes out identical and that D2 never edited the modules being replaced, then
splices only those module segments into D2's reviewed script. D2's own Dagre
edits (the replacement queue, the trimmed Graphlib algorithms and the comment
corrections) are untouched.

## Files

- `../../tools/refresh_d2_dagre_lodash.py`: the generator. It checks the
  integrity of every input package and the pinned predecessor script.
- `refresh.json`: its receipt: module numbers, paths, before and after
  source hashes, dependency maps and the output hashes.
- `dagre-lodash.patch`: the source change to
  `d2layouts/d2dagrelayout/dagre.js` for the next source-offer revision.
- `verify-layouts.cjs` and `layouts.json`: 960 Dagre layouts (60 graphs,
  four directions, two acyclicers, with and without clusters, three rankers)
  from the old and new scripts compared as JSON. No differences.
- `successor.json`: the build receipt, structure of the new module and the
  fixture comparison.
- `errno.json`: the retained Native Client error-table function in the new
  module (unchanged source; new code hash because data moved by 352 bytes).

## Reproduce

1. Prepare the revision 9 browser inputs and Go 1.27.5 build exactly as
   `../d2-browser-go-1.27/README.md` says. With `go-mod.patch` applied,
   `build-wasm-linux.sh` gives the shipped predecessor `35cfcf35…`.
2. Download `dagre-0.8.5.tgz`, `uglify-js-3.6.0.tgz` (with `commander`
   2.20.3 and `source-map` 0.6.1), `lodash-4.17.15.tgz` and
   `lodash-4.18.1.tgz` from registry.npmjs.org.
3. `python3 -I refresh_d2_dagre_lodash.py d2-source/d2layouts/d2dagrelayout/dagre.js dagre-0.8.5.tgz uglify-js-3.6.0.tgz UGLIFY/bin/uglifyjs lodash-4.17.15.tgz lodash-4.18.1.tgz sha512-dMInicTPVE8d1e5otfwmmjlxkZoUpiVLwyeTdUsi/Caj/gfzzblBcCE5sRHV/AsjuCmxWrte2TNGSYuCeCq+0Q== 4.18.1 OUT`
   (or apply `dagre-lodash.patch`), and copy `OUT/dagre.js` and
   `OUT/dagre.js.br` into `d2-source/d2layouts/d2dagrelayout/`.
4. `build-wasm-linux.sh` gives
   `5ecaa32d3ebc72014dcb593ac2b8f983dae6f03df640460f93d46d2b129accbf`
   (two identical builds).

## Fixture result

`../d2-browser-go-1.27/compare-browser.cjs` compiled and rendered the 31
fixtures with the old and new modules in ELK, Dagre, sketch-ELK and
sketch-Dagre modes. All 124 renders produced identical compiled JSON and
byte-identical SVG, with no errors.

## Not covered here

- The native Quick Look archive. Rebuild it on a Mac from the revision 9
  native recipe with `dagre-lodash.patch` applied; `d2-js-lodash` can then
  move to 4.18.1 and the two rows can merge.
- A source-offer revision. The inventory's existing release-blocking open
  item now also names this patch.
- Lodash 4.18.1 has not been reviewed beyond the modules Dagre uses.
