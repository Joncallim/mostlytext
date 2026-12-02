# Unused Linux binaries in the Go source archive

Go 1.24.6 includes two prebuilt Linux BoringCrypto objects and a 474-byte
excerpt of a Linux kernel image used by Go's PE reader tests. The
[BoringCrypto README](https://github.com/golang/go/blob/go1.24.6/src/crypto/internal/boring/README.md)
identifies the object builds. The
[Go PE reader test](https://github.com/golang/go/blob/go1.24.6/src/debug/pe/file_test.go#L214-L221)
identifies the excerpt and its source image.

The D2 build source ledger does not select any of the three files for
WebAssembly or either Mac architecture. The preferred-source archive
omits their exact bytes, alongside the separately reviewed race objects.
The [omission receipt](go-unused-platform-binaries.json) binds the paths,
lengths and hashes to the upstream archive and build ledger. The Go source,
upstream licence, BoringCrypto build instructions and test source stay in
the archive. Reproducing the omitted Linux builds or running the complete
upstream Go test suite requires the original Go distribution.

This change applies to the new source projection. The earlier source
archives and their publication receipts remain historical evidence.
