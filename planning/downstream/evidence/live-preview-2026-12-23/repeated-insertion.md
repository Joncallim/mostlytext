# Keeping the insertion visible until Markdown colour returns

On 23 December 2026, the [hosted Debug check](https://github.com/Joncallim/mostlytext/actions/runs/51265841716/job/158633590171)
at `4b433a4aaff1e78976a14d563f4eb41a61d77ffd` tested the merge
`d7ae93976ac546b1e1a28c1429a9689e9fe18441`. The historical baseline
reproduced its expected bitmap failures. The candidate failed two
expectations in `ViewportCaretReflowTests`. In the paragraph case the
insertion fell outside the final source range. With wrapping, the caret
ended at 507.2 points while the visible clip ended at 290. The 1,276
tests reported in 183 suites took 551.515 seconds. The [downloaded
artifact](https://github.com/Joncallim/mostlytext/actions/runs/51265841716/artifacts/17683908561)
matched SHA-256 `93f8fec1723965b91810d75acffb146e0e93bcd839a1f19b9dce9713b6ef7a69`.

The [separate optimized failure on #491](https://github.com/Joncallim/mostlytext/blob/e27740ca262b13c5bce4b0c20293d1f4afa3c53f/planning/downstream/evidence/document-save-2026-12-23/reflow.md)
had the same two symptoms. The callbacks on those runners were not
traced. On this branch, the 25 package pins, 1,824 source inventory
entries and 189 copied test files matched the Debug receipt except for
the expanded test file at `61ff87bd5f56683b6a36a29a95f99cff4426e518`.
A mounted Debug test in a private macOS guest then recorded 11 failed
expectations in 38.032 seconds. Both a repeated notification of the same
insertion and a second repaint of the same edit reproduced displacement.
A change in presentation before the first paint could retain an obsolete
position.

At `ca82fa47bfb44a89b563c2a75aaa8530c219daa5` the editor carries a
measured position only for an unchanged insertion and the same document,
parser and display generation. Moving away and returning, explicit
navigation and changing presentation still cancel the correction.
Independent review verified all 1,824 original source hashes. A three-way
merge with #491 at `e27740ca` produced exactly the same five changed
Swift files as #491. Only the planning text differed.

## Verification in the disposable guest

We used the locked `prepare_test_package` input, a separate build
directory per configuration, and the matching Swift Testing helper,
serially. The focused filter was `ViewportCaretReflowTests`. It passed
all five tests, including all twelve controlled event orders, in 47.552
and 37.603 seconds in Debug and 12.776 seconds in Release.

For `EditorCoreTests|HighlightingTests|ThemesTests`, both early runs
used the Release exclusions for the two budget suites. Debug reported 1,268
tests in 181 suites, with 1,252 executed and 16 skipped in 420.651
seconds. Release reported 1,268 in 181 suites, with 1,253 executed and
15 skipped in 292.494 seconds. These counts include opt-in cases which
the test runner explicitly marked skipped.

The five separate optimized `EditorHundredCaretPerformanceTests`
passed in 0.618 seconds. They recorded 8.434416 ms for one mounted
100-caret insert. The four `HighlightPerformanceTests` passed in 1.003
seconds. The 1,000,008-byte parse and query took 0.242297291 seconds.
These are component measurements. The 50 ms visible-paint goal and
previous misses remain tracked in #18 for 1.0.1.

We then ran the Debug selection without either exclusion. It reported
1,277 tests in 183 suites, with 1,261 executed and 16 skipped in 429.898
seconds. The run passed.

SwiftLint 0.65.1, SwiftFormat 0.63.1, 43 scanner tests, the 58-site
check with four manual cases, ordinary compliance and strict compliance
passed on the code change. Hosted checks on this branch and acceptance
of the exact signed candidate remain separate decisions. In particular,
the hosted 600-second process ceiling remains unchanged.

### SHA-256 of local records

Hashes bind the input inventories, executable copies verified in the
guest, independent review and full guest transcripts, including the
failed first run. The logs stay private.

```text
1187ef88ac6e705262f17a7b9ac61131943b8ef18ecc939ccb221de8df2557c7  m54red/inputs.json
5076ef598efb71785473bf3300199c5c869f1e57aea143c7eaf7ec75b4692fc0  m54red/MacDownKitPackageTests
4a700956f47510225b7073ab840fe4fe54c2f75289e88d0b085fd2a2620d62f5  m54dbg/inputs.json
1b7b1c7ecfba39e453e8d0401b7c2d2d4b6a790e14e7644e28f8cb81cafc8248  m54dbg/MacDownKitPackageTests
4a700956f47510225b7073ab840fe4fe54c2f75289e88d0b085fd2a2620d62f5  m54opt/inputs.json
a6e092a38cda3be72b9b1c75e21e47597f909b5c7d994fd6c0cac36a8e156370  m54opt/MacDownKitPackageTests
b15a50929afaeea4114b06f2938144c0bdc69c85c487531229116d9983c7fcdc  review-54-caret.md
cdfd07ab7544c73456803436c097760bc5584295ab79b30832704e15be33594c  guest23-p8-m54dbg-debugall
56126f8cc4df45317b050b73da14e40402eacfd566ea6c2b443c6ad35deba99a  guest23-p8-m54dbg-first
85a04a59ea879889128690119929ebc21ee16b898d8641abb0421308dc099a49  guest23-p8-m54dbg-full
8efb26bac4a77a3ddcb7342cd22caaac651075fa1c21782dd874446e637174f8  guest23-p8-m54dbg-second
7474794fd072b0ff4cb17392e1a29af07c9dae02311c64e4ccad53bd6ed157f0  guest23-p8-m54opt-budget
5710590b80350a826d8f945bd4d03e380ca354a9f1627599abab9460584aeac8  guest23-p8-m54opt-first
e619d2f60c9a04901be31c02832f62e4b2ac9eedd2866b745c8fe9a9d6855d1f  guest23-p8-m54opt-full
15df613eeb205020e4bac9845be444d1148b030faa864e1bf4875ad91ce4607e  guest23-p8-m54opt-hundred
4e454a687a4bfaafbf5a60408f21aa0429c52c18fa48f5430af1835a72c515f7  guest23-p8-m54red-first
```
