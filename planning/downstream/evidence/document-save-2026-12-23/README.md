# Save As and editor state on macOS 26

A name typed in Save As should identify the file on disk. The first
release-mode run silently added the previous extension. The first change
fixed ordinary names, but a name with two suffixes exposed another case.

The [interrupted save and editor checks](ownership.md) extend this work to
concurrent changes, Undo, folder permissions and exported documents.

The [selection and file ownership review](selection-and-handoff.md)
covers the corrections after integration. The [installation review](installation-drafts.md)
checks which draft survives when old sessions and case aliases coexist.

The [follow-up review](integration.md) links the tested product tree
and the [next edit after Find or reload](mixed-selections.md). The
[qualification record](qualification.md) separates an extra repaint
during initial layout from the settled jumps and records the corrected
Preview test counts.

The [launch recovery checks](launch-recovery.md) cover the first
file observation and the background save while an explicit save
is trying to record a restored draft.

## First failures

The [first report](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-7983800926)
uses a 91-byte UTF-8 document with one CRLF. To reproduce, append CRLF
to this single line without extra whitespace.

```json
{"title":"Mixed","nested":{"alt":44,"item":"✍️"},"right":["visible","value","value"]}
```

The input and all successful copies have SHA-256
`cc1a574ab5221de142ff0feafdb54651cd5e4ce69406dc2dd70f0b8113d45e85`.
The test used normal File menu commands and the system Save As sheet in
a disposable macOS 26.6.2 guest with SIP and Gatekeeper enabled.

| Check | Observation |
|---|---|
| Original panel on [main](https://github.com/Joncallim/mostlytext/blob/5a8ae5762c7ab73f63a62b515c8175f1cdf80a94/MacDown2/MacDown2/NSFilePanelProvider.swift#L210-L217) | Typing `Mixed.json` produced `Mixed.json.txt` from text and `Mixed.json.md` from Markdown. The document stayed in the old format. The text to Markdown control worked. |
| `314647a4` | Three failures in the new panel configuration test. The original mounted test supplies a format directly and cannot detect a bad filename. |
| `0d7c31ac` | All nine panel, close and mounted format tests passed in Debug. In Release, the same tab became `Check.json`, `CheckMD.md`, then `Clean.json`. The JSON tree and Markdown Preview appeared without an edit. An omitted extension produced `DefaultName.json`. The alias `Example.mkdn` opened as Markdown. |
| Starting with `Mixed.json.md` on the first change | The field showed `Mixed.json`. Retyping it prompted for replacement of `Mixed.json.md`. Cancel left the file unchanged. Changing the name to `Panel.json` saved `Panel.json.md`. The unpresented panel's default state alone did not reproduce the hidden extension. |

## Results on the corrected build

At `ae9f738b` a panel explicitly starting with a hidden extension failed
the visibility check. With `10195858` all **10 tests in 2 suites** passed
in the guest. An independent reviewer checked the allowed types, window and
write authority, and both regression changes. No new P0–P2 was found.
The review is scoped to the panel.

- The expanded sheet showed the entire `Panel.json.md` name. Selecting
  it all and typing `Panel.json` created exactly that file and displayed
  the nested JSON immediately. The old file was unchanged.
- Omitting the extension produced `Numbers.json`. Specifying `Alias.mkdn`
  switched to Markdown and rendered. The tab kept its identity.
- Choosing a disposable 40-byte `Victim.md` prompted for replacement.
  Cancel, then cancel the sheet. The same file identity and SHA-256
  `572d1d449093b474f391f7f6c109800e70dbc9d53d56b32a6c41299af86eeb9a`
  remained, as did the original active tab and URL. Repeat and confirm.
  The destination changed to the expected 91 bytes. Only this named
  file was replaced. F22 competing writers are tested separately.
- Reopen `Source.txt` and issue three successive Save As commands.
  `Mixed.json`, `Fresh.md` and `FinalSheet.json` all used the same tab
  with selection (87, 0). JSON displayed its object, array and nested
  values. Markdown displayed the rendered text. No edits intervened.

AppKit handles type associations and alternate spellings. This change
keeps a restricted type list. A type can describe multiple extensions.
MostlyText continues to infer the format from the final URL. It never
rewrites the name the panel authorized.

## Related document checks

These are additional controls on the same disposable Mac. The original
files and logs stay private. Hashes refer to local receipts, not downloads.

- **F23.** The Markdown fixture has three occurrences of `marker` at
  UTF-16 offsets 0, 31 and 47. It includes CRLF, a combining mark and
  an emoji. Two keyboard attempts entered literal text. Undo, Save and
  a comparison against the original established the starting point.
  Double-click the first occurrence, then choose Format → Select Next
  Occurrence. The idle session still held the first range. Normal quit
  persisted (31, 6) and relaunch showed the second occurrence selected.
  The disk digest stayed `46d15f10d62f704bfeefd46de5e17629c4bf8bb42262b7cca32c06ab882809da`.
- **F17.** Type `Fidelity` into that selection. Reopen with Encoding →
  the checked UTF-8 kept the unsaved text without prompting. Choosing
  Western (ISO Latin 1) instead prompted to discard. Cancel left disk
  unchanged and recovery matched the draft.
- **F02, F10 and F15.** Save with Encoding → Western (ISO Latin 1)
  named that encoding in the error. Type `Extra`. The error remained,
  disk was unchanged and recovery matched the later edit. Saving as
  UTF-8 with BOM cleared the error and retired the draft. Save was then
  disabled until an additional edit. Type `End` and save normally. The
  BOM, original scalar sequences and CRLF all survived, SHA-256
  `1c09b101515fe689210afa661f028932a5230b4d806bf86eed4b823ae6d3e742`.
  The overlapping-save case is covered separately in the queue tests.
- **F02 and F12.** Select all occurrences of `marker` in consecutive
  lines 1–6 and isolated line 8. Sort transformed only the first group.
  Undo restored the source. With the same selection, Remove Duplicate
  Lines removed the second exact `aa marker` and second precomposed
  `é marker`. It kept the decomposed form. After save, the primary moved
  from (80, 6) to (59, 6). One Undo then Save restored SHA-256
  `83c498640a64c0f0c9f096de19425f0a7698c0227bca17681a0a363895c23024`.
  Use CRLF after each of the eight lines in this fixture. The second
  accented line contains U+0065 followed by U+0301.

  ```text
  zz marker
  aa marker
  aa marker
  é marker
  é marker
  é marker
  Outside
  lonely marker tail
  ```

  The saved reduced source was
  `cb1d0460404a7098b31e45d30e3bfb650a0574b07911a243ab71248400061bec`.
- **Mixed selection and caret.** The first virtual Alt-click edited only
  one position. A private diagnostic build observed that AppKit received
  no Option flag. Sending the guest's Meta key produced Option and the
  two intended positions. On the ordinary build, select five lines,
  Option-click line 10, sort, then type. Both carets accepted the edit.
  Two Undos and Save restored the input. No event logging ships.

## Scope and reproducibility

The automated cases used a pinned Debug build of the two Swift Testing
suites in an activated, serial test host. The original failing command
filtered `CloseSheetContextTests/savePanelKeepsTheDefaultButAcceptsRegisteredDestinationTypes`.
The second filtered
`CloseSheetContextTests/savePanelShowsTheRealSuffixWhenTheStemAlsoLooksLikeAnExtension`.
The final selection was `CloseSheetContextTests|FormatChangeAnalysisMountTests`.
The menu journeys used the ordinary optimized app and the locked embedded CLI build.

These integrated builds start at `5a8ae576`, adding the changes through
#489 plus #483, #487 and #490. The original run used `87ebaf67` for #489.
Later builds used `b51a4369` with identical app code. The Save As product changes are confined to the document panel in these
three app trees.

| Save As source | MacDown2 tree | Executable SHA-256 |
|---|---|---|
| `5a8ae576` | `3e5afd8255e2271b556c19ea8951819a45a2ef9b` | `adbbc68fe9311430312cae0935dc570711c4bf4060cd894e6be1b58aefb54978` |
| `0d7c31ac` | `f7a80fbbff440cc22da7d4946add073d228d8271` | `821a0b994829c563ad910b7f7de09ecfef0d3df492314b11ebd09fa6bba87f52` |
| `10195858` | `150e84843c5b66de773d4292608db238ed064c1e` | `0eb15ab292f9f858be0cd017883cd5edd2a1e4739ced5293f77084b96da67ae8` |

The earlier optimized package bundle at `87ebaf67` ran serially on the
guest. The workspace selection passed 328 tests. The additional three
selections passed 92, 70 and 71 tests respectively. These include the
F10 queue, F22 competing writes, F12 mixed selections, recovery,
recent files, cancellation and exact deduplication. The F08 cancelled
pathological expression test took 0.225 s. The noncancelled deadline test
took 2.000 s and the folder incomplete-result test 2.003 s. These are test
durations. They do not measure interactive paint latency.

See the [local receipt digests](receipts.sha256) for build, test and
guest records. This covers the named paths on ordinary builds. The full
#17 ledger, merged-source reruns and signed release verification remain
separate.
