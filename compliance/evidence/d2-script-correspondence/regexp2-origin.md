# Microsoft and Go attribution for regexp2 in D2

D2's pinned regexp2 v1.11.4 module includes both Doug Clark's MIT
licence and a separate ATTRIB file. The module ZIP and the
[release commit](https://github.com/dlclark/regexp2/tree/5f3687ab77460347a912d278c2e13844542834fd)
carry identical copies of both files. The module author
[expanded the source mapping](https://github.com/dlclark/regexp2/commit/902a5ce7a7812e2ba9f73b9d96c09d5136df39cd)
to identify the ported files and Go helpers. The distribution now
includes the exact ATTRIB file alongside the existing root licence.

The [initial CoreFX regular-expression source](https://github.com/dotnet/corefx/tree/cc07fbf1a2fdac12523573ffb2dd273d82542f8d/src/System.Text.RegularExpressions/src/System/Text/RegularExpressions)
contains the same capture-escape parser comment and 40 named interpreter
operation cases shared with the Go port. Its Microsoft MIT licence and
Go 1.5.2's BSD terms are present in ATTRIB. The Go comparison preserves
the same quote function and panic formatting, with regexp2's package
name in the latter. These are scoped source comparisons. They do not
identify the exact historical revisions used by the port.

The [compiled readback](regexp2-origin.json) finds seven defined functions
in the D2 browser WASM via Go's function and WASM element tables. The same
seven names resolve to native text symbols in each Quick Look archive
slice. They include the parser, interpreter and borrowed Go entry point.
The first symbol probe also requested a writer helper that has no
separately defined body. The recorded set is limited to the seven
positive matches. Mono tests are credited in the full upstream file as
source tests and stay outside the runtime attribution.

The source-package assembler checks the pinned ZIP, named source
members, exact note bytes and renderer fingerprints together. This
change requires no rebuild of the D2 renderer code and does not resolve
the overall exact-artifact or source-publication checks.
