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
