# Keep the saved selection with the document after Redo

## Owner summary

After Undo and Redo, reopening a saved draft could select an older
character. Typing immediately would replace that character. Keep the
saved caret and selection in step with edits while the window is
already marked as changed. Reuse the app's existing session writer.
Do not add a second writer, a new file format or a timer that fires
when nothing changes. Preserve normal Quit, draft protection, input
in progress and every older publication refusal.

## Reproduction

[Issue #17, 24 December](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8028270746)
records the ordinary app, exact input and output identities, first
finding and the two controls. The combined app used the session code
at [05c522e7](https://github.com/Joncallim/mostlytext/commit/05c522e7ed3d2b39bb7466557015b8be38690642).
This corrects the interaction of the [E04 selection handoff](../../../epic-04-implementation.md),
[E22 primary selection](../../../epic-22-implementation.md) and #17
session publication and recovery ownership (F20 and F23). Preserve
[release hardening §12](../../../RELEASE_HARDENING.md).

1. In a fresh disposable profile, open the file below with one final
   LF. In the first heading remove and retype its separating space,
   insert `trace ` and save. Undo, wait for the save of the draft,
   then Redo. Do not press Save again.
2. The screen showed one caret at UTF-16 offset 9. After at least 38
   seconds without further input, disk and draft both contained the
   edited 75 bytes but the session still selected one unit at offset 2.
3. Copy the app state while quiescent. A normal Quit and reopen put
   the caret at 9. Relaunching from the preserved pre-Quit copy selected
   the space at 2. Typing **v** produced `##vtrace Section 00000`.
   Undo and Save verified the original edited bytes. This was a copy
   of persisted state, not an induced crash. A prior large-file
   observation with an intervening activity gap did not establish
   whether the session could catch up by itself.

```markdown
## Section 00000

Paragraph 00000

## Section 00001

Paragraph 00001
```

## Correction and limits

Window document observation already wakes after a mutation. Changing
the title, URL or edited flag schedules the global session writer.
Typing, replacing a selection and replaying an edit from dirty to
dirty can change the document generation without changing those
fields. The local tab writer protects the recovery bytes but has no
authority to write the global selection record. An already published,
in-bounds range is still a valid selection in a later document.

Use the existing registered-window observation to notice changes in
the dirty document's lifetime and generation, including conflicts.
Schedule a fresh global snapshot when this changes. Keep title and
represented URL updates confined to actual title and identity changes.
Do not write synchronously during typing or react to selection-only
moves. Coalesce rapid changes through the existing delay. An
unchanged observation must be inert. Preserve explicit publication,
termination's ownership of its lane, generation checks, cleanup
barriers and the last good record on failure. The existing capture
must still reject provisional input and take only the committed
primary selection from the matching document.

This is an eventual update after a pause in editing. An interruption
before the session writer completes can still see the previous
snapshot. It is not an atomic transaction across recovery and session
files. No additional text, credential, source or personal path is
stored. No network access is added.

## Publication order

Independent design review identified a starvation case. Restarting a
timer on every edit would keep pushing back the initial record for
a new draft. Reuse the existing 300 ms task and preserve its original
structural deadline. Only a timer waiting on later edits can slide.
A suspended writer must validate its own document generations as
before. A dirty edit that arrives while it waits requests one follow-up
if the snapshot loses that race. A successful live snapshot satisfies
the request, including one made during explicit Save As or rename.
Wait for outstanding explicit publishers to finish before starting
an edit-only write. Leave Quit's cancellation, drain and bounded retry
in charge. Never spin after a recovery or publication failure.

A window with unresolved cleanup still blocks the global record.
Remember a waiting edit and observe the cleanup transition, including
success in another window, without polling. Do not revive a timer
retired because a refused stdin publication left an uncertain file.
A genuine subsequent edit may arm a new timer. Hidden stages and
closed controllers cannot request a refresh.

## Verification plan

Run a failing-before regression with a real controller, workspace
and editor, isolated state, and the app's scheduled save. Verify the
second dirty generation, clean and dirty selection, recovery text,
no duplicate scheduling for an unchanged observation, unregistered
or closed windows and normal termination. Rerun session interleaving,
blocked recovery, launch, selection and restore controls. Repeat the
ordinary file sequence including the preserved-state restart. Stop
on stale source, lost history, failed restoration or interference with
explicit publication. Keep the exact signed-app checks separate.

## Late selection and composition

A user can move from a selection to a caret and begin composing
while a publication is waiting for recovery. At publication, use the
most recent committed primary range belonging to the captured
document. Never read the provisional caret, retain an old selection
just because it still fits, or derive a reading hint from marked
text. A second publication during the same composition must agree.
Retain the existing validation of tab, lifetime, text and generation.
A cursor move alone must not trigger a new write.

Extend the mounted reading handoff test. Keep the original clean
file case. In a dirty file, start from an in-bounds selection. Move
to the end immediately before composing inside the held writer.
Before attempting a second publication, inspect the saved range,
epoch, recovered source and absence of a reading hint. If the
selection is stale, use the same pre-composition selection as the
initial snapshot when refreshing the range. Skip geometry refresh
until the marked text has ended. No new observer or timer is needed.

## Distinguish stdin recovery from session readback

A user piping a draft into the app must get an answer only after the
app can restore the text. The test first prepares recovery on a
background task, then checks how the app handles an uncertain session
write. Its original five-second poll could expire before the session
test even began. Preserve [the first failure](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8030248521).

The command server allows 40 seconds for acceptance. Its five-second
main-actor handoff and individual socket write limits are separate.
This test calls a fresh receiver directly and includes neither
transport step. It cannot establish total CLI performance.

Use one monotonic deadline from before submission until after the
handler finishes. Keep the five-second limit from recovery completion
to the finished answer, inside the same overall ceiling. Observe
the existing recovery hook before publication, including a still
hidden window and a nonterminal mailbox. For this new request, the
receiver's completion callback follows admission finish. Await that
signal explicitly. Require the terminal event, exactly one write,
no leaked stage, the right visible owner, and all the original
readback and restart checks. Report time in both phases. Leave
production timing, persistence, general wait helpers and the other
tests unchanged.

Use a private test build to hold both recovery flushes without
replacing either. The original wait should fail before any session
write. The new observer must still verify every outcome. Also hold
the publication phase and require failure. This is a controlled
interleaving. It cannot reconstruct the original transaction times.
Repeat the wider tests without a competing build or injected waits.

## Verification on 24 December 2026

### What the checks found

With a registered controller, real window model and editor, start at
`hello`, edit to `he llo` with the space selected and return to
`hello` with the caret at 5. Update the document observation and let
the scheduled writer finish after each edit. The reproduction sets
the two editor states directly. The ordinary app check below uses
the keyboard, Undo and Redo.

* At `3153f590` the test failed with four observations. The record
  remained at (2,1), the publication count stayed at one and the
  immediately read recovery contents had not yet caught up. The
  separate app case shows that the local recovery file can catch up
  while the global selection still remains wrong.
* `b00a56ce` passed all seven original controls, including exact
  selection, recovery epoch and text. Independent review proposed a
  first paste in a new draft during another window's failed cleanup
  and a further keystroke during the first retry. At `aa9020ff`
  both failed. Existing drafts caught up on cleanup but the new
  draft got no record. Typing cancelled the retry before the
  original session was ever published.
* Give the initial structural change priority until verified. Retain
  one pending request on a cleanup refusal. At `f6bf721a`, the
  earlier cases passed including the new draft restored from its
  own recovery epoch. The next review added an explicit writer
  suspended over the retained timer. The timer took a competing
  snapshot. With no further edit there were three captures and two
  writes instead of one each. With an intervening edit the explicit
  writer exhausted its last attempt.
* Separate the waiting state from the rule about sliding deadlines.
  Both kinds of timer now yield to explicit publication. A verified
  snapshot retires a waiting timer. A competing, ambiguous stdin
  handoff retires earlier requests. A genuine later edit can still
  request another one. Existing validation of lifetime, text,
  generation, order, captured selection and cleanup remains in place.

### Reproduction environment

The local test host is a projection of the pinned arm64 macOS app.
It uses Swift Testing instead of the product entry point and runs
the named test sources inside the app module, with isolated stores.
It cannot establish normal app startup, native XCUI coverage or
signed-app acceptance. Use the MacDown2 scheme with the dependency
lock and run the following tests serially in a disposable macOS 26
account. The new tests are in SessionViewStateRoundTripTests, with
the pending stdin case in CommandStdinIntegrationTests. Inspect
session membership, primary range and epoch after cleanup and
restart. Do not replace the first failure with its passing follow-up.

| Revision | Guest log | SHA-256 |
|---|---|---|
| 3153f590 | red122-before | `77537ccf61650faa6368607637cf5f052d98a7d17f048cdd5cff11cb10f316f2` |
| b00a56ce | live122-focused | `ac86fd98a0125f283584e96a861aa0cb5a705aa4767bc773fc09e9c872940712` |
| aa9020ff | blocked122-before | `e6537193c7863b2a00cfca9b13b2679722b21c710f54c4ea7432eb821b9e34ba` |
| f6bf721a | priority122-before | `e0a1b9a97075be112a4c2d7e38f4a64bf9f68e7cc4ccf64c47bc78dd5f954018` |
| c2d9c67e | yield122-focused | `7cca8fa8f8fdc77a1e54184bbfc3be6c650be6414fc317db043c9d51def36d1d` |
| 53acbd43 | pipe128-before | `a4041bdc60a1bf0465f617ef75fd32776613b74fa00e50211cd8451ce0000b9a` |
| 090b279f | guard128-focused | `d20e5e1da9e053e2186a6f7e288d064d29b2c7306bfbd17221bf8ea224809b13` |

### Check a rejected pipe while a visible draft is saving

Both explicit publication controls passed at `c2d9c67e`. All eight
tests in the two focused suites passed. Independent review then
found a different overlap. The former refused-pipe test held a
pending timer before it took a snapshot. It did not suspend the
writer after recording draft recovery but before listing that draft
in the session.

At `53acbd43`, four of nine cases failed at
CommandDocumentAdmissionTests.swift:231. With an absent or unchanged
session file, releasing the captured save during or after admission
lost the visible draft ID. A competing file survived. The repair
retains one request when command staging invalidates a live,
already captured save. A verified publication or an uncertain file
handoff still retires it. An unstarted timer keeps its own deadline.

At `090b279f` the same nine combinations passed within the eight
focused tests (25.929 s). The source re-review found no further
issue in that overlap. Release test executable SHA-256
`c939220e3e6652f07d2c4df7424ff0282bed1a54ce83ba1225a6ab3f1ae4e45c`.

### Broader Release checks on the recovery branch

* First direct launch of the test executable for the broader group
  reported an inactive application. The opening test failed to make
  its window key before it could finish. A sample then showed
  `presentOpenFailure` in a modal alert about a missing file. The
  operator stopped just that guest process. Keep this failure. It
  does not establish why the application lacked focus.
* Launching the same bundle through Launch Services with foreground
  activation confirmed passed all four combinations of
  `earlierFileOpenPreservesLaterTyping`. The temporary wrapper
  initially looked for the Swift Testing result only on standard
  output and exited 86. The success line is in standard error.
  Subsequent checks read both streams and require active startup.
* In the foreground with the per-app French preference retained,
  133 of 143 tests passed across 23 suites. All 19 failed assertions
  in the remaining ten tests compared French text to English strings
  in CloseSheetContextTests and EditorStatusBarViewTests. Changing
  only this disposable app's language to English passed both suites
  (28/28). This leaves the original suite run failed and makes no
  claim of a native translation review.
* The three-window occupancy control passed within the French run.
  It recorded three file and three parent descriptors. Over 20 bins,
  the initial bound run recorded 51 interrupt wakeups (the last
  thirteen bins had one each). The same open windows recorded 21
  unbound and 21 rebound. The external positive and closed-window
  checks passed. This is a limited process sample on a test host.
* Separately, all 73 external-file tests passed in 13 suites.
  For 1,000,000 and 10,000,000 bytes the rename-to-model-and-editor
  times were 173.126 and 245.847 ms. The measured debounces were
  162.814 and 164.024 ms. Reconciliation after debounce took 10.092
  and 81.451 ms. These are individual samples.

| Revision | Guest log | SHA-256 |
|---|---|---|
| 090b279f | guard128-scope | `b55fd5966cd5d5db230fba0f15e6542fda253825dcd7cf4205367d7fd00fa4dc` |
| 090b279f | blocked129 | `30cf898aaa081cc952d6cff39662e6963bb80e55c4e421765c70e5a33d5c29b7` |
| 090b279f | scope129-first-stop | `7bc0c138bdb9fbd71d63f96a3051d15dff5a7caf5f9b23239b9a0a15d9655ecc` |
| 090b279f | guard128-focus129 | `7e9155ee1683f9633182d143f0e364e96f9688f449cf3bb4fb979c88b6ff4e56` |
| 090b279f | guard128-scope130 | `c1667185cfaec5147bcf08cf1817b526904534e9134b9150321cc5d89a3c6a5b` |
| 090b279f | guard128-english130 | `f8a149ef6147d441f9bcb51f3fafc158123ae9a496994a111d61a55d114e1858` |
| 090b279f | guard128-external130 | `fbc72586868ca4b34e24a7d2b9cc947f9d225a32e9c708412f0e737f4a1e06e2` |

## Composition during a recovery save

At `2e2284a1` the mounted Release test held the writer after taking a
snapshot of a dirty document. It captured (3, 2). After a move to
(2285, 0) and the start of composition the first saved range still
read (3, 2). Both range checks failed. The clean control passed.
Log SHA-256
`360f8c767095229b0048456a18041a8af3be358c8f85fed4b72877d7a4019916`.

At `2568896d` the late reading refresh now uses the same committed
primary selection as session capture and skips provisional reading
geometry. Eleven focused Release tests passed in 43.007 s, including
the first and second saved range, epoch, recovered bytes and absent
reading hint. Independent review found no further blocker in that
correction. Log SHA-256
`7c2153d9abea70c005c30c13daf4897c71fcf324b4ea100a66a13654aeda52b1`.

## Two different failures in the wider run

The [first combined Release run](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8030248521)
on `2568896d` passed 307 of 309 tests. It included session recovery,
command admission, external changes, window ownership and editor
geometry. The narrower Debug run passed 113 of 113 in 18 suites.
The 12 command and grouping tests passed in isolation.

### Window lifetime

On the same executable, run
`openingAnAlreadyOpenFileWithAnEncodingRereadsItThroughTheReopenPath`
immediately before `groupingSelectsOnlyTheSavedTab`. All three grouping
cases found an extra first window. This pair involves no pipe input.
The encoding fixture had removed the files while leaving its window
eligible for native grouping. At `4111e081` each of its six cases
closes its own windows before removing its directory. The grouping
checks for membership, order and selected tab are unchanged.

| First observation | Log SHA-256 |
|---|---|
| Combined Release | `23545673e8c99aaaf95f697539ec87d1bdadcb361aa2f46d5363efe943c26a7b` |
| Focused Debug | `79660d783d6e45864de4fd93d7100dfc40ff75ec0027d3d608c4c9d5b8b390f7` |
| Isolated encoding and grouping pair | `bee171858cc36d021f9d0daf5e50aa14c770381de2c789381716205a65513f86` |

The unchanged pair then passed on `1d01fba0` (5.223 s), including
the exact three selection cases. The independent review checked that
each fixture closes only its own window and that Find does not retain
an extra controller. Log SHA-256
`234775b899a542cfea5eb4b6c455621d7392ac0faeaffa61a7cf0b01db7b895c`.

### Time spent waiting for a piped draft

In the first guest run, the partial and replaced observations failed
inside the five-second mailbox wait. The four cases took 20.985 s
together. Another build used the same volume. The guest file system
reported 4.630, 3.964 and 3.977 s flushes and an 8.879 s wait around
the failure. There is no per-process recording of those first
operations.

On the original executable, a scoped file-system trace on the same
Mac identified two full flushes per recovery ledger replacement.
An isolated four-case trace recorded eight such calls, 0.022 to
0.128 s each. A wider trace during a build recorded individual full
flushes up to 1.329 s. Neither trace reproduced the first timeout.
Sampling missed the first process and a second sample was
inconclusive. The isolated suite's timing alone cannot establish
what delayed the first two cases.

To distinguish a missing reply from delayed recovery, a separate
Debug test copy slept three seconds just before the file flush and
three seconds just before the directory flush for recovery-fences.json.
Both real barriers still ran. The observer kept the original failure
and continued checking through completion. No forced delay or
instrumentation is included in the application.

* Without the holds the four original cases passed in 1.680 s.
* With the holds each original wait failed at 5.005–5.007 s. At
  expiry there were zero session writes, zero staged controllers and
  no terminal reply. All four terminal replies arrived at 6.271–6.747 s.
  No subsequent recovery, readback or event assertion failed.
* This demonstrates why the poll could fail during legitimate
  preparation. It does not prove which operation delayed the first
  run. Preserve that incident for release review under §12.

The revised test observes the existing recovery checkpoint and the end of
the admitted handler. It checks a nonterminal mailbox and a hidden
window at the checkpoint. It measures publication separately and
requires every original result. The two checks are bounded by one
deadline. A duplicate command or a waiting client has different
semantics and does not use this test helper.

| Local diagnostic record | SHA-256 |
|---|---|
| First guest trace of command writes | `aa6c67c6c46b1bfc10444badb3ac7c47ca271773618dc76e73a957b60cce8e4a` |
| Four-case trace | `7df079b68096d4e0ff3146cf9942aeec0da1dcf6aae346839fdbdf260754a8e4` |
| Wider trace during a build | `53f857400e7f81ca154fd4b86b161a4ab3c5a05042c862bc21aa83c9930f2b25` |
| Observer patch outside the repo | `7263e394b65ed42eb8936c52c368e756475cce77740092fb266da9908536d78d` |
| Observed Debug library | `8fe42afb94327eabe99db8638c6ed0ed77f625723268964357959834a400efff` |
| No hold | `67c6382f33ddb84a55d6de320467904f0711a21598b882f9137089af3fb33068` |
| Both holds, all four failed | `5f56dd44c5aac9d60d3c2b17b80271328333964cf6917640168deb5a9975fcb6` |

The last bounded run used the unchanged earlier executable
(`9dc7f7eff700a22f114ab94f80cb6936299b03ae17d6fc453f657374f8606453`)
while the combined Release app compiled on the same external disk.
Nine fresh foreground launches ran all four original observations
each. All nine passed. The process trace captured 72 full flushes,
the longest 62.737 ms. Neither the host nor the guest recorded a
matching long file-system flush in that interval. A concurrent
build alone is insufficient to reproduce the problem. Preserve
the first timeout separately from the deterministic two-hold
control. Trace SHA-256
`ea4d0abbc452f9a7b202ae6652392a3cf785c25f14a243baf6b13408882a6193`.

### Positive and negative controls

At `9494f8a4`, review found that matching a controller's recovery
epoch alone would allow an invisible owner or a second window.
At `e86561e8`, require exactly one visible owner on success and
compare the live draft ID, epoch and UTF-8 bytes with the restored
document. Compare the competing epoch after a refusal and after the
scheduled save has drained. The focused re-review found no further
issue in this test.

A separate Debug projection of `e86561e8` exercised the same four
observations. The checks distinguish in-flight work from a real
publication delay or invisible document.

| Control | Observed result |
|---|---|
| Unmodified timing | All four passed in 1.786 s |
| Three seconds before each recovery barrier | All four passed. Recovery took 6.293–6.559 s and publication took 0.021–0.069 s |
| Delay after the recovery marker | Four expected failures on the five-second limit, 5.620–5.831 s |
| Order out the newly published window | One expected failure, specifically the successful draft's visibility |

No injected pauses, window changes or environment flags ship. The
Debug library hash identifies the test code. The launch executable
by itself is insufficient because Debug uses a separate library.

| Local diagnostic record | SHA-256 |
|---|---|
| Diagnostic patch used outside the repository | `d70b5aacd3fefe5cd3a395337a7e271d0e5d0563f18efeb80ee230547881b1e9` |
| Debug library | `5596d8405f8393b56e5f9f0ef0410f9ae40a2915be19c614651ad56d94b738e0` |
| Original timing | `2df49e2d865e104f59364a22cfa324b46422e8510ae858e0493b0aed9a6de5d2` |
| Held recovery | `408565da59145b49d4525abbb027f376ce605b635c4567668ae0b0b01cd7221b` |
| Late publication | `6a24b2cc92b9a8352638e7d07e5c140c669c773d1b9bbb30269fef759e4fe1ae` |
| Hidden window | `057862befff92644a67bffd632a3f554fcf321d9fb6336d0d5c7c6eeb982e874` |

## Combined application checks

Run the serial mounted Swift Testing host in the foreground on a
disposable macOS 26.6.2 arm64 Mac. The normal application launch and
signed distribution tests remain separate. At `1d01fba0` the
Release build passed all 328 tests in 52 suites (298.811 s). This
includes both focus transfers, tab grouping, dirty recovery,
composition, Save As, command admission and external writers. All
four ambiguous session outcomes passed in 1.552 s with no concurrent
build. That single result does not explain a prior timeout.

| Release guest · 1d01fba0 | SHA-256 |
|---|---|
| Test executable | `112f9707af85f9f4d8478f02acd59757044ff00372831da082db9a4b296d5c20` |
| Combined run | `6a7940f79f077371275713794e19591fe46b5906f2833be7b204fd443fa88813` |

Atomic replacement reached the model and editor at 160.906 and
239.164 ms for 1,000,000 and 10,000,000 bytes. These two samples
include 150.888 and 156.386 ms in debounce, then 9.756 and 82.561 ms
in reconciliation. A separate check used three windows, three file
and three parent watches. Whole-process platform idle wakeups were
179 in 20.684 s, 156 in 20.894 s with watches detached, and 152 in
20.967 s with them reattached. A real change reached the editor.
These measurements do not establish a final signed result.

### Verified command and editor checks

At `e86561e86142c0ad32e4b3204748cbe2f18cb0fb` the serial app test projection
ran the same 328 tests in 52 suites in each configuration, with
no skips. Both used a clean foreground process on macOS 26.6.2
in the disposable guest. No build ran concurrently. The test host
mounts the app with a Swift Testing entry point. It does not replace
normal launch, the hosted Xcode checks or the signed app.

| Build | Passes | Seconds | Recovery preparation (ms) | Publication (ms) |
|---|---:|---:|---:|---:|
| Release | 328 | 302.669 | 262–298 | 20–60 |
| Debug | 328 | 315.169 | 263–323 | 13–69 |

Each row measures the four observations of the uncertain piped
draft. A clean run does not change the result of the original wait.
The earlier test setup had a redundant optional unwrap in an
unselected sheet helper. The Debug test host drops that unwrap.
An initial inspection looked for a complete string that the
optimized executable did not retain. Checking the command helper
and assertions and reading the actual timings verified execution.

### External file controls on the same test builds

Each atomic replacement starts at rename and ends at the model and
editor. The times below are single observations, not percentiles.
Total time also includes delivery of the event and queue overhead.

| Build | Bytes | Debounce (ms) | Reconciliation (ms) | Total (ms) |
|---|---:|---:|---:|---:|
| Release | 1000000 | 154.905 | 9.288 | 164.394 |
| Release | 10000000 | 154.398 | 86.374 | 240.996 |
| Debug | 1000000 | 152.491 | 118.845 | 271.753 |
| Debug | 10000000 | 151.993 | 1000.365 | 1414.226 |

Three open windows held three file and three parent watches.
The positive external change reached the editor. Whole-process
platform idle wakeups are shown as counts with elapsed seconds.
The middle period keeps the windows open and detaches the watches.

| Build | Attached | Detached | Reattached |
|---|---:|---:|---:|
| Release | 137 in 20.580 s | 153 in 20.627 s | 159 in 20.852 s |
| Debug | 156 in 20.517 s | 159 in 20.700 s | 160 in 20.830 s |

| Local record | SHA-256 |
|---|---|
| Release test app archive | `6687fed10d0cd2d161daba494e6ec234717a783f91cea6ff45db409c82141c9a` |
| Release test executable | `d089db5cf44233d1adde8f30dc8667369309bf71c1b346dd8ce6accec37f1e2f` |
| Release log | `6dd51c7de1830cc0c53354ef815bb94de345be609159d89913824cd424462216` |
| Debug test app archive | `a65d960fff60fedc2d81b4143f56461d76d0f709446c10a67a92025ce2964777` |
| Debug test library | `54f8eecb1a1222e0ec4829dd5ff36bf4027712f70fe0eb069f4d0792eaa43355` |
| Debug log | `fb6816c5c18a0b620db1c7a32d974348fbb87570bcbf159dec5de8ebdf26754d` |

## Normal Release application

The application used the combined recovery, editor, Find, file and
diagram changes. The local integration commit was
`671e6bbcb613009b9d10645c3df421318aa7d498`, built from
`82ce289be0f0d8c380cef87786bfd2ac10fc3e27` and
`e86561e86142c0ad32e4b3204748cbe2f18cb0fb`. Its tree was
`6118d663dea7facdf6abeefe95d6474cdec4c87a`.
This checks the regular Launch Services entry point
in the disposable macOS 26.6.2 guest, with an ad hoc signature, a
fresh application profile and a disabled update key. It does not
qualify an installer or a signed release. The test host above is
not part of this app.

| Identity | Value |
|---|---|
| MacDown2 tree | `39165c752b731f58d3e085f046e0d0159d189c43` |
| Executable SHA-256 | `66b1423b6c43328a77be2d81445e0cfe3e28f9ed16a17b943ab9da75f10722be` |
| Private test archive SHA-256 | `7aad3a85a552a7f7ec0eadc75ce533903879c99546902f917a1a7f90b1b96759` |

The locked Release app and standalone CLI built. The bundled helper
and document declarations matched. The compiler inspection found
all 748 distinct keys across 16 catalogs and the 3,014 packaged
lookups and format comparisons passed. These checks do not establish
language quality or the string freeze.

### Type at the recovered selection

Open the 69-byte fixture from the original issue receipt in a fresh
profile. Move past `## `, press Backspace, type a space, then
`trace ` and save. Inspect the disk file, the draft bytes and the
single tab's session record independently. Use normal keyboard
commands for Undo and Redo, with no intervening focus change.

| Observation | Disk | Recovery draft | UTF-16 offset, length |
|---|---|---|---|
| Save | Edited | No live draft | 9, 0 |
| Undo | Edited | Original | 2, 1 |
| Redo | Edited | Edited | 9, 0 |
| Forty seconds later | Edited | Edited | 9, 0 |
| Quit and reopen | Edited | No live draft | 9, 0 |
| Open the pre-Quit copy | Edited | No live draft after reconciliation | 9, 0 |
| Type v and Save | With v | No live draft | 10, 0 |
| Undo and Save | Edited | No live draft | 9, 0 |

The copy was taken while the app was idle before Quit. The session
hash and recovery directory contents matched before and after
copying. Reopen it with the same test file after checking the normal
Quit path. This simulates reading the on-disk state without a final
quit write. It does not simulate a crash in mid-write. The new
heading was `## trace vSection 00000`. The separator survived.

| Fixture or text receipt | SHA-256 |
|---|---|
| Original file | `01f0d63d45de3a36679a348b3685b092def700e94da0e85fcadebbda8ca149d4` |
| Edited file | `835fe3116872e8a2468155afd85823a07de513219b80b57c4fe5e521a312908a` |
| File after typing v | `3f911915bc028dc5621a1d10d7bca8733754d56c3ccc0151bdbcdf38989e40e2` |
| Session after Redo and at copy | `eabf16bb9e8987ab45536751f373082b70e1845ac3d842d1f798ea94570d61e5` |
| Pre-Quit copy receipt | `4a2de125d0e58f4653d9c1e706a47bdd88d90af5de295a234360eaf2be3a2bd5` |
| Ordinary reopen | `538402bd43510d822d294856dc2483bd9cffb7ef21d7d751e5c58cd85c85de4d` |
| Restore from copy | `9069aa73b18c7b5d4b8a516b8c47084a56d969c1386bddc73e164cbfff5c966d` |
| Save with v | `ac4314c4423ad50829f1aff390c3e4f2c5a6052e926671dfc3a6b5c645596d83` |
| Undo and Save | `b433b966bb87b232bbb8904ad446138317ec2fa66b5c2af18dd1293c62d6787c` |

### Editing focus

The ordinary Format menu disabled Markdown actions when the empty
Find field had focus. Typing `zz` went into Find. The actions returned
on Escape and on a second Command-F. An early pointer probe struck
the sidebar header and two letters went to the editor. Undo and
Save restored the full edited hash. Some clicks during menu dismissal
did not establish the intended focus. With the actual sidebar
field's caret visible, Bold was disabled and clicking the editor
enabled it again. These observations supplement the
[unchanged automated test](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8032226678)
on the earlier Find fix.

### External writes, recovery and close

All of these checks used the normal app in the disposable guest.
No timer override or test launch flag was set. Generate sections
0000 through 0249 using the following pattern with a blank line after
each paragraph, UTF-8 and LF line endings. The full fixture is
13,000 bytes. The short fixture has ten sections and 520 bytes.

```text
## Heading 0000

Slot 0000 has exactly one record.

```

Use a separate process to change `has` to `had`, `got` or `saw` in
section 0001. Inspect the live text, the title and native close
sheet, the session, recovery and disk. Several early session samples
preceded adoption of the replacement. Check the settled record
separately. Time between these manual samples is not a latency
measurement.

| Action | Result |
|---|---|
| Select Slot on line 403. Write in place, then atomically replace the file | Both settled at (5217, 4) with section 0100 visible in the editor and Preview. The base hash matched each new file. |
| Replace the selection with mine. Replace the file externally again | The conflict banner and close sheet appeared. Cancel kept the draft at (5221, 0). Disk retained the external bytes. |
| Keep My Changes, then Save | The first action kept the document dirty without writing. Save wrote the exact local version with no self-conflict. |
| Append local, select the last three letters and shrink the backing file | The draft kept (5223, 3) through conflict. Use Disk Version removed the draft and clamped to (520, 0) on the last line. |
| Replace the file 25 times | The base matched the last 13,000 bytes. The caret stayed at 520. One file descriptor and one parent watch remained. Three process samples each had 43 numbered descriptors. |
| Rename within the directory | The session and title followed the new name. The file identity, visible lines and caret survived. |
| Type keep, then move to a different directory | The app showed that the old backing file was unavailable. The new location retained the original. The original path stayed absent. The draft matched all 13,004 bytes. |
| Refuse Documents access on Save As | Collection paused at the macOS prompt. Denial produced a permission error and retained the unsaved draft. A second Save As under the guest home wrote the exact draft. The session changed to the new path and a new recovery lifetime at (524, 0). |
| Open another tab, edit line 403, change the disk, then remove the backing file while the conflict-close sheet is visible | Use Disk Version and Close left the tab open with the unavailable banner. The 13,004-byte draft survived at (5221, 0). Recreating the file with different bytes restored the conflict. |
| Choose Keep My Changes and Save at close | The edited file matched the draft. Only its tab closed. The rescued tab kept its file, position and recovery lifetime. |
| Reopen, type notes and create a new conflict. Use Disk Version and Close | The external file remained byte-exact and only the intended tab closed. |
| Close during 120 replacements | File and parent descriptors were present before the burst and gone at replacements 90, 105 and 120. The final bytes matched the last writer. Only the rescued tab was in the new session. |

After Quit, the saved session hash matched the settled pre-Quit
record. Restart restored only the rescued document at (524, 0) with
scroll offset 250. Its file, the moved original and the closed file
all matched independent expected hashes. The first check after
restart still required the path used by the second tab to be absent.
The corrected check required that tab's actual file and digest.

This confirms closure during active writes. No instrumentation
identified a particular internal debounce or missing-file timer in
that frame. The candidate, timing-specific and repeated full-suite
checks remain open. The 64-record local observation table covers the
editor, input, save and external controls on this build, including
intermediate and failed observations. Its SHA-256 is
`1657f234bdf938f3ab4b3d0b568429fa2587bb78a1a9001db6b1431cb84af50d`.

## Interrupted startup tests · 27 December 2026

An earlier file request must leave later typing in the new document.
The test for this behavior could delete the first document while the
open was still waiting. That could leave a missing-file prompt over
another test. The repair changes test setup and cleanup only.

[The first complete run](https://github.com/Joncallim/mostlytext/actions/runs/52071651537/job/161007649952)
on `2973749e` reached its 75-minute limit. The [original log and timeline](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8115841475)
show two failures of the two-second setup wait before the test asked
for a new tab. Between them, the app constructed an open-failure alert.
The next test closed the newer window but failed its key-window check.
The last visible case started the update consent test. The log lacks
the alert's URL and a stack at timeout. Keep the cause of the initial
delay and the exact sequence on that host open.

On a separate macOS 26.6.2 virtual console, the following controls
distinguished two test defects.

1. With the same ownership test on `b9ddb7ae`, hold its synthetic
   startup task until the existing wait expires. Observe the request
   after the failing method exits. Intercept only the matching URL at
   the point that would create an alert. For both new and already open
   files, the temporary file was gone. Each request contained two copies
   of its URL and reached the missing-file alert twice. The diagnostic
   returned before showing the modal and waited for the request.
2. On `20f0913d`, remove just the wait for the open from the new helper
   in a temporary test build. Force an early throw in the fixture.
   `aFailedSetupDrainsTheOpenBeforeRemovingItsFile` found no editor
   instead of “original”. Its final safety wait still prevented a leak.

The revised tests park their own prerequisite on the main actor before
requesting the open. They release it and join the request on success and
on error. The real five-second folder callback, key window, native tab,
typing, source bytes, draft restoration and consent order checks remain.
An independent source review checked the error path and the ordering of
the keyboard and startup assertions.

With neither diagnostic change present, the six affected methods passed
in Debug (10.425 s) and Release (8.491 s). The wider serial selection
passed 36 methods in each configuration (69.963 s and 57.850 s). It
includes those six, both owning suites and the unwrapped editor at
positions 4, 34, 54 and 60. All four tab and existing-file combinations
ran in each selection. Xcode 26.6 used the committed package versions
and application tree `e0e11d22a53ce88ed1f2d274af45ab7cfc2e6252`.
These were foreground Swift Testing runs with a guest-only entry point.
The normal app-target suite and installed signed build have separate gates.

| Serial test selection | SHA-256 of combined output |
|---|---|
| Original setup, held past its deadline | `581befc94f5f9b599785db7e495bfcb15c713862d84f37148d875561a5296224` |
| Early error, helper wait removed | `2416f543b7ffd3b436f5156806da5a623b2d07d93a19ae24fe37bbcfcb50bcc1` |
| 36 methods in Debug | `df06baf124fe39b15cf8f0e7f3b19365983eb29ca8db9d582ee80c08e70ef28c` |
| 36 methods in Release | `911ccdf61709a27a911bdedb506127d7c037dfaff507bc677dd40c087327c859` |

## Marked Backspace and external reload · 27 December 2026

[The ordinary hosted test](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8116669932)
showed a false conflict after cancelling a dead key. The
[callback and file checks](../../hosted-critical-matrix-2026-11-07.md#cancelling-an-accent-with-backspace)
exercise the interaction with a pending atomic replacement.

On macOS 26.6.2, [the failing revision](https://github.com/Joncallim/mostlytext/commit/20bd958c128affe1d6cf379d4c4128decf5b278e)
and [the fix](https://github.com/Joncallim/mostlytext/commit/4322884995ad22bcc4869a9226d74d0dc8aa99f0) used
the same 133 test and support files plus the same guest-only entry point.
Three of the 1,915 tracked inputs differed. All three belong to EditorCore
and cover the text view, its composition extension and the coordinator.
The repaired `MacDown2` directory tree is `d3ede6527d3823636212dd62be012b1258aef2a5`.

All four focused methods ran unchanged. Across the parameters, the
original produced 14 failed assertions. After the repair the same tests
passed. A clean cancellation preserved the byte representation of the
decomposed accent, emoji and CRLF and loaded the newest bytes. Removing
the selection left a conflict with the latest disk revision. In the
separate editor test, one Undo recovered the selected emoji.

The first extra parser command selected zero tests and the launcher
rejected it. Adding the four test files from the earlier mounted reader
check, each verified by hash, left all 1,915 tracked inputs unchanged.
The four focused methods passed again. The three held-reader methods
include nine file and language paths and four close paths. The other
Debug selections used the smaller test host. The optimized build
included the extra test files for all selections.

| Serial group | Debug methods | Release methods |
|---|---:|---:|
| Editor input, appearance and movement | 157 | 157 |
| External files | 50 | 50 |
| Held reader and window lifetime | 3 | 3 |
| Startup and column restoration | 36 | 36 |
| Sessions, Outline and Preview | 55 | 55 |

The selections overlap. Counts are per group. These foreground tests use
the real window and controller code. They do not prove the original parser
trigger, the 50 ms target or installed behavior of a signed candidate.

| Focused log | SHA-256 |
|---|---|
| Debug before repair | `4e50407e5bed28e6716984a935a7f7b481f2599c43ed382c74990ede8c9bd5a9` |
| Debug after repair | `50f870c8a560f3d756db405005c0a0d196f10cbb99a228c68d2be0ca4c3f185d` |
| Debug with the additional reader files | `e03d1b94c0d2f763d0b6020ae3cdd10a7529d2629b6af320a05b738ed160bd56` |
| Release after repair | `b793deb8877c09a1f9972c8ebcc1793dc155498024aed6dbdf215ee2588c8dce` |

### Hosted job time

[Run 52075383934](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8116767275)
reached the 75-minute job limit with tests still advancing and 846 app
test completions logged. There was no final verdict or package lock
recheck. After 51 minutes 37 seconds of earlier work, the app step
had 23 minutes 23 seconds left. The
[previous completed app run](https://github.com/Joncallim/mostlytext/actions/runs/52066242263/job/160990384750)
took about 22 minutes on a different runner. The combined job now has
105 minutes. Its test commands, product timing targets and individual
deadlines are unchanged. Keep the earlier startup failures and this
separate unfinished run in the record.
