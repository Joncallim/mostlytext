# Go compiler runtime objects in D2 source packages

The original Go 1.24.6 source archive and both public D2 source revisions
contain the same eleven prebuilt ThreadSanitizer objects. The
[Go source README](https://github.com/golang/go/blob/go1.24.6/src/runtime/race/README)
identifies their LLVM revisions. The [exclusion record](go-unused-race-objects.json)
binds each file's size, digest and revision to the Go archive and the D2
build source selection.

The compiler-rt licence text at
[`51bfeff0`](https://github.com/llvm/llvm-project/blob/51bfeff0e4b0757ff773da6882f4d538996c9b04/compiler-rt/LICENSE.TXT)
and
[`fcf6ae2f`](https://github.com/llvm/llvm-project/blob/fcf6ae2f070eba73074b6ec8d8281e54d29dbeeb/compiler-rt/LICENSE.TXT)
is byte-identical, SHA-256
`1a8f1058753f1ba890de984e48f0242a3a5c29a6a8f2ed9fd813f36985387e8d`.
The terms accompany the immutable historical D2 revisions through their
source-package supplement.

The browser and native renderers use the ordinary Go runtime without
`-race`. None of the eleven objects appears in the recorded build
selection. The source package now omits those exact prebuilt files while
preserving the Go README, upstream licence and source files. This packaging
projection covers building the distributed renderers. It does not prepare
a standalone Go SDK or a race-enabled Go build.
