# Exact Cytoscape prebundle source and runtime

Cytoscape 3.34.0's 1,108,285-byte `dist/cytoscape.esm.mjs` matches exactly
when generated from [publisher Git revision
22716bfb](https://github.com/cytoscape/cytoscape.js/tree/22716bfb75834b56fa6679648b0abb06f4ae691c)
with its frozen npm lock and ESM build, version set to `3.34.0`. The original
Mermaid map embeds the exact same input. A companion compilation with source
maps preserves the entire file and adds only the source-map URL comment.

A composition through that map accounts for all 114,954 outer references.
It includes 108,114 own-source mappings, 2,875 Lodash CommonJS mappings
across 65 files, 971 Heap mappings, and 647 gl-matrix mappings. Direct AST
and source template comparisons account for 1,173 CommonJS plugin positions
and 749 Babel 7 positions. The remaining 419 closing delimiters, four
Cytoscape banner positions and two uninitialized bindings are recorded
explicitly. The verifier refuses any unexpected unassociated position.

The exact locked npm archives establish Heap 0.2.7, gl-matrix 3.4.3,
Lodash 4.18.1 and the CommonJS plugin 28.0.2 and supply their MIT terms.
Lodash CommonJS's full text equals the installed lodash-es 4.18.1 notice.
The plugin template comparison covers its two generic helpers, the cache,
initialization and return scaffold of all 67 lazy wrappers, the five emitted
import proxies, and the Heap module and wrapper facilities. The Babel 7
helper comparison is preserved in the separate Babel receipt.

## Heap's Python source

The earliest port dates to March 2012. Python 2.7.2 predates it and contains
matching operations in `heapq.py` and `bisect.py`. The ordered cross-language
probes cover push, pop, replace, push/pop, heapify and the two sift operations.
The binary insertion procedure also matches, alongside its distinctive
docstring. The review identifies applicable earlier source and the published
port, with no claim that this exact CPython revision was originally copied.
The notice preserves the complete historical Python terms, authors' heapq
credit and the actual modifications. CoffeeScript 1.8.0 regenerates the
installed Heap library from its published preferred source byte for byte.

## Replay

Use an owned scratch checkout of the exact Cytoscape revision. The artifact
contains no owner data. The replay does not use the app or execute the
produced JavaScript. Install the exact tools and produce both ESM variants:

```sh
npm ci --ignore-scripts --no-audit --no-fund
VERSION=3.34.0 FILE=esm npm run build
cp build/cytoscape.esm.mjs /tmp/cytoscape-exact.mjs
VERSION=3.34.0 FILE=esm ./node_modules/.bin/rollup -c --sourcemap
```

Make the pinned Acorn 8.19.0 module available one directory above these replay
scripts as `acorn.mjs`. Run the helper and map checks using the exact package
files, original Mermaid npm artifact and its map:

```sh
node scope-rollup.mjs /tmp/cytoscape-exact.mjs /path/to/cytoscape/node_modules/@rollup/plugin-commonjs/dist/es/index.js > /tmp/cytoscape-commonjs.json
cmp rollup-scopes-final.json /tmp/cytoscape-commonjs.json
python3 compose-runtime.py /path/to/mostlytext /path/to/mermaid-npm-capture /path/to/cytoscape /tmp/cytoscape-commonjs.json ../babel/body-compare-final.json > /tmp/cytoscape-map.json
cmp cytoscape-runtime-complete.json /tmp/cytoscape-map.json
python3 compare-heap.py /path/to/cytoscape/node_modules/heap/src/heap.coffee /path/to/cpython/Lib/heapq.py /path/to/cpython/Lib/bisect.py > /tmp/cytoscape-heap.json
cmp heap-origin.json /tmp/cytoscape-heap.json
```

The source snapshot and package identities are pinned in
[the provenance receipt](provenance.json). The complete signed application,
installed notices, source locations and native behavior have separate
release verification requirements.
