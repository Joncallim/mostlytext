# Revision 11 source publication

The [public source downloads](https://github.com/Joncallim/mostlytext-site/releases/tag/mostlytext-source-1.0.0-r11)
and [source index](https://mostlytext.app/opensource/1.0.0/r11/) now cover the
browser and both native D2 builds in [aa076be3](https://github.com/Joncallim/mostlytext/commit/aa076be331330926bbb0433cb5ec854c936cb868).
The [approved manifest](revision-11-publication-manifest.json) has SHA-256
`2b33c2b0fd18287f0065a437917d2b5e6d497005652b99daffc56fc0d6af91d7`.
The site tag points at `d7691ed54eea916f96eb0e09bf995afda18e1a57`.
Revision 11 supersedes the unpublished revision 10 proposal. The existing
Graphviz revision 9 and Mermaid AMS revision 7 materials remain in place.

The [independent download check](https://github.com/Joncallim/mostlytext/actions/runs/50664343323)
ran on a GitHub-hosted Ubuntu runner on 20 December 2026 UTC. The one-time
job used no repository checkout and no authentication for the public GETs.
The [ten responses](d2-r11-anonymous-retrieval.json) matched the approved
lengths and SHA-256 values. They cover both pages and all four files through
each of GitHub and mostlytext.app. The job also verified the contents of
both checksum lists and the [eight fixed redirects](revision-11-redirects.json).

The build host separately downloaded the same files and pages. Both generated
companions still match the approved downloads byte for byte. The combined
archive and both renderer replays are documented in the
[reconstruction report](../d2-combined-offer-r11/verification.md).

The active Worker was copied from revision 9 with all 73 content files
matched to the previous publication manifest before adding the two pages.
A predeployment probe reached the existing 404 before the new version
was attached at zero traffic. With version
`bdde8f31-9ba8-42bf-9bd5-901d469462cd` attached, all 80 checks passed first
with the version override at zero default traffic and then on the public
routes at 100 percent. They include older source pages, downloads, redirects,
roadmap links, missing-page handling, static assets and the new routes.
The prior Worker version was `3f83b186-0b6c-412f-96d3-d1a32fe3f237`.

This publication covers source and documentation only. It does not certify
a signed application, enable updates or promote a binary release.
