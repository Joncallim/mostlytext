# BearSSL attribution for the D2 Go 1.27.5 source selection

MostlyText preserves Thomas Pornin’s MIT notice as a precaution for both
renderer builds. The [BearSSL publisher](https://www.bearssl.org/#legal)
identifies the project licence as MIT. The notice in
`d2-native-go-1.27--BEARSSL-MIT.txt` is the complete, unmodified
[BearSSL 0.6 licence](https://www.bearssl.org/gitweb/?p=BearSSL;a=blob_plain;f=LICENSE.txt;hb=8ef7680081c61b486622f2d983c0d3d21e83caad).
It also matches [the later upstream revision](https://www.bearssl.org/gitweb/?p=BearSSL;a=blob_plain;f=LICENSE.txt;hb=7bea48e5e850ab4cafbe68d3765cdaba13a86d6f).

| Input | Identity |
| --- | --- |
| Upstream tag v0.6, peeled commit | `8ef7680081c61b486622f2d983c0d3d21e83caad` |
| LICENSE.txt, 1,080 bytes | SHA-256 `771bf18c8633ea69ec9b07d2e604c4b99b7bef41b0f5ce6385d24df4448f61ca` |
| Selected Go file | `src/crypto/internal/fips140/aes/gcm/ghash.go` |
| Selected file, 6,353 bytes | SHA-256 `bb45804af8a5c991d11ef27ebc60a13e6324a6a6d0603f79c01f20242ab6ebd3` |

The [earlier review](../d2-browser-go-1.27-origins/origins.json) identified
a reference to BearSSL documentation. The [browser](../d2-browser-go-1.27/go-stdlib-wasm.tsv)
and [native](../d2-native-go-1.27/stdlib.tsv) compiler input lists select the
same Go file. The source archive and companion notices therefore include
the publisher’s notice regardless of whether attribution is required.
The scope is the cited Go source, with no separate BearSSL library added.
This records the notice and its provenance only. It makes no finding about
copied expression, emitted code or legal necessity.
