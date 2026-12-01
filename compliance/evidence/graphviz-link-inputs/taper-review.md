# Graphviz tapered-stroke source

The pinned Graphviz source `lib/common/taper.c` credits Denis Moskowitz's
`lines.ps`. The original author's page names that exact download and gives
permission to use its code however the reader likes. Both implementations
carry `myatan`, `pathtolines` and `drawbevel` routes, the neighbouring-point
`ndir`/`ldir` flow, the miter-limit bevel branch, and a stroke that tapers
linearly with distance along the path. Graphviz adapts the geometry to its
own C and Bézier path representation under EPL-2.0. The distributed
original credit is scoped to these adapted routines.

- [Author's source and permission](https://suberic.net/~dmm/graphics/lines/lines.html)
  SHA-256 `a24a5edc4f101087c83233c0bd1fc98480a3f91e8aa94e7df2bcf894d9db6b5d`.
- [Author's PostScript code](https://suberic.net/~dmm/graphics/lines/lines.ps.txt)
  SHA-256 `26e547d7ebb7593edb219672f59161ffb50339514e17d76f49d33a4ca41f5dd6`.
- [Graphviz 16.0.0 taper.c](https://gitlab.com/graphviz/graphviz/-/blob/06fff22d8e1a2aead6de0042e5e5ec2f7749be29/lib/common/taper.c)
  SHA-256 `89a12263e8353efda4f5b3970b25d8bf37a8b8de9873c91d28464b60b23b139e`.
- The captured extraction names `emit.o -> taper.o: taper`. The
  [link map](backend.map) names `taper`, `addto` and `drawbevel`.
  This is conservative attribution for a proved linker input.
