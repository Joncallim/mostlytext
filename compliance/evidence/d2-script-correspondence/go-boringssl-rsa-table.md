# BoringSSL RSA key-generation table in the D2 source archive

Go 1.24.6's RSA key-generation source cites BoringSSL. All seven explicit
iteration thresholds and the default match the referenced C function.
The Go source uses its own primality-test implementation around that
selection. BoringSSL's original change derives thresholds from the
FIPS 186-4 calculation and gives the calculation in comments. Later
BoringSSL changes refine the selected thresholds. This notice covers the
table in the preferred Go source. BoringSSL's C source is a reference
and is outside the D2 compiler inputs.

The [BoringSSL introduction][introduction], [pinned BoringSSL source][boring],
and [Go introduction][go] are recorded with the [byte identities and
comparison][receipt]. The source archive preserves both of the original
terms attached to the BoringSSL source file and their acknowledgements in
`d2-go-boringssl-rsa-table--SOURCE-NOTICE.txt`. Those terms include the OpenSSL Project and
Eric Young acknowledgements and preserve the file's credit to Tim Hudson.
The separate ISC notice for BoringSSL's binary GCD covers a different file.

We tested the exact renderer inputs with the entire threshold selection
replaced in a private build. A first control moved source lines, which
changed metadata. The control that preserved source line numbers
reproduced both complete native libraries and all executable and data
sections of the D2 WebAssembly module. Only the Go build identifier
differed. The experimental changes are outside the offered source. The
preferred Go archive keeps the original file, consistent with the exact
renderers rebuilt from it.

[introduction]: https://github.com/google/boringssl/commit/a33e0fc9320c45d68cf06d81a413559f1aa95212
[boring]: https://github.com/google/boringssl/blob/3a138e43694c381cbd3d35f3237afed5724a67e8/crypto/fipsmodule/bn/prime.c.inc#L208-L283
[go]: https://github.com/golang/go/commit/22b5c145fb85771cdc5d16cd6aa8294bcf010d46
[receipt]: go-boringssl-rsa-table.json
