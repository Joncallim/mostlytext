# Keep the folder controls readable and explain a missing outline

A person opening a plain-text file should see why there is no outline. At the narrow sidebar width restored by macOS, the folder action, its shortcut and the search field should still be usable in the app’s supported languages. Keep the existing folder access, command targeting, section order, controls, document type detection and language selection.

## Reproduction and diagnosis

In the ordinary [VoiceOver replay build](picker-voiceover.md#reproduction-and-evidence) at local integration `f50ac940e30989c54fb52048099fe077e99a7c94`, launch in Polish with the sidebar visible. Open the 29-byte UTF-8 file Texte71.txt in a tab without a folder. The display is 1,024 × 768 points at 2×. The first saved view has about 148 points for the sidebar. The column can shrink below the ideal size.

* Folder, the no-folder message, Open Folder, its shortcut and Search in Folder all end early. Widening the column to about 254 points restores the text. Drag back and the fault returns. The label, the reorder arrows and the disclosure control compete for the same line. The search options and Replace button leave too little width for the field. The label-only width check does not cover this.
* The Outline section has no explanation at either width. A text file correctly bypasses Markdown and JSON analysis. The controller is waiting for a document that will never be published. [The original design](../../../epic-08-implementation.md) distinguishes a pending parse from an unsupported format. Parsing the file to produce an explanation would break that distinction.
* The Preview message reads “Brak podglądu dla Zwykły tekst”. The preposition requires a different grammatical case from the standalone format label. Use a phrase for the format and quote the unchanged name in both messages. Keep the Polish copy marked for native review.

The initial capture SHA-256 is `201da1509e4889cdb7e70b844f75727b225ca58da4db6cb56b7612796a2dea61`. The wide control is `5fb99f6e6f0939154b02edee68cf8bea4489823b7656adb71e33d79649e0f272`. The private inventory of 21 captures has SHA-256 `db165c2dbd7692343e76a8cd6e889009e0018c573137fcd2351cb151d6ad4480`.

## Boundaries and verification

1. Use the existing outline owner. Tell it explicitly when the active format has no outline parser. Clear old headings, selection and pending jumps through the existing update path. Preserve the empty pending state for a missing document, Markdown load and the separate JSON channel. Never feed source to an unused parser.
2. Keep a single instance of each field while resizing. Allow text and controls to occupy more than one line. Reuse the existing field layout where possible. Preserve identifiers, keyboard focus, VoiceOver actions and the folder picker. Do not change authority, parsing, watcher or replacement behavior.
3. Exercise the mounted app with an unsupported document. Compare the existing localized folder views at narrow and wide sizes. Repeat with actual sidebar chrome, different languages, a narrower and wider column, disclosure controls and a live query. Check the catalog and the package lock, and retain first failures. Roll back view changes independently of the outline fix if dispatch or focus changes.

## Additional sidebar actions

The first repair let the field wrap below its controls, but a 148-point column still showed “Ouvrir un dos…” and “Tout remplac…” in French. Opening the replacement controls also exposed “Zamień wszy…” in Polish. Both French names fit as soon as the column was widened. The narrow and wide French captures have SHA-256 `b17e60ab14dde9d95b06b298dba14cabf4f16fdbae4959139cbff8b9695ac0c4` and `9d7234b8e6cdbbd9c18baca8734b8def415cb5af5c5e6adce274a9c1cb2f4232`. The Polish capture has SHA-256 `cfee3bfad8970a57388244425532824827cd75c11d3b41faf54e9704cfb3ca78`.

The buttons use a single native title line even when the container can grow taller. Let the title wrap inside the button. Allow the progress message and Stop to use their own line when a replacement is running. Keep each action, its keyboard and accessibility identity, its enabled state and the existing confirmation sheet. Compare the additional height of the replacement controls in French and Polish and inspect the actual restored column again.

## Loaded folder

Selecting a folder replaces the open button with filters. In English, Open Folder now fits but the filters still say “Folder Op…” instead of “Folder Options”. The narrow and wide control captures have SHA-256 `bd25dc90a36eb7c2bbc7b481cae5311bf2548d252173475bc62362fe6357c454` and `0636b9c59137126ff21a78b68ad672e2c4470b05c915baad07cb52d29df5a52b`. Reuse the width check on the actual menu. Keep one control with its full accessible title, all four bindings and no change to file access. File and folder names are user content and can be longer than the window.

## Results on macOS 26.6.2, arm64

The [foreground test procedure](picker-voiceover.md#reproduction-and-evidence) used a disposable Mac with no access to personal documents. Each local integration combines the change under test with the [private updater](https://github.com/Joncallim/mostlytext/commit/eb7d8da46ae6f1d61b8af14305b1763e2deb24c6). The uninstrumented app and the separate Release test host used the pinned dependencies. The identifiers below distinguish local integrations from GitHub commits. All digests are SHA-256. The reports and screen captures remain private.

### Failures and controls

| Local integration | First checks and repairs | Log digest |
|---|---|---|
| `6d912d275fd7` | Nine failures. Plain text stayed in the pending state and the two sidebar rows failed to wrap in English, French, Polish and Japanese. | `4920bb8dca50de9c1f61bdfddbd23bbadb90a2ca937691d69e2f9260db4cd098` |
| `ccc3d4716f4d` | Both tests passed after supplying the unsupported format explicitly and separating controls. The compact Polish placeholder still clipped in the app. | `db253c536641b23a8d18d273b586835512df35a5ccb2fce107751432bb5b6434` |
| `8bcc481ff93f` | A held parser kept the old plain-text explanation after Save As to Markdown. Changing the format now clears that message before the first result. | `de41e39d8f5200ac162e307c3be8929d9a96bb2403b86c260c3413edbd32d1a1` |
| `a5bd2d81289b` | Five tests passed, including the held parse, active marked text and both reveal cases. | `edbdbdf231f010ffeb07a3df2452e1a40a707170ed8461f789b650df7faaee8d` |
| `98010b5d7255` | The replacement controls failed the narrow check in French and Polish. The extra height was 54 points at 84 points wide and 56 points at 336. | `09312a763c0dc01723bc3896ccfa895eed8e89998a3f92ffa8c27ea9d47b4c85` |
| `5fb5330fc1da` | Six tests passed. The titles wrap. The visible and running controls fit within 84 points. The running case simulates 123 of 456 files in the model to exercise Stop and progress without writing. | `50052228686a58919a6e560dd6d178e64062a8e0a71175bea325470b027391ae` |

The first workspace run at `ccc3d4716f4d` failed twice in 108 tests. The reveal test assumed the editor would start more than 150 points from the edge. Both Markdown and JSON also failed on the earlier version (`6d912d275fd7`). A trace at `8bcc481ff93f` showed a 1,024-point window, editor at 148 and a visible list from 8 to 148 with 11 and 12 rows respectively. The JSON preview table started at 587. The test now finds the visible populated list to the left of the editor and requires that very list to take keyboard focus. It checks hiding, restoring, selection and source. The failing run, earlier control and diagnostic log start with `d484389b00c5a23f`, `d0b00bf67358dacb` and `091413d1413565b3`.

Independent review caught the stale explanation, a timing gap in the input test and missing coverage during a running replacement. The revised test waits for the Polish field itself to show “Szukaj w folderze…” → “Szukaj” → “Szukaj w folderze…”. It checks the same first responder, selection, marked range and text, including 地図. A diagnostic run measured widths of 375, 116 and 375 points (`0127e5d640df6c91`).

The Outline package passed 72 tests. A broader package run covering session and sidebar behavior passed 111 tests. The `5fb5330fc1da` host passed 111 tests in 15 workspace suites and 22 in the layout, locale copy and welcome suites. These selections overlap the smaller runs. The workspace and language logs are `739bf6cf89307b2ac42f7aff0bce412ef0d19470a4393da5bbf4c36c587547ad` and `4a612f87774a110911ba08df06190a507d3032d19b376d603e79b8e66077aec9`. The host archive is `6a391c1c14097cac36e03c1d9f7af298e4c37d61e868a1e3ad63f9aa0c33976c`.

The [earlier hosted Debug build](https://github.com/Joncallim/mostlytext/actions/runs/51451569542/job/158994056299) failed before running its classifier. The bookmark test lacked the testable app import for internal declarations. [The import repair](https://github.com/Joncallim/mostlytext/commit/75a4a9c09590c62bc0181b8e703815aef6c91809) changes no production visibility. The pinned Debug test build compiled both test bundles. The separate foreground host at `a5bd2d81289b` passed all 22 placeholder, startup and bookmark tests, log `a28324679fbb99d50880b4f8a428a78f4bc0e1d318d8c50ad5b0d72daabc290c`.

### Direct use of the Release app

* With a plain text tab, collapse and restore the folder section, move it down and back, then type “wor”, widen, type “d”, narrow and type “s”. The Polish field retained the caret and read “words”. The outline and preview explained the limitation using the quoted format name. The Japanese snippet picker also exposed all six translated names in VoiceOver captions, including separate clipboard and link entries. These checks used local integration `17e867ea8466999621c158d4da947c77eacb2956`.
* At `c59b8ce4a02d7c3eda6bbd90c4cea32b44ecdb64` (app executable `684dd86bfde42790648d14fa859a5f4b7a74102c077bb3433361df7552534ba5`), open the replacement controls and repeat the width changes. In French, “Ouvrir un dossier…” and “Tout remplacer” fit on two lines at the restored width and one line after widening. The chooser opened and cancelled normally. Polish “Zamień wszystko” also wrapped and returned to one line. The Japanese action names fit. The narrow French and Polish captures are `38da312535f159f7df97105519c8c267cfa9c7664c7e3922cc20d47cdcefd159` and `048b8ebb84b90a8e04ee1be115b83c88e38ad05c72e1d05a2f5d8940adbc0868`.
* In English, create a folder containing only Pebble.md with bytes for `# Guest\r\n\r\nspeckle こんにちは\r\n` in UTF-8. Search for “speckle” and enter “usual”. The app asked for confirmation on one match in one file. Cancel left the file unchanged (`16cc27d062af2d70ae6d05d8152434b6800e8cbbf977b2605ef4cd4bbd9d3a43`). Repeat and confirm. The result matched the independently prepared expected bytes (`ac4a6b64fe130843f2ed91a75818e65598f8361c64d79cb92e30311c6ee15d76`). Closing the temporary tab returned to the same 18-tab session, active document and saved position.

### Final menu check, 23–24 December UTC

The mounted check for Folder Options failed in all four languages at `baff8e8468a4`. Declaring multiline text alone still failed at `884fdd8d27c5`. Both widths measured 24 points high. The first two logs are `29d3ede0afaa9eb52c6247cca1a6a9e5a58841782cfd1145ef89603a2a1feb22` and `150fd7f0b817dff12a9cf40e21af07760e30d84fec2188f4668584d80939dbae`. The second app still read “Folder Op…” at the restored width.

The standard popup forced a single line. A guest comparison of menu styles showed that one button-style menu could lay out its own label. At a proposed width of 96 points it used 40 points of height in English, French, Polish and Japanese. At 336 it used 24 points. The label now takes the space needed and the arrow is hidden from the accessibility tree. The native Menu still owns keyboard and pointer activation.

The [final product change](https://github.com/Joncallim/mostlytext/commit/d28e3802d1efd7ccc7e55f0e72c163e5c4c1954b) with the updater produced local integration `1aba8bc95113f76a66fe51fdfeb297d33cd640dd`, tree `d097d08a0010a17d4980f504624c64343aa790d7`. The ordinary app executable digest is `5b7192565f7a66b185109acb4967f55db410b2020404f142180b1e051d10b54b`. The guest verified all 388 entries in the file manifest (`bd973815fcd104cdec2d849f0f7b7102db038dabc5a75b073bc703528d7cadd1`). The foreground test archive is `06d4279ca1edd5ea26417bf0cc1c1f1485319155c420d71862c628111a658d9a`.

In the ordinary app, choose the test folder again. The full menu title appeared at the restored width in English and French, remained readable after widening and wrapped on return. The initial VoiceOver text search stayed in the editor. Moving the VoiceOver cursor to the button with Control–Option–Shift–F5 identified “Folder Options” and “Options du dossier”. Control–Option–Space opened the menu. The captions followed all four English choices and the first French choice. Escape left the settings alone. The pointer opened the same four actions. The original test files, the separate replacement result and the saved 18-tab session were checked after use. The English and French capture inventories have digests `8dec66ef55539a4182a52ae84481caa1a9a5c8904e81330c51df09502ab2d24d` and `8a0d0f18fff8c21e9acbfe094d87020aea5b96dd5ce64d290e7542cf56ba97ed`.

| Serial Release checks on the final integration | Result | Log digest |
|---|---|---|
| Sidebar, changed format, composition and focus | 6 passed | `4a0b7b3d0f94d3c5c307ceded8799f57c33fb836459da1210cedb960a5506b35` |
| Workspace, including the focused cases | 111 passed | `497032f294544688f3862daad71e395b4ce14d823b686b7dfef579a8acaa5c6f` |
| Layout, language and welcome | 22 passed | `9dc686bc39eabdb066b7599a2302476026bcbc88d54c819a4101fd72f7e0afaa` |
| Startup, bookmarks and placeholder cleanup | 22 passed | `c609e617f891e9fc41d9dd0e3d7553acce8e01cb2d8234c45718789ff5cc2036` |

On the branch, both pinned Debug test targets built. Strict lint, formatting, 43 language tool tests, catalog checks and both compliance modes passed. The locked Release app and CLI built together. The compiled check found 746 distinct keys in 16 catalogs with no missing routes. These runs do not qualify the signed release, complete the walkthrough of the entire app, establish linguistic review or replace the cold-start automation gate.
