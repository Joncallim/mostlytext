# Swiss Table routines adapted in Go

The [original Go change](https://github.com/golang/go/commit/0733682e5ff4cd294f5eccb31cbe87a543147bc6)
credits Peter Mattis's [CockroachDB Swiss implementation](https://github.com/cockroachdb/swiss/blob/c161743eb608d46af8535256198948fef3df5545/map.go).
The three portable search and vacancy-mask bodies in the Go introduction
match CockroachDB's source, including comments and the worked example, after
accounting for the change from a pointer receiver to a value. The first two
of these bodies still match Go 1.24.6. The third now tests the high bit
directly in place of the shifted bit mask, retaining the control-byte
terminology and layout.

The [earlier Abseil portable group implementation](https://github.com/abseil/abseil-cpp/blob/dc3ef2950e7ce08b53ead824cc81b3287e2b74ac/absl/container/internal/raw_hash_set.h)
uses the same eight-byte group, control values, equality expression, and
vacancy masks. Its control-byte search cites [Sean Eron Anderson's code technique](https://graphics.stanford.edu/~seander/bithacks.html#ValueInWord).
The page dedicates its individual snippets to the public domain, with its
stated exceptions. CockroachDB gives its own worked example. The compared
Go text follows that example.

The notices preserve the matched files' copyright statements and both
original Apache-2.0 licence files alongside the Go Authors' BSD text. The
source offer includes the Go adaptation of the routines. The upstream C++
and Go packages are comparison references and the packaged build does
not need either package.

The [receipt](go-swiss-map-origin.json) records the three exact selected
body comparisons and the archive's Go 1.24.6 source file hash. It binds three
named map callers to defined browser WebAssembly bodies and native text
symbols in both Quick Look slices. The small portable helpers did not
resolve to separately defined text symbols, and the caller evidence
does not quantify retention of individual expressions.
