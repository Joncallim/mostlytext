# Unused binary fixtures in the Go preferred source

The Go 1.24.6 source nested in the staged D2 package carried
`go/src/debug/elf/testdata/libtiffxx.so_`, a 9,064-byte, 64-bit x86
ELF shared object. The receipt records its exact SHA-256
`b404bb0dea8873c604573510c590f6766d167a4532756b5b67d9e9ecc995043c`.
It matches byte for byte the [fixture added to Go's ELF parser tests](https://github.com/golang/go/commit/2e97c30d8d9f5740a503428c09efae7bedb68efb).
The object exposes LibTIFF C++ symbols and the LibTIFFXX 4.0 ABI
identifier. That identifier does not by itself pin a LibTIFF source version.
The [upstream LibTIFF terms](https://gitlab.com/libtiff/libtiff/-/blob/v4.6.0/LICENSE.md)
preserve the Sam Leffler and Silicon Graphics copyrights in distributed copies.
The fixture is outside the browser, ARM64 and Intel D2 build graphs.

The [exclusion manifest](go-unused-test-binaries.json) pins each of the 58
test-only members by path, size and hash. The scope is 57 directly recognized
ELF, Mach-O, PE or archive headers and one gzip-compressed ELF core fixture,
747,351 bytes before the outer archive compression. All 58 match the exact
official Go source archive and are absent from the three-target
[renderer source selection](go-stdlib-current.tsv). The packager excludes
only the listed paths with matching bytes. It rejects changed bytes, an
overlap with renderer build inputs and a duplicate omission.

The preferred source package retains Go's test sources, toolchain sources,
the generated SDK version record and the three renderer source modifications.
Go's publisher archives supply the full Go test corpus. This review neither
assigns a grant to each Go test fixture nor asserts an exhaustive binary
inventory of the upstream archive. The two earlier source offers keep their
historical archive identities. Their supplemental fixture credits are
tracked separately from the running D2 engine and its app notices.
