# Go Snappy in D2’s fast deflate encoder

Go’s [2016 import](https://github.com/golang/go/commit/d8b7bd6a1f89df1fbcf43fcaee72a94e291dcdb1)
identifies the Go Snappy encoder and records the changes made for
Deflate. In the [contemporary Go Snappy source](https://github.com/golang/snappy/blob/17e435849f9b5cc7818817bb6e1d5c002f486fef/encode.go),
the match advance and continuation appear together. The four statements
that advance the search position match the 2016 Go import and Go
1.24.6 byte for byte. The continuation reads one 64-bit value, uses
successive 32-bit windows to update two table entries and then computes
the next hash. The [cross-block update](https://github.com/golang/go/commit/2e196b15b94e48009369aae25299a59cbc7d45f4)
changes the table bookkeeping and uses two successive shifts. The
continuation fragment in the subsequent [match-offset fix](https://github.com/golang/go/commit/590fce48849cc7f81b890d6e9b6120fc6681e19a)
matches Go 1.24.6 byte for byte. The [receipt](go-snappy-encoder-origin.json)
records the file digests, fragment offsets and digests. The contemporary
Go Snappy revision is the checked reference for the adaptation.

The browser program-counter and element tables locate the exact
defined `compress/flate.(*deflateFast).encode` body. The identically
reproduced ARM64 and x86_64 Quick Look slices both have the encoder's
text symbol. The source package binds the scoped evidence to the Go
source release and the exact browser and universal archive hashes.
The native symbols establish function retention in the archive.
The signed extension’s installed behavior is part of native acceptance.

Preserve the [Snappy-Go Authors copyright and BSD-3-Clause terms](../../licenses/d2-go-snappy-encoder--BSD-3-Clause.txt)
alongside the existing Go and [Google C++ Snappy terms](../../licenses/d2--SNAPPY-MATCHFINDER.txt).
The latter cover the earlier match-skipping mechanism. The additional
credit covers the Go encoder adaptation, including its continuation.
D2 continues to build the standard library from the pinned Go archive.
