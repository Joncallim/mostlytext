# IEEE CRC32 in Intel Quick Look

The Intel slice of the previous D2 archive defines
`_hash/crc32.ieeeCLMUL.abi0`. The official Go 1.24.6 SDK selects
`src/hash/crc32/crc32_amd64.go` and `crc32_amd64.s` for that build.
Go's [2015 introduction](https://go.googlesource.com/go/+/2027b00e63d9128eaba4a0164072380561c0fc9c)
cites Intel's published polynomial-folding algorithm and attributes seven
constants to Linux.

The [contemporaneous Linux code](https://github.com/torvalds/linux/blob/39a8804455fb23f09157341d3ba7db6d7ae6ee76/arch/x86/crypto/crc32-pclmul_asm.S)
has the same seven values and the same repeated five-instruction
fold into the first accumulator after the four-lane loop. Both move the first
accumulator aside, multiply complementary halves by the same factors, XOR the
two results and XOR in each other accumulator in register order. The load
scheduling, branches and final reduction also have differences. Linux's file
identifies Xyratex Technology Limited and GPLv2-only terms. The Go introduction
has a Go license header. No separate grant from the Linux authors was found
for this implementation. There is no need to resolve how much of the
instruction sequence is attributable to the common algorithm to remove
that route from this build.

The projection removes the AMD64-only IEEE assembly and its dispatch. It
reuses the three unsupported-architecture declarations from Go's own
`crc32_otherarch.go`. Go's existing top-level IEEE dispatch therefore selects
its existing slicing-by-8 implementation. The separate SSE4.2 Castagnoli
path retains its code and dispatch. The [receipt](go-amd64-ieee-crc32.json)
pins both input and changed files. The preferred-source archive carries
the modified files and retains the upstream Go licence.

A separate lead in the same scan concerned the arm64 SHA-512 code. Its
[Go introduction](https://go.googlesource.com/go/+/4381c61c58315dbdb8004bf56e54a5d2aa5d0498)
explicitly records Linaro's permission for submission under the Go licence
and review by the credited author. The related assembly remains present
in the Apple Silicon archive, which matched the predecessor byte for byte.

## Candidate verification

The existing native recipe refused the experimental build against the old
archive checksum. The new candidate was captured separately. The hardened
recipe still verifies the output checksum and now refuses an SDK missing
either exact changed file before building. The original Intel slice contains
`ieeeCLMUL`. The new Intel slice contains the table fallback and
Castagnoli SSE4.2 symbols. The browser JavaScript, browser WebAssembly,
Apple Silicon archive and C header match the predecessor. The existing
ELK verifier checked the layout source and setup in both slices.

Go's `hash/crc32` tests passed on the previous and changed Intel
builds under Rosetta. An isolated 1 KiB CRC benchmark moved from 35.18 to
492.4 ns per checksum (medians of three runs). The [bridge replay](go-amd64-ieee-crc32-render.json)
matched the stored exit status and exact SVG bytes for all 31 fixtures.
The first driver run treated the expected empty-input refusal as a failure.
The corrected driver checked each fixture against its previously recorded
exit status and digest, including the empty input.

| Intel bridge process wall time under Rosetta | Before | After |
| --- | ---: | ---: |
| Compound crossing | 264.7 ms | 258.4 ms |
| Math grid | 1,577.0 ms | 1,582.3 ms |
| Unicode and self loop | 218.3 ms | 220.4 ms |

Each timing is the median of four measured processes after one warm-up.
Each positive process includes launch, four matching renders and three
malformed-input recoveries. Physical Intel performance and Finder behavior
remain part of the installed build's acceptance.

Revision 3 is the prior public offer. Revision 4 was held after this
finding. The successor package and its later signed-app tests follow the
normal source-only authorization and exact-artifact checks.
