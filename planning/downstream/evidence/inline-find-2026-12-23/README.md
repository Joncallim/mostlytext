# Find controls, divider and search deadline on 23 December 2026

Related to #6 and #17 F08. These checks used the disposable macOS guest. The installed test app was an ordinary optimized Release build. The mounted regressions ran in a separate Debug harness. Signed acceptance remains open.

## What failed

On the [earlier executable](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-7986335888) the four inactive controls drew white on white. They still responded to clicks. Split view clipped the query and trailing controls with the sidebar open. The original two queries exercised the deadline and replacement of an expensive query. The timing and the presentation failures are separate results.

| Run | Observation and response |
| --- | --- |
| rxred through rxred4 | Eight width failures in English, French, Polish and Japanese. An offscreen bitmap check also passed on the broken controls. The initial accessibility checks read a container. Discarded those checks as evidence of visible labels and state. |
| rxfirst, rxnarrow, rxclient | Native toggles and wrapping fixed the ordinary widths. The first accessibility check still targeted the wrong object. A bounded query restricted to the test window in the current process found the labelled controls and their two states. The 84-point proposal still required 119 points in all four locales. |
| rxwrap, rxorigin | Separated history from the field and allowed individual buttons to wrap. 29 of 29 passed three times. The same two regression tests with the old controls restored recorded 20 width failures and two state failures. |
| rxsmall, rxdock | At a narrow split in the real window, wrapped controls displaced the source. The mounted editor had zero visible height. Moved the bar above both panes and made overflowing controls scroll. Two runs passed 30 of 30. Run three failed the independent current-origin precondition in DocumentActionOwnershipTests. |
| ownerg1 | [Document setup correction](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-7987458163) in #486. Removed duplicate activation. All 33 checks passed three times. The exact ordering in the first failure was not recorded. |
| rxtiny, rxstable | Only 5.5 points of usable text remained beside the gutter. The ordinary divider also stopped short over successive pointer moves. Keep 96 points for each pane and measure from a fixed coordinate space. 41 of 41 passed. |
| rxedge, rxfinal | After narrowing, a vertical drag saved the temporary display clamp as the preferred split. Ten checks failed against the earlier calculation. Save the new position only on actual net travel. 42 of 42 passed three times. |
| rxshort, rxvisible | A short host offered 96 points and left a 24.5-point editor clip. Enforce the 164-point document minimum and reserve 100 below the dock. All 43 passed in three separate runs of 22.541, 20.928 and 23.162 seconds. |

The final selection covered Find layout and navigation, document action ownership, launch restoration, folder search navigation, stale Quick Open and index freshness. Review covered names, toggle state, responder lifetime, pane geometry, drag cancellation and minimum height. Earlier separate SwiftLint length failures in the editor files were resolved by comment changes on #489 and reconciled on the combined source.

## Ordinary Release observations

Open the same UTF-8 file with LF line endings and a final newline. Its seven lines are `# Canary token`, blank, `xxxxy`, blank, forty lowercase x characters followed by `!`, blank and `final leaf`. The file stayed 77 bytes with SHA-256 `406bc9a95e4a05587a6f12e82f56975caef64a0373e9632556e9ec289ed21195` through all four launches.

- With the sidebar, editor and Preview visible, all four inactive labels had visible ink. Case, whole words, regular expression and selection each showed the selected style on activation. Recent searches showed the submitted term. Search retained focus while the controls reflowed.
- Successive horizontal movements reached display coordinate 379.5 for a 380 target. Shrinking clamped the divider from 260.62 to 243. A vertical-only drag kept it there. Expanding restored 260.62. These values use the 768-wide screen capture scale. At minimum window size the heading and the last line were reachable with Find open. Scrolling within Find revealed both replacement actions. Re-expanding preserved the query and split.
- In regex mode `(x+x+)+` found two matches. Appending `y` leaves an early match followed by costly unsuccessful work. The first sampled red timeout was at 2.183 seconds from dispatch, after a clear sample at 2.020 seconds. Both replacement actions were disabled and there was no partial count. In the second run, replacing the query with `leaf` began at 445 ms. The only result was on line seven. No stale warning appeared through 3.936 seconds. Samples include guest display transport. They bound the observed UI response and do not profile engine CPU time.
- After each quit, verified file hashes and the saved session before the next process-only language choice. French, Polish and Japanese each showed a single `Canary` match on line one with localized options, navigation and replacement controls in split view. This checks those strings and geometry only.

## Build identity and evidence

The combined snapshot includes #483, #487 and #490 alongside the dependent editor work. Review the app subtree separately from later documentation or merge commits.

| Item | Identity |
| --- | --- |
| Branch product head | `f93a643681fdc6b8f68334a203384627d94c8269` |
| Combined test snapshot | `6ffb06bc9e03c9e9ad5c9e7af6b5868b8794a3fa` |
| Combined tree | `9f9fecd80c5707f9afe78f0758cc49d9db16c89f` |
| MacDown2 tree | `43ecb14997801d0aee4d2300d9385e9041caca42` |
| Debug guest archive SHA-256 | `3133b57d4a9ffb1e75ddb87d751ddc74338e31f2781a8c0215fc2db4b67c7b4f` |
| Release archive SHA-256 | `2fce326880b5fad019f41f74c52c0c137f6947c2d5cd6d10b2c2eb664c76281b` |
| 388-file manifest SHA-256 | `95c8b105c330338d51e2c497b8456dee981041b7bb970b96ddce5cfd33c89ee2` |
| Release executable SHA-256 | `5b3bfc6c3740b4c16ecc43e2e75df9f4c951e7914c501204b19438d692cba6b8` |

Locked Release app and CLI builds passed. The normal and release compliance checks found zero unverified items on both sources. Localization and string audits passed. Strict SwiftLint 0.65.1 and SwiftFormat 0.63.1 passed on the combined source. Hosted checks apply separately to the PR head.

[The digest index](receipts.sha256) identifies 400 retained local records including 98 guest screens, the build logs, fixture checks, reviews, failure logs and frame manifests. The frame manifests bind individual images by hash. Guest images, applications, machine-specific logs and the VM are excluded from the repository.
