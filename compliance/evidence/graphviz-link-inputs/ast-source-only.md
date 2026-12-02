# AT&T shell matching in the Graphviz source archive

The full Graphviz source archive includes `lib/ast/strmatch.c`. Graphviz
preserves the AT&T Research credit for David Korn and Glenn Fowler and
marks its copy EPL-2.0. The [pinned AT&T AST source](https://github.com/att/ast/blob/cc1bca276ca82e6d9687af77531420a3a779a5a8/src/lib/libast/astsa/strmatch.c)
retains AT&T's EPL-1.0 grant and named project credits. The matching
comment, group structures and shell-pattern parser identify the source
relationship. The [receipt](ast-source-only.json) records the exact
digests and a whitespace-stripped sequence comparison. It does not
identify the historical copying revision.

The link map and extraction trace from the [obstacle routing build](https://github.com/Joncallim/mostlytext/actions/runs/46919366845)
contain no matching AST, expression-library or shell-matcher entries.
The compiler captures the source as a build input, so the source archive
keeps its header, Graphviz's EPL-2.0 terms and the original
[AT&T EPL-1.0 reference text](graphviz-ast--EPL-1.0.txt).
The source-only record adds no runtime dependency or conclusion about
the status of unrelated files in the AT&T AST package.
