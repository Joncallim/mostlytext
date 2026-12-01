# Revision 2 source-only publication

The owner authorized publication of the two revision 2 renderer source archives,
the three companion files, and the versioned source pages. The approved review
manifest SHA-256 is `b729066fc3d7228b40b3827dac6419004e4d8f07464dc462ddbbdc42e435f9a7`.
The tested app tree is `f10e3f6c75309ea84124e1d7db6a56d27e582c76`.

The [source-only GitHub release](https://github.com/Joncallim/mostlytext-site/releases/tag/mostlytext-source-1.0.0-r2)
contains exactly five uploaded assets. The
[approved website source](https://github.com/Joncallim/mostlytext-site/pull/8)
keeps the same versioned pages and historical URLs in future builds. On
2 December 2026 (Singapore), the existing mostlytext Cloudflare Worker served
the three approved HTML bodies through its existing source-page router.
The three companion routes use fixed 308 redirects to the same uploaded
GitHub assets. The update retained the existing static assets and fallback.
Version `a438d635-76a9-4d59-9fba-e20dda18b63e` passed a production-version
override test at 0% traffic. All 58 existing routes matched the active version's
responses and all six new routes matched their approved body or redirect. The
staged version then became active at 100% traffic.

Unauthenticated HTTPS GETs followed the fixed redirects and compared the
complete response size and SHA-256 against the approved manifest. The first run
immediately after activation returned HTTP 404 for the website checksum URL.
A separate run returned HTTP 200 and the approved bytes for all 11 objects.
The public home, roadmap query-preserving redirect and 404 control also passed.
The [D2 receipt](d2-r2-anonymous-retrieval.json) and
[Graphviz receipt](graphviz-r2-anonymous-retrieval.json) bind each notice URL,
its archive, and their shared companion files.

Keep the versioned endpoints and release assets durable for distributions that
cite them. A future revision gets fresh endpoints and assets. Preserve earlier
public versions and redirects. Publication and anonymous retrieval resolve
the two source-location findings. Source and provenance review, native tests,
and final signed-candidate acceptance retain their own requirements.
