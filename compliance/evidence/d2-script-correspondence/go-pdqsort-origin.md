# Rust sorting routines adapted in Go

Go's [2022 sorter change](https://github.com/golang/go/commit/72e77a7f41bbf45d466119444307fd3ae996e257)
names two references. The Go pivot selection and pattern-breaking routines
closely match Stjepan Glavina's [Rust pdqsort 1.0.3 source](https://static.crates.io/crates/pdqsort/pdqsort-1.0.3.crate).
Verify the crate with the SHA-256 in the [crate index](https://index.crates.io/pd/qs/pdqsort)
before comparing `src/lib.rs`. Version 1.0.3 was available when the Go change
was written. Its provenance record does not require identifying the exact
download viewed by the Go author.

- Both pivot routines start at the same three quarter positions, use the
  same minimum eight-element input and 50-element median-of-medians threshold,
  visit the same adjacent groups and use a 12-swap maximum to detect reversed
  input. Both reflect the old pivot index when reversing the input. Rust
  reverses in its pivot routine. Go passes a hint back to the caller.
- Both pattern-breaking routines use the length to seed a xorshift generator,
  swap the three positions around the middle candidate and reduce each draw
  using a power-of-two mask followed by subtraction. Go uses one machine-word
  draw, applies an offset for subslices, and its power-of-two helper returns a
  strictly greater power at exact powers of two. Rust composes two draws on
  64-bit targets and uses a power of two greater than or equal to the length.
- Orson Peters's [C++ reference](https://github.com/orlp/pdqsort/blob/b1ef26a55cdb60d236a5cb199c4234c704f46726/pdqsort.h)
  uses the same sorting design. The compared C++ routines use a 128-element
  threshold, select start/middle/end pivots and break patterns with fixed swaps
  inside the partitions. The exact source and its zlib licence are recorded
  as comparison inputs.

The crate metadata offers Apache-2.0 or MIT. The notice bundle and D2 source
offer carry the [crate's complete MIT alternative](../../licenses/d2-go-pdqsort-rust--MIT.txt)
alongside the Go Authors' BSD terms. The Rust crate is a provenance reference.
The packaged Go toolchain builds the Go adaptation without the Rust or C++
package.

With Go 1.24.6, copy `src/sort/gen_sort_variants.go` into an empty working
directory. Run `go run gen_sort_variants.go` and then
`go run gen_sort_variants.go -generic`. Both sort outputs and both slices
outputs matched the selected files from the Go source release byte for byte.
The [receipt](go-pdqsort-origin.json) binds those files and the generator to
their source hashes. It links six named sorter functions to defined browser
WebAssembly bodies and native text symbols in each Quick Look slice. The
notice changes neither renderer payload.
