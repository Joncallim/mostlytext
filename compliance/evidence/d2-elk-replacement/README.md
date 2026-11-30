# D2's controlled ELK layout worker

D2's browser renderer and both architectures of its native Quick Look archive
use the same rebuilt ELK worker. The renderer stays offline. The old D2
bundle and the attempts to reproduce its publisher's output remain recorded
in the [ELK history](../d2-elk-history/README.md) and the
[historical/replay compiler comparison](../d2-elk-compiler/README.md).

## Build from source

The input versions remain ELK 0.8.1, elkjs 0.8.2, GWT 2.9.0 and Corretto
11.0.33.1.1. Follow the [historical compiler setup](../d2-elk-compiler/README.md#replay)
in an empty scratch directory. With the two source archives extracted there
as `elk-0.8.1` and `elkjs-0.8.2`, run `python3 prepare-source-roots.py`
from that directory in place of the historical `prepare.py` step. It copies
the pinned inputs into `work/src`, `work/elk` and `work/wrap`. Run the same
Maven steps through MELK and Xtend generation to create `work/melk` and
`work/xtend-gen`. Then run `build-gwt.py JDK_HOME work JAR_ROOT OUTPUT_WORKER`.
That script verifies the complete prepared source tree and the selected JAR
hashes before invoking the compiler directly and offline. Use
`--report-directory` for a compile report.

The executable compiler and code-generation tools are build inputs. The
prepared Java/XML sources and the identified emulation/client code contribute
to the worker. The final ordered compiler/runtime JARs have canonical URLs
and hashes in `gradle-receipt.json`. The included Gradle files record how the
classpath was resolved separately from the Maven source-generation inputs.

The compiled worker matches the compressed copy in `elk-worker.js.gz`.
The compile report records 501 ELK, 95 EMF, 81 Guava, 161 GWT/JRE and three
Xbase outer source owners. It is evidence for what the controlled compiler
included and for the scoped EPL, Apache, and runtime notices. Full review of
the nested preferred-source and per-file scope remains open.

The GWT report includes `java.io.OutputStream` and `java.io.FilterOutputStream`.
The [OutputStream change](https://github.com/gwtproject/gwt/commit/c6ee3f2ec87c7aaef9e302795c6d51b3b20e596c)
and [FilterOutputStream change](https://github.com/gwtproject/gwt/commit/159c684d4f89eea3e0b39e6864e6794b05c1453e)
record their Android libcore origin. Both GWT source JAR members preserve the
Apache 2.0 header and identify Android. The corresponding Android and Apache
Harmony sections of the [pinned libcore NOTICE](https://android.googlesource.com/platform/libcore/+/1872f348c4fe99929898ccde33ff84d26711ba76/NOTICE)
are included in the app notices. The reference uses the contemporaneous
`android-5.1.1_r6` source comparison. It preserves the exact header and
notice without inferring a unique historical checkout. See
`android-libcore-notice.json` for the source and output bindings.

The readable `sync-adapter.js` registers the same nine algorithms, uses the
existing synchronous dispatcher and preserves D2's in-place return and
error reporting. The included `apply_d2_elk_replacement.py` under the
source package's build directory verifies the original D2 source hashes,
wraps the compiled worker, and updates only the two ELK sources and
three exact references in the JS loader sources. The existing Go build
recipes apply this overlay after the font patch. Native archive headers
and framework metadata are unchanged.

The browser loader is assembled from the exact earlier split loader after
replacing two packed literals and the associated load guard. Repack with
`repack-browser.cjs` and Brotli quality 11 (Node 26.11.1 was used).
`verify-runtime.cjs` checks the decoded worker and the setup code against
the browser loader, WebAssembly and both archive slices. The runtime and
browser repack receipts pin those bytes. The earlier `candidate-receipt.json`
preserves the names and digests of the original scratch build and test inputs.
Use `runtime-receipt.json` for the integrated resource identities. The browser Brotli decoder and
Go JS runtime code are unchanged by this replacement.

## Verification

The cold single-worker and compiler-report replays both reproduced the
compiled worker. A pinned Go build reproduced the font-only baseline and
reproduced the new WASM on separate runs. Two native builds matched both
architectures. The browser comparison loaded each full packaged loader and
its corresponding WASM, matched all seven main fixtures at the complete
D2 compile result and SVG levels, and preserved malformed input diagnostics.
Three follow-on compound renders in one browser worker matched. Use
`browser-worker-test.cjs BASELINE_RESOURCES CANDIDATE_RESOURCES fixtures.json`
with Node to replay against the pinned resource pairs. Independent
comparison also matched offline code-block/Unicode and dense-graph fixtures.

The portable native bridge comparison matched all seven SVG cases per
architecture and preserved malformed-input status and output. The original
native test repeats were fresh processes. The separate `test-native-reuse.sh`
links both exact libraries and makes seven calls in one process per library
and architecture. All four successful calls match the same complete SVG,
and all three malformed calls clear output and return the expected status.
The tests use Rosetta for the x86_64 comparisons. The first native build was stopped by a scratch write
restriction. The retry kept networking disabled and selected the packaged
Apple compiler and SDK explicitly. The original attempt and proof receipts
are retained. Actual hosted WebKit and application checks, and later exact
signed-artifact acceptance, are separate results.
