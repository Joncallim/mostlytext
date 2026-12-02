# Compiler dependencies of the active Graphviz SDK objects

The [network-disabled capture](https://github.com/Joncallim/mostlytext/actions/runs/46919366845)
rebuilt the active Viz.js backend with the pinned Emscripten compiler image and
current Graphviz source overlay. Its 1,166,234-byte backend matched SHA-256
`897b19098268daa8aa44ed93062fcc90816a1f72b137b229f520f556100cb471`.
The SDK was rebuilt in a fresh cache with compiler dependency output enabled.
The receipt retains the raw rules and hashes of resolved files. The
[earlier capture failure](https://github.com/Joncallim/mostlytext/actions/runs/46789811912)
stopped when two paths led to the same file. The final capture retains
compiler aliases and counts resolved files once per rule.

All 284 SDK members in the active link ledger have a compiler rule and the
expected exact primary source. They reach 1,326 distinct input paths, including
the primary files and their transitive headers. Of these, 738 match digests in
the installed-header review. The [origin ledger](sdk-dependency-origins.json)
maps 587 other paths to matching bytes in the pinned Emscripten source archive.
Clang's additional `unwind.h` matches the upstream file at the same revision as
the existing Clang source record.

Four additional notice groups are included in the package and app inventory:

- The identical Unicode permission and copyright notice in the four generated
  libc++ formatting tables. The complete libc++ root licence stays applicable.
- The libc++ `atomic_ref.h` notice naming NTESS and the US Government contract.
- The exact LLVM libunwind root text for the sysroot's implementation header.
  The outer Clang wrapper uses the existing Clang root text.
- Arm's original notice in musl's `exp_data.h` alongside the existing Arm MIT
  grant and source file notices.

The source archive supplies the exact original inputs and retains the historical
link review. This conservative scope covers the compiler inputs of every active
SDK archive member. Generated JS, public-source revision verification and exact
signed-artifact checks are tracked through [issue #14](https://github.com/Joncallim/mostlytext/issues/14).

The [preceding capture](https://github.com/Joncallim/mostlytext/actions/runs/46791436478)
remains part of the revision 3 source record.

The cylinder build's direct Viz wrapper capture used a separate compilation
cache. The first package check rejected its raw paths because they no longer
named the original installed-cache directory. The complete dependency rule
matches after normalizing that cache prefix. All 30 corresponding system
headers also match their recorded installed bytes by SHA-256. The verifier
uses both raw inputs and rejects a changed path or header. The 266 Automake
dependency rules, 731 installed headers and 1,326 SDK input paths have the
same contents as before the cylinder change.
