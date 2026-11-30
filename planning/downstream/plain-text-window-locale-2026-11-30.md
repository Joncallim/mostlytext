# Plain Text follows the window language

The descriptive Plain Text label can remain English in a French view. The
catalog already has French copy, but the registry resolves its stored name
once, based on the process language. The rest of the Settings and document
views use the presenting view's selected language.

On baseline `43145780`, Settings lists the stored name and the document badge,
unsupported Preview and Outline copy it directly. Resolve the built-in label
through the existing FileCore catalog at the view boundary. Keep the stored
name as the process-language value for existing callers. Distinct names supplied by custom format registries and technical names such
as Markdown remain verbatim.
Refresh the Outline's presented label when its window locale changes.

Use the existing compiled-catalog fixture to prove that an English process
can show the French label and can switch back. Check Settings, badge, Preview
and Outline consumers in the app build. The protected French-language session
still owns installed layout and accessibility acceptance.

The first locked Release fixture resolved the real French catalog in isolation,
then failed when the view-facing lookup still returned the process's English
name. After the fix, all nine focused FileCore tests passed, including the
French lookup, English switchback and custom label control. The app test checks
the menu's current, automatic and selectable labels against the packaged
French FileCore catalog.
