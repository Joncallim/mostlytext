# Offscreen Mermaid scheduling in Finder Quick Look

The product baseline is `674e71be234f72089042faa1dadc106f402f02ba`. The
bounded Quick Look worker owns a disposable child and publishes ordinary
Markdown before it attempts technical contributions. It uses an out-of-window
WebKit page for static Mermaid. Apple's
[activity policy documentation](https://developer.apple.com/documentation/webkit/wkpreferences/inactiveschedulingpolicy-swift.property)
describes suspension for an out-of-window web view by default.

The [unchanged timed Finder case](https://github.com/Joncallim/mostlytext/actions/runs/46952337089/attempts/2)
spent 2.258 seconds between requesting navigation and its provisional callback.
It reached page commit but did not start JavaScript within the child deadline.
The [resource-loading comparison](https://github.com/Joncallim/mostlytext/actions/runs/46960158330)
failed the same Finder assertion after a 2.114-second provisional delay.

The [scheduling comparison](https://github.com/Joncallim/mostlytext/actions/runs/46966182798)
changed only this policy relative to the timed baseline. Its first Mermaid
child published a 14,059-byte reply with SVG 0.978 seconds after starting
Mermaid, with 0.303 seconds from navigation request to provisional start.
The second published the same size after 2.212 seconds, with 1.444 seconds
to provisional start. The full installed Finder interaction passed once.
These separate hosted runs support qualifying the change on production
source. They do not establish a worst-case startup time.

## Product change and checks

The Quick Look worker opts into normal offscreen WebKit scheduling for its
single Mermaid page. The WebKit pool carries that option to page creation.
The app Preview, Export and other diagram callers use existing defaults.
The worker's admission checks, publication deadline and independent reaper
still bound work. Resource access, CSP, passive SVG composition and per-fence
source fallback use their existing controls.

The existing Mermaid CSP test exercises both scheduling policies. The
production Finder workflow uses the existing fixture and deadlines to
check static Mermaid, D2 and Graphviz, and the existing malformed and
oversized source fallbacks. Required exact-head checks and independent
review still govern merge. Cross-host timing, clean-install accessibility
and final signed-candidate acceptance remain open.
