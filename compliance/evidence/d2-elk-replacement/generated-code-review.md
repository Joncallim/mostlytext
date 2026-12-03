# Generated code in the controlled ELK worker

The shipped browser and Quick Look workers use the exact ELK worker
`9cfdc0f2318b646b7e37f7bb96c961ceacf57e882b85ee9489bdaf52b6417469`.
Its 562-byte wrapper is reproduced from the EPL-2.0
`NodeJsModuleLinker.java` in elkjs. The GWT fragment is 1,508,771 bytes.

## Compiler source coverage

The ordinary GWT report identifies outer class owners. The detailed
`-XenableJsonSoyc` report also identifies sources behind inlined code and
emulated runtime data. Its reporting build reorders top-level JavaScript but
does not change the text of any statement. `verify-generated-statements.cjs`
checked matching hashes and multiplicities for all 15,499 statements in the
GWT fragment. The six statements in the separate ELK linker wrapper make
15,505 statements across the entire worker. Equal duplicate statements are
checked for consistent mapping presence and receive the union of their
source candidates.

The [statement receipt](generated-statement-review.json) binds all 934 map
source paths to matching statement text. The compressed
`generated-source-index.json.gz` links 931 paths to the verified ELK prepared
tree or an exact member of a pinned source JAR. It separately maps the three
compiler-generated Java files to their original inputs. The Java output shown
with `-gen` is retained alongside its compiler and input references.
`EcorePluginProperties_` also depends on the EPL-1.0 EMF interface with its
English default strings. The GWT generators are under Apache-2.0.

The map omits 14 statements, totalling 417 bytes. The exact symbol map and
GWT 2.9.0 generator sources cover them:

| Emitted statements | Source route |
| --- | --- |
| Two `goog` assignments and the runtime bootstrap call | `GenerateJavaScriptAST.generateGoogGlobalInitialization` and `generatePreamble`, with `Runtime.bootstrap` |
| Eight Java primitive class declarations | `ImplementClassLiteralsAsFields` and the GWT emulated `Class.createForPrimitive` |
| The on-load assignment, init-function registration and written permutation properties | `GenerateJavaScriptAST.setupGwtOnLoad` and `embedBindingProperties`, with `ModuleUtils` and the generated ELK entry-point holder |

The source map tracks attribution points within statements. It does not
promise one attribution point per character. Reordering is useful for mapping
identical statement text and does not verify interchangeable execution order.

## Unicode locale data

The map identified retained day, month and era names from GWT's generated
`DefaultDateTimeFormatInfo.java`. The source has Google's Apache-2.0 header.
[GWT's import record](https://github.com/gwtproject/gwt/commit/f81fc698d51cf26f89faca5dde7cf4d1276cce85)
identifies CLDR 32.0.1 and the CLDR distribution records the ICU4J build input.
All 11 mapped arrays match the Unicode inputs in order. AM/PM comes from
`root.xml`. Era, month, quarter and weekday names come from `en.xml`. The package
includes both files, the exact GWT locale generator subtree and the ICU4J source
revision. The app carries the Unicode data terms and scoped ICU Unicode
notice. The source map has no ICU4J runtime code. [Exact locale evidence](gwt-generated-locale-data.json)

## Replay

Use the pinned source trees, JARs and tools in [the worker build](README.md).
Run the normal build with `--report-directory BASE_REPORT`, and a separate
reporting build with `--report-directory DETAIL_REPORT --attribution-map`.
The reporting output must match
`bb44136951bb4b105966eb3063f721c6fa273aa067756e4e50cbc2df11f53de6`.
Install the repo's frozen Acorn reference under the existing
`d2-go-js-runtime-review/js-tokenizer` recipe and point `NODE_PATH` to its
`node_modules`. Then run
`node verify-generated-statements.cjs SHIPPED.js DIAGNOSTIC.js DETAIL_REPORT/symbolMaps/*_sourceMap0.json`.

The first experiment enabling `compiler.useSourceMaps=true` introduced a
second GWT permutation, reported one missing debugger Java file and produced
`2f21ce2dd7f26fc73f00c85bfc1709b4c3bb4fd62552d3955f70736dd8b2b0f8`.
That experiment was discarded as an attribution match. The exact shipped
worker and its normal and reporting receipts remain distinct.

## Guava's nested MurmurHash3 mix

The exact shipping worker inlines Guava's `Hashing.smear` mix 17 times
in 15 collection methods. The two multiply constants and 15-bit rotate
match the Guava 27.1-jre GWT preferred Java source. The earlier Maven
compiler report described a different emitted worker. This attribution
uses the Gradle report that reproduces the shipped worker byte for byte.

Guava specifies that its Java code adapts an intermediate step of
[MurmurHash3](https://github.com/aappleby/smhasher/blob/92cf3702fcfaadc84eb7bef59825a23e0cd84f56/src/MurmurHash3.cpp).
The original file and Guava's source both preserve Austin Appleby's
public-domain declaration. MostlyText carries that text alongside
Guava's Apache-2.0 terms. This credits the retained mix by its author.
The compiled renderer and all associated build inputs stay pinned.

Replay `node verify-guava-hash-origin.cjs WORKER.js SYMBOL_MAP HASHING.java MURMURHASH3.cpp`
with Acorn 8.14.0, the exact Gradle-generated worker and symbol map, the
`com/google/common/collect/Hashing.java` member in the pinned Guava GWT
source JAR, and the exact upstream file linked above. The
[receipt](guava-hash-origin.json) records all four digests and the inlined
consumer methods.

## Two origins in the Java emulation runtime

GWT's `java.util.TreeMap` credits Julienne Walker's C red-black tree.
The [author's 2007 source capture](https://web.archive.org/web/20070927222509id_/http://eternallyconfuzzled.com/tuts/datastructures/jsw_tut_rbtree.aspx)
marks the code public domain. Its single and double rotations, red-child
insertion cases and top-down removal match the corresponding GWT operations.
The Java port also handles map entries and optional value matching.
The shipped-worker compiler report attributes five emitted routines to those
operations, including 302 bytes for insertion and 692 bytes for removal.

GWT's `java.lang.Integer.numberOfLeadingZeros` cites Henry S. Warren, Jr.
Its arithmetic matches [Warren's nlz4](https://web.archive.org/web/20070510111949id_/http://www.hackersdelight.org:80/HDcode/nlz.c)
after removing comments, renaming the input and normalizing compound
assignments. The report's 229-byte method matches a unique function in the
worker. The comparisons also verify the two constants moved outside the body.
The notice references [Warren's separate permissions page](https://web.archive.org/web/20060108180340id_/http://www.hackersdelight.org:80/permissions.htm)
for site code.

The [receipt](java-emulation-origins.json) binds both credits to the exact GWT
source JAR, compiler report and compiled worker. The GWT Apache-2.0 text
continues to cover its Java sources. The working browser and native renderers
use the same worker bytes.
