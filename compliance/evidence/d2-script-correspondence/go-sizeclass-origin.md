# Go allocator size classes in D2

The [original Go allocator](https://github.com/golang/go/blob/e29ce175eda2016b93e755b6a5ae759b5b692834/src/runtime/malloc.h)
credits TCMalloc. Go's [initial size-class routine](https://github.com/golang/go/blob/e29ce175eda2016b93e755b6a5ae759b5b692834/src/runtime/msize.c)
shares three ordered alignment thresholds, the one-eighth page-waste target
and the same page-count and object-count test for merging adjacent classes
with Sanjay Ghemawat's [TCMalloc routine](https://github.com/gperftools/gperftools/blob/49b02736109f9fe3383971e62bda2192ae86a36d/src/common.cc).
The initial Go port limits the waste by a fraction of one page. The modern
Go generator, like the TCMalloc reference, uses a fraction of the entire span.
It changes the minimum 16-byte alignment threshold and adjusts generated
class sizes after the shared merge step.

Go moved the calculation to a [build-time generator](https://github.com/golang/go/commit/7ba36f4adb43355ef4b870d64d23f9988b1279ea)
in 2016. Running Go 1.24.6's bundled generator reproduced its installed
`runtime/sizeclasses.go` byte for byte. The [receipt](go-sizeclass-origin.json)
binds the source and generated file hashes and four tables. Each table has
one exact byte match in D2's WebAssembly and each native Quick Look slice.
Both native slices also define the corresponding four data symbols. D2
builds use the tables emitted by Go, with no separately linked TCMalloc library.
The bundled attribution preserves the complete BSD notice from the referenced
C++ file alongside the Go Authors' terms.

A separate generator-only check for fixed-point precision quotes a section
of [Lemire, Kaser and Kurz's paper](https://arxiv.org/abs/1902.01961).
The preferred-source projection replaces that quoted comment with a short
description and keeps the citation and the original line count. The Go
statements are unchanged. The original and projected generator produce
identical files with Go 1.24.6. The receipt pins the replaced comment and
the resulting file.
