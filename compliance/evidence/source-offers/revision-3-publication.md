# Revision 3 source-only publication

The owner authorized publication of the two revision 3 renderer source
archives, three companion files and three versioned source pages. The review
manifest has SHA-256
`cf7184bc0d26262fe57d47d290b059138887ac7ee7520d1d92ce836f10e7a496`.
It binds the source inputs at `462e5b65621a839b2b1d56d695bf598e47572902`.

The [source-only release](https://github.com/Joncallim/mostlytext-site/releases/tag/mostlytext-source-1.0.0-r3)
contains exactly five uploaded assets. The [website change](https://github.com/Joncallim/mostlytext-site/pull/9)
keeps the three new pages and three fixed download redirects in future builds.
The existing `mostlytext` Worker preserves its asset binding and earlier
routes. Version `3ef014ba-a70b-4dc3-abba-e2b4111870a3` passed a rehearsal at
0% traffic. Sixteen existing pages, redirects and assets matched the
production version. The three new pages matched their approved bytes, and
the three companion routes redirected to the expected fixed GitHub URLs.
The Worker version then went to 100% traffic.

An override before the candidate entered the zero-traffic deployment
returned the previous deployment's HTTP 404. During first production
readback immediately after promotion, the D2 page's `index.html` alias
still returned 404. After edge propagation, all sixteen baseline and six
new routes passed on normal production requests. The landing-page receipts
use raw HTML responses. Other clients may receive Cloudflare's analytics
script in addition to the same page. No download digest strips or ignores
bytes. Anonymous HTTPS GETs matched all five GitHub assets and the three
website companion URLs after following the fixed redirects. The
[D2 receipt](d2-r3-anonymous-retrieval.json) and
[Graphviz receipt](graphviz-r3-anonymous-retrieval.json) bind each installed
notice URL to its archive and shared companions.

The last sentence of the approved Graphviz notice still calls its source
location planned, and the component notice quotes a predecessor renderer
digest. The anonymous readback gives the current status. The Graphviz archive
manifest records the revision 3 renderer SHA-256
`ac0778287f24e7e17b0ff612ec4d6958181ed72710f432eef9055608c4c437ef`.
The release notes clarify both points.
The source archives and companion files keep their approved bytes, and the
application's generated notices and software bill of materials match the
published companions. Preserve earlier public versions for builds citing
them. Final signed-app tests and the remaining source/runtime review have
separate release criteria.

## Build correspondence

A separate archive readback matched all 290 D2 manifest entries and all
242 Graphviz entries. Both archives contain notices and an SBOM that match
the public companions exactly. An offline replay using the revision 3 D2
preferred source, the documented one-file Go SDK overlay and the verified
module cache regenerated the exact browser WebAssembly, universal native
archive and bridge header. The Wikidata-derived locale table also matched
the pinned Go table before compilation. The underlying module inputs and
preferred D2 archive match the verified revision 2 inputs.

The published Graphviz emission capture and the Web Worker reader licence
replayed all 1,166,218 bytes of the
[hosted backend](https://github.com/Joncallim/mostlytext/actions/runs/46793923679).
This tests the active JavaScript assembly from the recorded compiler stages.
It does not repeat the container build or establish full nested retention.
