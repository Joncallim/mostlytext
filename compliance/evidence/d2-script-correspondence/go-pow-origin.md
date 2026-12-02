# Go power special cases retained by D2

[Go 1.24.6 math/pow.go](https://github.com/golang/go/blob/go1.24.6/src/math/pow.go#L21-L51)
credits FreeBSD's `lib/msun/src/e_pow.c` for the special cases and records its
subsequent IEEE 754 update. The
[pinned FreeBSD reference](https://github.com/freebsd/freebsd-src/blob/59dd044d1cb744d3dba6b41c41e196b54e8fd9f8/lib/msun/src/e_pow.c)
identifies the common cases for zero or unit exponents, NaNs, signed zero,
infinite arguments and a finite negative base with a noninteger exponent.
The Go version returns 1 for a unit base with a NaN exponent and a negative
unit base raised to either infinity. The FreeBSD reference handles those
cases as NaN. The finite algorithms also differ. Go combines an exponential
and logarithm for the fractional exponent with successive squaring for the
integer exponent. FreeBSD uses split base-two logarithms and polynomial
evaluation. The tag is a contemporaneous reference for the scope of Go's
credit.

The [exact routine receipt](go-pow-origin.json) traces the retained WASM
code body through the Go PC and function table and identifies its text
symbol in each pinned native slice. The standard-library source ledger
already binds the exact Go input for all three builds. The
[distributed Sun permission](../../licenses/d2--GO-STDLIB-SUPPLEMENTAL.txt)
matches the FreeBSD file's complete notice after normalizing the two
languages' comment prefixes. Go's BSD notice covers the Go source. The
FreeBSD file remains a reference for the attribution and is outside the
renderer build.

Use `inspect_wasm(payload, symbols=("math.pow",))` from
`compliance/tools/audit_d2_go_runtime.py` to replay the WASM witness.
Run `xcrun nm -arch arm64` and `xcrun nm -arch x86_64` against the
pinned universal archive to verify the local `_math.pow` text symbols.
