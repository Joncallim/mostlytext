# Decimal conversion in D2’s Go runtime

Go 1.24.6 credits Eisel and Lemire’s parsing algorithm in
`src/strconv/eisel_lemire.go`. The [original Go change](https://github.com/golang/go/commit/a2eb53c571607bb0e64cb2996ca2bd402ad6e347)
identifies the [fast_double_parser C++ implementation](https://github.com/lemire/fast_double_parser/blob/644bef4306059d3be01a04e77d3cc84b379c596f/include/fast_double_parser.h#L840)
and describes its close adaptation of the
[Wuffs C implementation](https://github.com/google/wuffs/blob/ba3818cb6b473a2ed0b38ecfc07dbbd3a97e8ae7/internal/cgen/base/floatconv-submodule-code.c#L990).

Go’s binary64 path preserves Wuffs’s two-limb refinement, three-part carry
guard, shift selected from the high bit, midpoint rejection and final
rounding. Go extends the exponent range, handles the sign and range
failures itself and [adds a binary32 branch](https://github.com/golang/go/commit/7e01b3b3879593828b89f4ff4a04667a547b22d9).
The C++ code performs the corresponding conversion with its own Clinger
fast path and caller checks. Preserve the pinned
[Wuffs terms](../../licenses/d2-go-wuffs-decimal--APACHE-2.0.txt) and
[fast_double_parser terms](../../licenses/d2-go-fast-double-parser--APACHE-2.0.txt)
for the scoped source references.

Go also credits Wuffs’s [power-table generator](https://github.com/google/wuffs/blob/ba3818cb6b473a2ed0b38ecfc07dbbd3a97e8ae7/script/print-mpb-powers-of-10.go).
All 596 rows of [the overlapping Wuffs table](https://github.com/google/wuffs/blob/ba3818cb6b473a2ed0b38ecfc07dbbd3a97e8ae7/internal/cgen/base/floatconv-submodule-data.c#L153)
match the Go table. Independent integer division of the normalized exact
powers reproduces all 696 Go rows. All 11,136 bytes appear once in
initialized browser WebAssembly memory and once in each thin native
archive. The changed-table control is absent from all three. The
[receipt](go-decimal-conversion-origin.json) records the source digests,
defined browser functions and native symbols. The preferred source already
carries Go's implementation. The Wuffs generator is a reference for the
checked-in table, and the Wuffs and C++ libraries are absent from the build
inputs.

The same table is shared by Go’s floating-point formatter.
The original [fixed-precision change](https://github.com/golang/go/commit/0184b445c04a0f30e34ce624298547f12630f3aa)
and [shortest-format change](https://github.com/golang/go/commit/61a08fc6ce996ec403601f30c402ecfa3d588bda)
cite Ulf Adams’s Ryū paper. Go computes bounds and scales them using a full
128-bit power of ten, then converts digits in its own base-billion steps.
The [Ryū C reference](https://github.com/ulfjack/ryu/blob/72e18e8d14d4392a4a3261f37cde248e4fbedbec/ryu/d2s.c#L213)
uses separate tables for powers of five and their inverses, and a different
stripping loop. The comparison supports an algorithm citation and the
already covered shared-table route. The proof concerns the retained D2
renderer and the source offer. Installed notice and signed-app checks
remain part of release acceptance.
