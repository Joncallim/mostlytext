# Security policy

## Reporting a vulnerability

Please report security problems privately. Do not open a public issue,
discussion or pull request that describes the problem.

Use GitHub's private vulnerability reporting: open the repository's
**Security** tab and choose **Report a vulnerability**, or go straight to
<https://github.com/Joncallim/mostlytext/security/advisories/new>.

If the **Report a vulnerability** button is not there, open a public issue
titled "Security contact request" with no details of the problem. The
maintainer will reply on that issue with a private way to send the report.

A useful report includes:

- the commit SHA or tag you tested
- your macOS version and Mac architecture
- the smallest synthetic document or steps that show the problem
- what an attacker gains, such as reading files outside the opened document,
  running code, or getting past the Quick Look sandbox

Please do not attach personal documents, secrets or real user data.

## What to expect

There is no guaranteed response time. Reports are acknowledged as soon as
practical, and fixes are coordinated privately before any public advisory.

## Supported versions

MostlyText is a source-only testing alpha. There is no signed, notarised
release yet, so only the current `main` branch receives security fixes. Builds
from older commits and the historical alpha files in the original
[macdown_2](https://github.com/Joncallim/macdown_2/releases) repository are not
supported.

## Scope

In scope:

- the MostlyText app, its Quick Look extension and worker, and the `mostlytext`
  command-line tool built from this repository
- Markdown, HTML, math and diagram rendering that could read or send data the
  user did not choose, escape the preview or Quick Look sandbox, or run code
- the release signing and update configuration in this repository

Out of scope:

- problems that need an attacker to already control the user's account or Mac
- vulnerabilities in third-party components that MostlyText does not ship or
  call; please report those upstream. If a bundled component (listed in
  [the third-party notices](compliance/generated/THIRD_PARTY_NOTICES.md)) is
  affected through MostlyText, report it here.
- the public website, which lives in
  [Joncallim/mostlytext-site](https://github.com/Joncallim/mostlytext-site)
