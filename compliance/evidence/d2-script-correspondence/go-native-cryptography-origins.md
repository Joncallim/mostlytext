# Go cryptography and math origins in the D2 renderers

## P-256 point arithmetic

OpenSSL's [first ECP_NISTZ256 import](https://github.com/openssl/openssl/commit/3842a64d36bc47ef7cc1370147fd0e5b60a27a2b) names Shay Gueron and Intel. The exact
`ecp_nistz256-x86_64.pl` file credits Gueron and Vlad Krasnov under
Intel Corporation's copyright and an Apache-2.0 grant.
[Krasnov's Go contribution](https://go.googlesource.com/go/+/7bacfc640fba4fb2e50bbcc16a4c15fe4bf5b870)
identifies his and Gueron's OpenSSL implementation as the basis of the
x86_64 Go assembly. His subsequent [ARM64 contribution](https://go.googlesource.com/go/+/ff81a6444a9171ffe3021353388047a698b21252)
ports that Go implementation.

The [origin receipt](go-native-cryptography-origins.json) binds the
original OpenSSL and Go sources to the selected Go 1.24.6 inputs. The
12 named helper calls in the point-doubling body appear in the same
order in each original Go contribution and its current code for that
architecture. Both slices of the current Quick Look archive have text
symbols for point addition, point doubling, field multiplication and
field squaring. Preserve Intel's exact source notice and the complete
Apache-2.0 text alongside Go's BSD licence for this scoped arithmetic
adaptation. The excerpt preserves the original file's additional
optimization credit. The extent to which those particular optimizations
carried into Go is unestablished. The source offer builds the Go
adaptation. This finding covers the point and field assembly.

## P-256 scalar inversion

Go's [2022 contribution](https://github.com/golang/go/commit/08f2091ce0817346458d2ae984ccea77817cd516)
credits [Brian Smith's addition chain](https://briansmith.org/ecc-inversion-addition-chains-01#p256_scalar_inversion).
Smith published the same chain in his [ISC-licensed Rust implementation](https://github.com/briansmith/ring/blob/d1b0a0a31dd4fdc486fb32239cd20cc6b0e567ba/src/ec/suite_b/ops/p256.rs)
in 2017. Its file-level licence covers the relevant function. The 64
and 32 initial squaring counts and all 26 subsequent squaring-count and
multiplier pairs match the article, the 2022 Go contribution and the
current Go 1.24.6 function after reducing the counts to integers. The
compiled `P256OrdInverse` text symbol remains in both native slices.
Preserve Smith's copyright and complete ISC permission notice for the
retained chain, alongside Go's BSD notice.

## Generated elliptic-curve arithmetic

The [Go introduction](https://github.com/golang/go/commit/0b4f2416a22aadb0e6df2be1a5cef34680e472de)
identifies [Addchain v0.4.0](https://github.com/mmcloughlin/addchain/tree/fa760c82056fc4f0f961b650563a6a75f9cd54ce)
as the generator of a separate chain for the field exponent. Build
the pinned generator with Go 1.24.6 and run the recorded decimal
`addchain search` command to reproduce the 14 lines stored as Go
source comments byte for byte after removing the comment prefix.
The Go routine implements the recorded 12 multiplications and 255
squarings. Its `p256Inverse` text symbol appears in both native slices.
Preserve the generator's exact BSD-3-Clause text for the source output.
The shipped routine is Go code and the retained Go source builds
without running the generator.

The same pinned generator reproduces ten selected source locations for
eight distinct exponents. The replay also covers square-root operations
for P-224, P-256, P-384 and P-521 and field inversions for all four curves.
The source ledger distinguishes the generic P-256 square root selected by
the browser from its native variant. The receipt lists each source path,
target selection, decimal input and exact emitted comment digest. Both
historical source archives contain the same source files. Selection alone
does not establish that a particular routine survived linking.

## Intel exponential function

The [2010 Go contribution](https://github.com/golang/go/commit/a0117bafa0ddba85a063b958111b1989e39b1a43)
identifies Naoki Shibata's SLEEF as the source of its adapted exponential
routine and records the original public-domain terms. Shibata's [SLEEF 2.80 README](https://github.com/shibatch/sleef/blob/87a08c98052caf7ba86391748a938c2534f46a4d/README)
states the same terms. [Shibata's 2016 account](https://lists.llvm.org/pipermail/llvm-dev/2016-July/102254.html)
corroborates the historical release. The scalar SLEEF reference shares
the three range-reduction coefficients at binary64 precision. The
original and current Go files use the same literals. The x86_64 Go
object has all three coefficient bytes and the exponential text symbol.
Preserve the author's terms and the existing Go BSD notice. SLEEF 2.80
corroborates the earlier grant and arithmetic lineage. Its later
polynomial implementation differs from the original Go adaptation.

## ARM64 SHA-512

The ARM64 SHA-512 source credits Ard Biesheuvel and cites the separately
licensed [Linux implementation](https://github.com/torvalds/linux/blob/fb87127bcefc17efab757606e1b1e333fd614dd0/arch/arm64/crypto/sha512-ce-core.S).
The [Go introduction](https://go.googlesource.com/go/+/4381c61c58315dbdb8004bf56e54a5d2aa5d0498)
records Linaro's permission to contribute the adaptation under the Go
licence and Biesheuvel's review. The current assembly differs from the
Go introduction by the build constraint, the routine name and the
notation for loading the constant table's address. Its original credit
remains. The ARM64 Quick Look archive has the exact routine's text
symbol. The existing Go licence notice matches Go 1.24.6's licence byte
for byte and carries the same BSD conditions as the introducing tree.
