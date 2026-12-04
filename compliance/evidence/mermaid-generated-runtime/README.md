# Generated runtime in the Mermaid distribution

The exact bundled Mermaid file still carries helper code from the outer
esbuild bootstrap, 18 generated Jison parsers and lexer runtimes, and six
Webpack prebundles. The original parser package's 3,980 composed positions
and 74 mapped package notices remain in their existing records. These
findings cover additional emitted code and require no renderer changes.

| Runtime | Scope in the checked resource | Notice |
| --- | --- | --- |
| Jison 0.4.18 | 10,422 source-map positions within the parser loop sections across 18 compiled grammars | Original complete MIT terms and Zachary Carter attribution from the npm README. |
| jison-lex 0.3.4 | 17,560 positions in the same 18 grammars before the grammar-owned lexical actions | Original package author and MIT declarations in the exact source and README, accompanied by the corresponding canonical terms. |
| esbuild 0.25.12 | The complete 735-byte outer helper range before the first source mapping | The same authentic MIT text already installed for the parser package runtime. This extends scope to a separate emitted range. |
| Webpack 2.x / 5.x | 664 mapped positions across four 2.x-style and two 5.x-style module bootstraps in six prebundles | The MIT text already covers the same copyright and terms. The screened reference versions do not establish the exact emitting compiler for each package. |

## Jison reproduction

The [publisher transformer](https://github.com/mermaid-js/mermaid/blob/dcb694ddb58dc5ad3502e7e903cac05fd812eac3/.build/jisonTransformer.ts)
takes each original grammar, uses JavaScript module output with token stacks
enabled, and adds Mermaid's export wrapper. The [published outer bundle and
map](https://registry.npmjs.org/mermaid/-/mermaid-11.17.2.tgz) bind the resulting
18 generated grammar inputs to 88,964 generated positions including grammar
tables and actions. The pinned package lock slice selects the same 17 tool
packages with scripts disabled. Rebuilding all 18 grammars from the
publisher's immutable source gave exact per-module output matches against
the paired map's sourcesContent. The receipt distinguishes the template parse
loop and lexer runtime ranges from the larger table/action ranges.

The [Jison 0.4.18 archive](https://registry.npmjs.org/jison/-/jison-0.4.18.tgz)
carries the full terms in its README. The [jison-lex 0.3.4
archive](https://registry.npmjs.org/jison-lex/-/jison-lex-0.3.4.tgz) source and
README separately match [release commit 28aa5ac3](https://github.com/zaach/jison-lex/tree/28aa5ac329310ac74eff0d4259fcf594429134f7)
byte-for-byte. The latter explicitly declares MIT in both places. It lacks a
standalone licence document and a separate copyright line. The scoped notice
includes the declaration and package author and supplies MIT terms, with no
invented historical copyright date.

An initial frozen install rejected unrelated overrides inherited from the full
publisher workspace lock. The replay uses just the exact Jison dependency
closure, without overrides or patches that do not apply to any of its 17
retained records.

## Outer esbuild and nested Webpack

The [publisher build](https://github.com/mermaid-js/mermaid/blob/dcb694ddb58dc5ad3502e7e903cac05fd812eac3/.esbuild/build.ts)
and [build options](https://github.com/mermaid-js/mermaid/blob/dcb694ddb58dc5ad3502e7e903cac05fd812eac3/.esbuild/util.ts)
use esbuild. The root lock selects 0.25.12. A small frozen compiler fixture
emits the same 13 declarations as the measured original and current bytes
`[88, 823)`. Acorn comparison removes only helper-local identifier spelling
and raw token spelling. It retains the AST node kinds, operators, constants,
member names, property keys and binding-use pattern. Controls change
`Object.create`, the namespace marker, and module exports. The initial
extractor selected eight declaration statements, so the namespace-marker control failed
to detect the excluded final declaration. The corrected scope reaches the
complete 13 declarations and ends exactly at the map's first position.

The six Webpack prebundle source strings match their npm archive members.
Package metadata names the Webpack build ranges, and module cache, require
and export statement probes agree with addressed Webpack native templates.
The [2.6.1](https://registry.npmjs.org/webpack/-/webpack-2.6.1.tgz),
[2.7.0](https://registry.npmjs.org/webpack/-/webpack-2.7.0.tgz),
[5.36.1](https://registry.npmjs.org/webpack/-/webpack-5.36.1.tgz) and
[5.37.0](https://registry.npmjs.org/webpack/-/webpack-5.37.0.tgz) archives carry the
same MIT notice text already installed for the existing Webpack reference.
The two older archives differ only in CRLF endings. This adds specific
prebundle scope to a retained notice. Exact historical tool versions and
full bootstrap body reproduction for these six are outside this packet.

## Verification

```sh
python3 compliance/evidence/mermaid-generated-runtime/verify.py
python3 compliance/evidence/mermaid-generated-runtime/verify.py --replay-maps /path/to/original-npm-capture
```

The historical receipt remains pinned. The current resource must match both
the checked-in runtime inventory and the exact remedy replay against the
same publisher bundle. Both paths compare the original outer helper byte
range and notices.

For the map replay, the capture must contain the original `mermaid.min.js`
and its `mermaid.min.js.map`. For Jison reproduction, copy the lock and
`check-jison.cjs` into an owned replay folder next to a folder named
`grammars`. Save each original grammar from the pinned source commit as
`<name>.jison` and its map sourcesContent as `<name>.expected`. Add package
metadata with private true and an exact `jison` dependency of `0.4.18`.
Run `pnpm install --frozen-lockfile --ignore-scripts` and
`node check-jison.cjs`. The archived replay used Node 26.11.1 and pnpm 11.25.0.

For the esbuild fixture, use the verified native binary, fixture sources
and the existing pinned Acorn module. The emitter options are
`--bundle --minify --keep-names --platform=browser --format=iife` and
`--global-name=__esbuild_esm_mermaid_nm["mermaid"]`. Run `compare.mjs` with
the installed resource, original resource and compiled fixture as inputs.
The [receipt](scope.json) binds the results and tool identities.

The audit supports these scoped attributions. It leaves the final installed
notice and artifact checks open. It does not establish the original
Webpack execution or a complete audit of all third-party authored fragments.

## Complete Webpack shells and Babel follow-up

The [Webpack replay](webpack-bootstrap/README.md) binds every bootstrap
shell, factory wrapper, module-table and external bridge to a complete
generated reference. The 1,595 emitted map positions all survive the
existing Mermaid splices. The modern publisher lock context differs
from its matching emitter reference, so both records remain visible.

The [Babel replay](babel/README.md) matches 22 Babel 6 and 18 Babel 7
retained helpers to their pinned templates. Its mapping receipt binds
979 and 749 emitted positions respectively. The complete original MIT
notices accompany the shipped code.

The [Cytoscape replay](cytoscape/README.md) rebuilt all 1,108,285 input
bytes and then classified all 114,954 emitted map positions. The notices
cover its CommonJS plugin helpers and the nested Lodash, Heap, gl-matrix
and CPython inputs. The verified CSS, runtime resource and renderer bytes
stay pinned.

## Graphlib initializers in Dagre

The [initializer receipt](graphlib-initializers.json) traces all 74 outer
mappings for eleven Graphlib sources from `dagre-d3-es@7.0.14`, including
the priority queue and Prim's algorithm. All eleven source texts match the
exact members in the [pinned package](https://registry.npmjs.org/dagre-d3-es/-/dagre-d3-es-7.0.14.tgz).
The archive SHA-256 is `488d146fc076978029da937a54628f840dbbcb48e6f95ea79e6c58cc384fe157`.
The checked-in Dagre MIT notice, including the original Graphlib credit,
matches the package's complete licence.

The mapped spans contain module initializers. For the priority queue the
initializer has only a strict-mode directive. Prim's initializer calls
the queue and Graph module initializers. Neither span contains its cited
textbook algorithm body. Dijkstra and Floyd–Warshall retain initializers
with import or interoperability setup. These mapped spans contain no
Dijkstra or Floyd–Warshall algorithm bodies. The first following mapping adjoins each
initializer, and the reviewed Mermaid splices preserve the exact bytes
at the relocated offsets in the current resource. The reviewed successor
digest binds those observations to the exact bundle. This finding concerns
the Mermaid distribution. D2's separate Graphlib input has its own review.
