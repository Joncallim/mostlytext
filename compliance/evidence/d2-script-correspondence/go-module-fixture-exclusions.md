# D2 source archive scope for optional module fixtures

The [review ledger](go-module-fixture-exclusions.json) records 17 members
from the pinned regexp2, FreeType, and pprof module ZIPs that the D2
browser and Mac builds leave out. The same ledger records the exact
compiler-selected files in the three modules. A controlled build moved
all 17 optional files out of a disposable module cache. The browser
WebAssembly and complete native Quick Look framework reproduced exactly.

The source projections keep every other member at its original path
with its original bytes and keep the modules’ root licence and notice
files. The regexp2 test fixture cites Perl material through Mono and
PCRE2. Related rights questions remain recorded for the historical
distribution. The Luxi fonts and decomposed test data belong to
FreeType’s tests. The SVGpan viewer and its associated licence are
optional pprof material. The current offer excludes these exact files.

Go authenticates complete module ZIPs. The archive therefore includes
the build source and pins the acquisition of the three complete ZIPs
from their official Go module proxy URLs as build inputs. The seeder
checks those downloads against both the recorded original hashes and
the offered projections before writing a local proxy. Go then verifies
the original locked module checksums. The renderer build can run
offline after this step. A trial with vendoring changed the WebAssembly,
so the exact-build recipe uses the original module verification.
