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
