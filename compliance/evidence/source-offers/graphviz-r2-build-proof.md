# Graphviz revision 2 source correspondence

The public Graphviz source archive contains the source and build recipe for
the renderer shipped in MostlyText. The separately retained per-file and
generated-code review, and the signed-app checks, remain release requirements.

## Bound artifacts

- App source `6fa861bca09b703226a2de4bf8d8c31bf11c2e5e`, tree
  `2616d8beba01b2660bbc27cf11c73817b7a5852b`.
- [Public source archive](https://github.com/Joncallim/mostlytext-site/releases/download/mostlytext-source-1.0.0-r2/mostlytext-1.0.0-r2-graphviz-source.tar.gz),
  63,687,042 bytes, SHA-256
  `8aa81dae9e646d44d23f69757480ab4ddcf47329694ac61315c9a08f884f1b89`.
- [Hosted renderer build](https://github.com/Joncallim/mostlytext/actions/runs/46625899468),
  head `81ca6c0603bd215597368106f97db2f181b14807`, artifact
  `viz-renderer-reproduction-46625899468-1`.
- Bundled `viz-global.js` SHA-256
  `ac0778287f24e7e17b0ff612ec4d6958181ed72710f432eef9055608c4c437ef`.

## What was verified

A fresh anonymous download matched the approved archive hash and all 220
manifest entries. The modified Graphviz source tar matched the hosted
uncompressed tar hash
`68d4fadcabfbab2936bb524f22c4448a9d2ef6421b8a57f67e975c4521bd5d46`.
The accompanying overlay retains the local source changes. The published
Dockerfile, Expat and Viz.js source archives, `viz.c`, and `pre.js` matched
the hosted build context byte for byte. The compiler image is pinned in
the recipe and matched the hosted image receipt. The Node distribution
reference and all 523 registry records matched the hosted ledger, which
covered every distinct registry URL and integrity pair in the wrapper lock.
A fresh anonymous download of all 523 objects (290,577,307 bytes) matched
the pinned sizes, SHA-256 and npm SHA-512 integrity values. The Node archive
and publisher checksum file also matched their pinned digests.

The archive's verification commands replayed the active link trace and
installed compiler headers. An additional byte check read the nested
source archives and matched all 486 preferred-source paths named in the
active trace, including the modified Graphviz paths. The 731 installed
compiler headers matched their pinned source or generation record. All
five outputs downloaded from the hosted build matched the source archive's
receipt. The hosted `viz-global.js` also matched the current bundled file
byte for byte. This comparison used the actual hosted build result. It
did not run a new Docker build.

The notice in the archive matches the app's current canonical notice
bytes, including the [versioned source offer](https://mostlytext.app/opensource/1.0.0/graphviz-r2/).
The separate [anonymous retrieval receipt](graphviz-r2-anonymous-retrieval.json)
covers the offer, archive and shared companion files. The approved
archive has kept its original bytes, including historical review labels.

## Scope of the disposition

This closes the LC-02 source, patches, build material and publication finding
for the current Graphviz renderer. The adjacent strict finding still requires
conservative deeper generated, inline and native per-file coverage and final
artifact verification. The owner-approved CPL successor route and original
CPL texts remain in effect. No claim about optimizer retention or a final
signed binary follows from this comparison.
