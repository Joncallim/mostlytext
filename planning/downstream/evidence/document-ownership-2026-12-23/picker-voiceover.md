# Tell keyboard users which result Return will use

Typing in Quick Open, the command palette or the snippet search must leave the field ready for the next character. Today, an arrow changes the highlight and the action behind Return while VoiceOver still describes only the query. Announce the highlighted row on deliberate arrow navigation, using its existing label. Keep the editor, file permissions, command targeting, clipboard and selection rules intact. Avoid moving focus into the list, announcing old search results or speaking on every character.

## Evidence and scope

The 23 December baseline is main `e7040b454c418a3065d81e96ac1520b65aae8af6`. The working integration at `7f32aa84b87dc5fa58e1247eb9139002af5088f6` includes changes to these same panels and their stale-action checks. Extend that work for [#3](https://github.com/Joncallim/mostlytext/issues/3) and [#8](https://github.com/Joncallim/mostlytext/issues/8). Preserve the original [French Release failure](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-8011458481) and the [ordinary app identity](last-row.json).

In each search field use Down without moving to the table. Compare the visible row with the actual macOS VoiceOver caption. Use Tab and VoiceOver navigation as a separate control. With the same results on screen, the latter reads the correct names. The ordinary Up and Down handlers change a model index and scroll the list. They leave the field focused, so accessibility labels on the rows alone do not provide this feedback.

| Panel | Query | Highlight after Down | First capture SHA-256 |
| --- | --- | --- | --- |
| Insert Snippet | `Li` | Lien depuis le presse-papiers after the second Down | `2687a3f444f3b73ecf4088c5c35de7dfb07a2ab979ccbcae0f6b2aa73f1b0bd2` |
| Command palette | `ouvrir` | Ouvrir avec un encodage… | `4d19c00c0df91b3abeffcf972f0d69ed607f5a0585ba43e444bcda1b0afbc105` |
| Quick Open | `map` | Maple.md in Sub | `b28b4db5f187119205903095450a6395422f5aacb2fa8238820bb2c39062ba92` |

## Plan and limits

1. Keep arrow handling in the app views. Move the existing selection synchronously. Read the label from the resulting row, including the localized filter description or relative file path. Retain the exact spelling of names. Pass it directly to the system [announcement API](https://developer.apple.com/documentation/accessibility/accessibilitynotification/announcement). Use interruptible speech, with no additional task or timer.
2. Make no announcement from these handlers for an empty list or a pending file query. Retain the model’s admission and stale-origin checks. Leave activation, mouse, Escape and Return handling alone. Avoid new translation keys, preferences and package dependencies. Revert the view changes together if they interfere with typing.
3. Extend the existing Swift Testing cases for selection and held searches. Verify movement in both directions, a single row, a filter, duplicate basenames and no obsolete result. Run the affected mounted suites and replay the three panels in a locked ordinary Release build on the same disposable Mac. Check the actual VoiceOver captions, further typing, activation, Escape and exact document bytes. Preserve failed observations. Check the catalogs and both compliance modes.
4. Keep the full private candidate accessibility and language work open. These checks cover ordinary arrow navigation and list controls on one private development build.

## What changed on 23 December 2026

The three views use the same arrow key handler in `PickerArrowKeys`. It moves the model first and posts the label for the row that Return can use. A pending Quick Open search can still show old rows. It cannot open or announce one. Filtering, mouse clicks and table navigation do not post extra announcements. There is no delayed work or new access to files or the clipboard.

Independent review caught a missing test fixture argument before compilation. [The correction](https://github.com/Joncallim/mostlytext/commit/612062d8345612acd8e11bc0b93df5c43691057a) leaves the app unchanged. The first foreground suite passed all three cases. The wider selection passed 86 tests in nine suites, including the three.

### First replay with VoiceOver

On macOS 26.6.2 arm64, use a disposable account, AppleLanguages set to French for this launch, the standard Release app and the macOS VoiceOver caption panel. Keep the keyboard focus in the field.

* Enter `Li`. Down reads “Lien”, then “Lien depuis le presse-papiers”. Reverse direction and move quickly. The caption settles on the visible selection. Continue typing and use Return on Lien. A single table match reads “Tableau” in either direction. With no match the picker has no row to announce.
* In Commands search for `ouvrir`. Down reads “Ouvrir avec un encodage…”. With the two fixture commands, the caption includes “commande personnalisée” and follows the final selection. Escape dismisses the panel. No filter was run. Choosing the snippet action through Commands and activating Image from the table with VoiceOver inserts the image snippet.
* In Quick Open search for `map`. Down reads “Maple.md, Sub/Maple.md” once VoiceOver finishes its field hint. The first early capture still showed the hint. Further typing and the repeated check reached the correct row. Up reads **“Map.md, Map.md”** at the root. Return opens the right file, but repeats in the caption make root names harder to follow.

The original `Début.\r\n` is nine UTF-8 bytes, SHA-256 `011239eb113cf2c727cfd3a10ddb1ff1ec33fbd3d486a76ef040165f7aa9a01c`. Recovery matched those bytes followed by `[]()` or `![]()` (13 and 14 total) while the file stayed unchanged. Undo and Save restored the original bytes.

### Root and nested files

A [same-name regression](https://github.com/Joncallim/mostlytext/commit/a1b7c4c1eebc97401b255d7d1ecc5d499354114a) failed with one issue in `quickOpenIdentifiesTheFolderAndIgnoresAStaleMatch()`. The label was `new.txt, new.txt` instead of `new.txt`. [The fix](https://github.com/Joncallim/mostlytext/commit/c46d7d377f8827f13b435b443aa368d2567c5b92) uses the basename alone when the path and basename have exactly the same UTF-8 bytes. A nested match still includes its relative path. The same rule applies to table labels and arrow announcements.

### Replay after both repairs

The same foreground selection passed 3/3 and 86/86. The independent reviewer found no remaining high or medium severity defect in this change. The standard app then passed the following checks with VoiceOver active.

* In Quick Open, Down read “Maple.md, Sub/Maple.md”, Up read “Map.md” once, and rapid Down, Up, Down finished on the nested file. After Tab, Control-Option navigation exposed both buttons. Activating the root button opened Map.md even with the nested row highlighted. Starting another search, using Down, continuing to type `le` and pressing Return opened Sub/Maple.md.
* Snippets read “Lien depuis le presse-papiers” and “Lien”. After typing more characters, Return inserted `[]()`. The recovery copy matched all 13 bytes. Undo and Save matched the original nine.
* Commands read “Ouvrir avec un encodage…”. Typing more produced an empty list. In the next search the caption changed from “Az Failure, commande personnalisée” to “Az Fruit, commande personnalisée”. Escape left the document unchanged.
* The app quit with the same 18 tabs, Ruler.md active and its insertion at 1,773. Both large fixtures, the plain-text file and the snippet document matched their saved bytes. The three runs ended at the same scroll offset, 4,240.994 points, for Ruler.md.

### Reproduction and evidence

Each integration below includes the [private update work](https://github.com/Joncallim/mostlytext/commit/eb7d8da46ae6f1d61b8af14305b1763e2deb24c6) as a second parent. The commit IDs of these local integrations identify the exact trees used for the experiments. The original commits are available in the PRs. The app in each of the two replays ran with the package lock, `-AppleLanguages '(fr)'` and `-AppleShowScrollBars Always`, with 388 file digests rechecked in the guest.

| Standard Release app | First change | Both changes |
| --- | --- | --- |
| App source | `0141eab57dd066f1775d97021b167c842f251299` | `c46d7d377f8827f13b435b443aa368d2567c5b92` |
| Local integration | `6652ec4ed4c29aa88529bb6b1b5522dcc92aaa26` | `f50ac940e30989c54fb52048099fe077e99a7c94` |
| Git tree | `8efc8b0f6ab24acb4768e5ba2fa70629bf85773b` | `01d67a7d39debba9cb12d43a0670487041a11335` |
| File list SHA-256 | `6fc7d4332afeeee07a51c98db576ff03ca59eeefb8e27b3829014047fb39d60a` | `18433089848e5fa21c43ca6974acb576c09ffe8188201c255ec1a1591984bae1` |
| Executable SHA-256 | `674f9d9c6e67a74738b7c06694c5092c3244333ad30ef8829732702f7abb4733` | `48a06cea9bdb1776ab3489776541698b2df240131c33e1f42a4333407eed13f1` |

For the separate Release test host, use the same package lock, macOS arm64, active architecture only, testability and `RELEASE_PREVIEW_PROBE`. Launch in the foreground, run Swift Testing serially with `--filter PickerArrowKeysTests`, then use the following combined filter on the repaired revisions.

```text
CommandPaletteModelTests|CommandPaletteStaleOriginTests|PaletteOriginTargetingTests|SnippetPickerTests|QuickOpenModelTests|QuickOpenStaleOriginTests|PickerArrowKeysTests|ViewLocaleCopyTests|WorkspaceIndexExternalEventsTests
```

| Local test source | Outcome | Run log SHA-256 |
| --- | --- | --- |
| `0a143058812eaa8086a5d34fff4cbe5779722d86` | 3 passed | `368a645f96f32eb156eda84895afc7876acd504dba60aa9115ca6e5c587f37af` |
| `0a143058812eaa8086a5d34fff4cbe5779722d86` | 86 passed | `7a0a87204502f9c9a5bfd7bd400a4ddb0a74e8d4b38989e3cf2922d68d48dee7` |
| `fc0b67c04b02024784344ba1a7ae9e16d744371b` | One repeated-name failure | `29b1d4a3a808297cefe3f0f5c4498814e097774e471e7efd009d77f54fe2c347` |
| `f50ac940e30989c54fb52048099fe077e99a7c94` | 3 passed | `fef0c831c57d8a94793ee3a09488d629cd2e7f30da79d8a368c6fad2f0a2e46b` |
| `f50ac940e30989c54fb52048099fe077e99a7c94` | 86 passed | `96b3d9d71d9044cdeb4015d5428196eca3f2ea99e3d8612c30230585331a1ce6` |

Private SHA-256 inventories cover the full captures and command logs. All entries were matched to the files again after the last run.

| Run | Captures | Capture list SHA-256 | Logs | Log list SHA-256 |
| --- | ---: | --- | ---: | --- |
| Original failure | 104 | `c20b6ae36beefb3686931f62010d721bd6e0b84f881c11fd75944ddbe6d27ede` | 16 | `760d82de60c25714617ca49d63db31aaeb30b5c1211693b4ce01223cb6054ef6` |
| First change | 44 | `bae5e818cc05fd3c9399c1714dd666c6fc8906df1e4bbac47ee4e6a9c25bfd16` | 9 | `5b31af8f23302b05876bc5102569301c473adf4d26a0d700a0d2590646b92aef` |
| Both changes | 27 | `2e3188e69b35b945b00a38cbda389bac08d907e4c2594759c3ba7ff7a291d652` | 8 | `8f6f74a68e600795f51aacd24cf1d1a85a77b4883ea8226c0ae59c1a950d049f` |

Formatting, strict lint, 43 string tooling tests, all 16 catalogs (764 entries), the compiled app and helper check (844 sources, 746 distinct keys, zero missing routes), normal compliance and strict compliance passed. The app's four packaged InfoPlist translations each matched the nine declared document and type labels. The language review and Finder presentation checks remain separate. These are limited private engineering results. Repeat on the designated verification and final release builds.
