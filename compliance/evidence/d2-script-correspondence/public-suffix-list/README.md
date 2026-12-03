# Public Suffix List data in the archived x/net module

The pinned x/net v0.35.0 Go module ZIP contains generated Public Suffix
List data under `publicsuffix/data`. Both previously published D2
archives and the earlier local revision 6 package carry that same ZIP.
Its table names the [dated upstream input](https://github.com/publicsuffix/list/blob/63cbc63d470d7b52c35266aa96c4c98c96ec499c/public_suffix_list.dat).
The input carries a Mozilla Public License 2.0 notice. The source-offer
assembler now supplies the exact input and its upstream licence alongside
the unchanged module ZIP.

The module's unchanged generator ran offline with Go 1.24.6. With
`-url ''` and the literal version string from `table.go`, it read the
pinned list from standard input. All five generated files matched the
module ZIP byte for byte, including the three embedded binary tables.
The receipt binds the generator, ZIP, members, list and licence.

The browser dependency list and the two Quick Look bridge dependency
lists for the pinned offline build omitted `golang.org/x/net/publicsuffix`.
The current WebAssembly and universal native archive contain none of the
three table payloads or the package path. The earlier offline build
bytes match those artifacts. This is a source-archive correction.
The app notice corpus and renderer inputs stay unchanged.
