# Complete Webpack bootstrap comparison

All six retained bootstraps are accounted for by generated Webpack
references under the MIT terms already distributed. The verified shapes
include the UMD import branches, cache and require operations, generated
startup, module table container, module factory wrapper forms and external
bridges. Application-specific module bodies are omitted from the comparison.
The full external bridge is compared. An entry ID may differ only after each
value is verified against its actual table. The only renamed binding is the
generated external UMD parameter. Other shapes, property names, branch tests,
require arguments, strings and operations remain in the compared ASTs.

Four older packages match Webpack 2.7.0, the same version found in each
publisher lockfile. The modern CoSE and fCoSE lockfiles say 5.75.0.
That version's first fixture emitted an arrow UMD factory, while the published
prebundles contain ordinary function factories. The complete modern bootstrap
shells match 5.37.0 using the styles in the publisher configuration. The
published development ranges admit those versions. The exact historical
commands and emitters are unattested. Both reference builds carry the same
MIT text and attribution as the existing notice, with CRLF in the older
archive. No renderer code changed.

The original npm map binds 1,595 generated positions to the compared scopes
across all six packages: 1,062 bootstrap and UMD positions, 477 factory-wrap
positions, 28 module-table positions and 28 external bridge positions. The
source-map replay first regenerates the entire shipped resource from exactly
the original npm payload and documented splices. It rejects any accepted
bootstrap position whose emitted coordinates fall in a splice. The remaining
45,128 positions in the six package source strings map to their actual module
bodies and fall outside this generated-bootstrap comparison.

[The provenance receipt](provenance.json) identifies the original package
manifests and immutable upstream build configuration. [The AST record](ast-final.json)
identifies all six raw source/compiler outputs and normalized comparisons.
Twelve controls reject altered exports and invalid launch IDs across all six
cases. [The mapped receipt](mapping-final.json) binds those scopes to the
actual bundled and historical resources.

## Replay

Place the verified Acorn 8.19.0 module one directory above these scripts under
the name `acorn.mjs`. Install the exact Webpack versions in the supplied
reference package with scripts disabled. The recorded replay used Node
26.11.1, npm 11.20.0, and obtained the reference JavaScript without executing
its generated fixture bundles. The independent compiler fixture is tiny and
does not install any of the six target libraries.

```sh
npm install --ignore-scripts --no-audit --no-fund
NODE_OPTIONS=--openssl-legacy-provider node build.cjs --early
node compare.mjs /path/to/mermaid.min.js.map fixtures-early > /tmp/bootstrap-ast.json
cmp ast-final.json /tmp/bootstrap-ast.json
python3 bind-mappings.py /path/to/mostlytext /path/to/npm-capture /tmp/bootstrap-ast.json > /tmp/bootstrap-map.json
cmp mapping-final.json /tmp/bootstrap-map.json
```

The original npm capture must contain `mermaid.min.js` and its map from the
same registry archive. Running the fixture without `--early` exercises
the two locked 5.75.0 variants, which the current full comparison rejects
at the UMD function shape.
