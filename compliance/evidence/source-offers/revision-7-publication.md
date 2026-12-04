# Revision 7 source-only publication

The owner approved manifest SHA-256
`6bf05eb06d17d732499e769d21b1da3570d2e4c0228c2135015909366c95bddd`
for [application source b05b899c](https://github.com/Joncallim/mostlytext/commit/b05b899cb69251eed1dc058479b43373842a49db).
The [public source index](https://mostlytext.app/opensource/1.0.0/r7/) links
the D2, Graphviz and Mermaid TeX archives and the versioned companion material.
The [source-only GitHub release](https://github.com/Joncallim/mostlytext-site/releases/tag/mostlytext-source-1.0.0-r7)
contains the three archives, notices, SBOM and checksums.

Full anonymous HTTPS downloads on 4 December 2026 matched all 15 approved
sizes and SHA-256 values across GitHub and mostlytext.app. The inventory binds
the [D2](d2-r7-anonymous-retrieval.json),
[Graphviz](graphviz-r7-anonymous-retrieval.json) and
[Mermaid TeX](mermaid-ams-r7-anonymous-retrieval.json) retrieval receipts.
Regenerating the notices and SBOM from the updated inventory produces the
exact companion bytes published on GitHub.

Cloudflare Worker version `261ee5fc-371c-4888-84c2-968dab31e25b` passed
the version-targeted check at zero default traffic and the public check at
full traffic. Both checks covered 22 existing routes, four source pages,
three download redirects and two historical notice supplements. The first
zero-traffic version returned the platform's default HTTP 307 for a new
page alias. The final version gives the eight new aliases the required
HTTP 308 and preserves their query strings. The first check at full traffic
saw an HTTP 404 for a POST to the revision 7 index. The full retry returned
the expected HTTP 405 and passed the rest of the route and download checks.

The [revision 2](https://github.com/Joncallim/mostlytext-site/releases/tag/mostlytext-source-1.0.0-r2)
and [revision 3](https://github.com/Joncallim/mostlytext-site/releases/tag/mostlytext-source-1.0.0-r3)
release descriptions now link the two supplements. All four historical
download archives matched their original byte counts and digests.

The four remaining strict source findings concern D2 provenance, D2's
aggregate review, Mermaid's aggregate review and the Viz.js aggregate review.
The final signed-app licence interface, fonts and installed resource
verification remain separate release gates.

## Fresh replay from the public source package

The [replay receipt](revision-7-replay.json) binds 744 archived members across
the three release archives. On the owner build Mac, a freshly downloaded Go
1.24.6 SDK, the public revision 7 D2 archive and the three pinned upstream
module ZIPs produced the exact shipped browser WebAssembly, universal Quick
Look archive and bridge header. The SDK supplied the one generated
stdlib input. The archive supplied all other selected paths, including
the three reviewed Go replacements with their pinned bytes.

The revision 7 Graphviz archive supplied the exact files for the project
dependency replay, including 265 compile rules, 480 source inputs and 13
installed aliases. The Emscripten source projection supported the separate
replay of 1,326 SDK compiler dependency paths and their selected notices.

These checks bind the published preferred inputs to the current technical
evidence. They leave the remaining per-file origin review and the exact
signed-app acceptance open.
