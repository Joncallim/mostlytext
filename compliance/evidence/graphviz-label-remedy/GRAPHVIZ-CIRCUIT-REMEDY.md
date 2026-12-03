# Graphviz circuit layout source replacement

The previous renderer linked two Neato matrix files with an incomplete
permission record. Graphviz credits the implementation to Ken Turkowski,
and the [original 1983 post](https://mirrors.nycbug.org/pub/The_Unix_Archive/Unix_Usenet/comp.sources.unix/1983-August/000413.html)
confirms the provenance of the LU routines. The [review finding](https://github.com/Joncallim/mostlytext/issues/14#issuecomment-7377685363)
preserves the attribution, Graphviz's licence history, and the distinction
between the original routines and the separately credited inversion wrapper.

The checked source overlay implements Gauss–Jordan row reduction in
`lib/neatogen/circuit.c`. Both callers own and release the two working
matrices, and consume the inverse only on success. The solver keeps their row
pointers fixed and checks invalid inputs, singular pivots and non-finite
results. Neato retains the existing circuit option and surrounding fallback.
The build rules, headers and prepared preferred source omit the retired
`lu.c` and `matinv.c` files.

The [pinned offline compiler run](https://github.com/Joncallim/mostlytext/actions/runs/47106901564)
rebuilt all five Viz outputs. Five fixed-seed circuit fixtures and five
shortest-path controls matched the previous renderer. Three connected
fixtures distinguish the two models. Three connected Kamada–Kawai fixtures also produce finite circuit layouts without fallback. The [separate linker and compiler capture](https://github.com/Joncallim/mostlytext/actions/runs/47106907403)
reproduced the exact backend and verified that the two retired objects did
not enter the link. The [layout receipt](circuit-layouts.json) records the
input and renderer digests. The rebuilt app still requires the planned native
and signed-artifact checks.

To repeat the circuit comparison, use the predecessor resource from
`9df8022469755ef7d57b1a308059b782201c0c69` and the current resource.
Pass both absolute file paths to `node qualify-circuit.cjs PREDECESSOR CURRENT`
and compare the output with the committed receipt.
