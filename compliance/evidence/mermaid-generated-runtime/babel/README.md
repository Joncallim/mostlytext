# Babel generated code present in Mermaid

The exact shipped Mermaid bundle contains 40 positive-mapped Babel helper bodies.
Both original MIT notices apply to these particular helper families. The
Babel compiler packages are reference inputs. The rendered diagram package
contains the emitted helpers.

Babel 6 accounts for 22 helper bodies and 979 mapped positions within four of
the six inspected layout and CoSE bundles. All six exact publisher lockfiles
select Babel 6.26.3 and `babel-helpers` 6.24.1. The five used templates match
the [6.24.1 npm source archive](https://registry.npmjs.org/babel-helpers/-/babel-helpers-6.24.1.tgz).
The comparison removes source locations and token spelling, unwraps a single
expression used in a for-loop block, and compares an emitted declaration to
the anonymous function template. The notice comes from the immutable
[Babel source revision](https://github.com/babel/babel/blob/f8da5e345798c8a5db98302bfbc2621187b0d4ac/LICENSE).

The first 18 functions in Cytoscape 3.34.0, including dependencies of its
publicly named helpers, match [@babel/helpers 7.29.2](https://registry.npmjs.org/@babel/helpers/-/helpers-7.29.2.tgz)
and account for 749 mapped positions. Cytoscape's immutable
[package lock](https://github.com/cytoscape/cytoscape.js/blob/22716bfb75834b56fa6679648b0abb06f4ae691c/package-lock.json)
selects that exact helper package. Its npm MIT text is distributed in full.

Three generated-source differences correspond to the actual call sites.
All references were verified as direct calls with the expected argument
count and their bound names were checked. Eight class calls omit the static
properties collection. Fourteen iterator calls omit the array-like option.
The sole primitive-conversion call always uses literal string mode. That
makes the observed second-argument fallback and numeric conversion branches
inapplicable. The comparison also expands the literal boolean spellings
`!0` and `!1` and accounts for Rollup's single renamed define-property
helper. All other function-body AST statements match.

The first comparison exposed the extra loop braces in the Babel 6 output.
A following comparison exposed the primitive-conversion differences, which
were explicitly bound to the sole call. The final proof validates all 40
functions and refuses a matched coordinate if it falls within a current
Mermaid splice. No renderer bytes, third-party build configuration or runtime
dependencies change.

## Replay

Make the previously verified Acorn 8.19.0 module available one directory
above this replay as `acorn.mjs`. Install local reference tools with
`npm ci --ignore-scripts --no-audit --no-fund`. The compiler package is used
as an owned comparison tool and does not ship.

```sh
node compare.mjs /path/to/mermaid.min.js.map /path/to/babel-helpers/lib/helpers.js > /tmp/babel-bodies.json
cmp body-compare-final.json /tmp/babel-bodies.json
python3 bind-mappings.py /path/to/mostlytext /path/to/npm-capture /tmp/babel-bodies.json > /tmp/babel-map.json
cmp mapping-final.json /tmp/babel-map.json
```
