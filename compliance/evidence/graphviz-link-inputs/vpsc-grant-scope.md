# Licence scope of the Graphviz VPSC files

The packaged Graphviz 16.0.0 source (revision
`06fff22d8e1a2aead6de0042e5e5ec2f7749be29`) contains both root texts.
`COPYING` is EPL-2.0, SHA-256
`0becf16567beb77fa252b7664631dd177c8f9a1889e48995b45379c7130e5303`.
`cpl1.0.txt` is CPL-1.0, SHA-256
`7b47225a5b77cb7825efc6a4d7e0ac57864c790542cf92f5080ec2bf310c00e5`.

All 17 file headers in [the existing notice receipt](additional-notices.json)
identify the Graphviz-distributed version as CPL-covered and refer to an
LGPL-available version in Adaptagrams. The 17 include nine native source
routes and eight related headers. The link capture associates 11 candidate
archive members with those source routes. The original headers and both root
texts remain part of the notice/source package.

Graphviz's [EPL transition commit](https://gitlab.com/graphviz/graphviz/-/commit/8cd2e55ba27ff1018bf307cc5e0e58ba00b95149)
changes EPL-1.0 to EPL-2.0 in root documents and file notices. The downloadable
commit diff SHA-256 is
`47ee671f53fe5b4d28a4bd11d7f5bbdec617da02784cb37fae62b09dd1c733cb`.
None of its 614 changed-path records names the 17 CPL-marked files or
`cpl1.0.txt`. The exact release archive continues to carry the same scoped
CPL statement. This evidence establishes the scope of the visible source
transition. It supplies no additional EPL grant for the 17 paths.

The separate [Adaptagrams block implementation](https://github.com/mjwybrow/adaptagrams/blob/840ebcff20dbba36ad03a2160edf7cbaf9859984/cola/libvpsc/block.cpp)
has a Monash University copyright label and an LGPL-2.1-or-later header.
Its 19,623 bytes hash to
`8027dfdcae80a0dbc7ffcab8c890506ca58957c899118df0fac3e9f61ab7e983`.
The released Graphviz `lib/vpsc/block.cpp` is 12,327 bytes, SHA-256
`04859651a39473898f9e15db2d4c1011f26c393be5fb442415b771d98deb06b8`.
It uses different includes, and the existing Graphviz build map selects
the Graphviz route. The comparison supports keeping the original CPL notice
instead of assigning Adaptagrams' separate LGPL grant to the Graphviz files.
It does not exhaust historical Adaptagrams revision comparisons.

## Remaining distribution decision

Preserve the exact Graphviz archive with its respective notices for both
licences. CPL-1.0 section 3 contains object-code distribution conditions
including notice/source access and disclaimer language. EPL-2.0 section 3
similarly addresses access to underlying source. Both section 4 texts
address commercial product offerings. The captured source headers and
archive do not resolve whether the combined WASM relies on an additional
grant, how the commercial provisions apply to the intended distribution,
or whether the final binary's notices satisfy each applicable condition.
The current corresponding-source offer, permission and signed-artifact
checks remain open. [Graphviz's published project terms](https://www.graphviz.org/license/)
