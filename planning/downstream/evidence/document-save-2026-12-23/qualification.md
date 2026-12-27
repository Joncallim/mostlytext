# Verification corrections after integration

## Which redraw belongs to a jump?

The [first Release integration](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8020431613)
failed one assertion in 278.726 s. The highlighter reported a range
`{1570, 1132}` before the expected destination `{1558, 1043}` and
return `{0, 154}`. The initial colour, final colours, caret, text
and single full parse checks passed.

A temporary test wrapped the actual settled-jump observer and forwarded
each call. It checked the existing painter state before navigation and
read storage notifications immediately before settlement. Compare the
original schedule, a second publication with its coverage check still
pending, and a completed publication.

| Reduce Motion | Original | Deliberately pending | Completed |
|---|---|---|---|
| On | One extra range before settlement | Same extra range | Exactly two settled ranges |
| Off | Exactly two settled ranges | Exactly two settled ranges | Exactly two settled ranges |

In both failing cases a coverage task was pending when navigation
started. It finished before the first settled notification and had
already emitted `{1570, 1132}`. The initial heading colour was visible
before that work completed. With Reduce Motion the destination became
visible to the coverage check immediately. The check remeasured the
live view.

[3125ae01](https://github.com/Joncallim/mostlytext/commit/3125ae01e92dd48180373ac8bc628fb7664bc530)
waits for the initial refresh and coverage check to finish **before**
observing the two jumps. Failure to settle in one second fails the
test. There is no fixed delay, injected paint or change to runtime
code. The two exact ranges, disabled clip notifications, colours,
source, caret and one full parse remain required.

## Require the complete native Preview selection

The [Debug viewport job](https://github.com/Joncallim/mostlytext/actions/runs/51470281056/job/159057874779)
ran 70 methods across 17 suites, including four recently added HTML
controls. The [checker expected 66](https://github.com/Joncallim/mostlytext/issues/8#issuecomment-8020548214).
The first source-level check at `f20029fc` failed for both 66 vs 70 in
Debug and 67 vs 71 in Release. The extra optimized method measures the
largest HTML input.

[be418e7c](https://github.com/Joncallim/mostlytext/commit/be418e7c890ab2e7f37134c94b2f7d8c7859247e)
pins 70 and 71 for both the result and log checks. The source test
counts the declared methods of the selected suites, including the
two package suites built into MacDown2Tests. The log requires all four
new controls by name, including both narrow Preview formats.

The retained 115,839,841-byte archive hashes to
`90f1410e501f8d8c79deb2555b8397f5dd6e8de375d6bb6b6b48727815daab57`.
I checked the actual compiled-phase summaries and log against the
updated predicates. The initial 70 and selection 1 passed, all three
intentionally changed controls failed, and all three restored controls
passed. Ten negative checks rejected wrong totals, omissions, wrong
parameter coverage, skips, expected failures and incorrect changed
or restored results. The five Preview contract and diagnostic suites
passed 26 tests. These local checks cover the count and log decisions.
The six hosted pairs still require their own matching results.

## What was rebuilt

The baseline tested for the [editor and application checks](mixed-selections.md)
changed only in the jump test, two CI scripts and five source locations
in the generated localization inventory. The new integration tree was
`5331910a726154f65fffb7293d916505e2b5a906`. Its MacDownKit subtree was
`4b2bea1eac4aecb87047a6921ae7af12ce8d013c`. Independent review covered
the new count policy, the trace and the exact redraw assertion.

On macOS 26.6.2 the two Debug controls passed with Reduce Motion
off and on in 1.439 s and 1.392 s. With animation enabled, 20 optimized
tests across four suites passed in 19.564 s. The same Release app also
passed 57 motion, navigation and reload tests with animations enabled.
With Reduce Motion enabled, the same broad optimized selection reported
1,349 tests in 186 suites with 15 opt-in skips, zero failures and a
passing jump assertion in 1.510 s. The run took 279.272 s. The earlier
failure remains recorded.

[Log digests](mixed-selections.sha256) preserve the original failures.


## Resource checks on the integrated product

The Release app and CLI built from combined tree
`3fd581aa4376e695b2aeb01b706bf4405d1af22d` with the package lock
and `SWIFT_EMIT_LOC_STRINGS=YES`. Neither the test entry point nor
an installed profile was used. Nine metadata tests and 21 extraction
tests passed. Seven document declarations and the embedded and
standalone helpers matched the expected metadata.

* The compiler covered 845 sources and 747 distinct keys across
  16 catalogs. No route was missing. The generated inventory covered
  765 entries. Regeneration exposed five outdated source line references
  in FindBarView and EditorLineTransforms. The branch and integration
  generated identical replacements at `d0877df4`.
* The separate SwiftSyntax inventory parsed 861 sources and identified
  4,889 literal sites without parse errors. The 17 new sites compared
  with the earlier check were recovery paths, separators, a fixed locale
  identifier and four parser resource paths. None was a new UI label.
* The resource comparison included 64 catalog and language pairs,
  50 plural records with 140 leaves and nine document labels in four
  languages. One raw comparison differed. Xcode omitted an explicit
  English positional value for the line and column description.
  Resolving the source fallback produced the same three formatted
  results. An additional 19 Math lookups used English source keys.
  The bundle reader checked all 3,010 values without a mismatch.

The extraction report has SHA-256
`580fc0b913eae494154c70ecd6e2d9738d566deeb909286532368d7cfc491512`.
These are build and runtime lookup checks. Human language review, full
layout acceptance and the final freeze remain open.
