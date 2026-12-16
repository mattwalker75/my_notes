# My Notes — notes for Claude

A native macOS app (Swift + SwiftUI, AppKit for the editor; macOS 14+; no dependencies) for taking and organizing
notes. Owner: Matt (not a developer — every sentence the window shows is a plain sentence, no jargon). His reason for
the app: notes must never be locked in a format only the app can read (his complaint about OneNote). So the notes
folder is plain folders + YAML that mirror the window one for one. Same family as bookmark_manager, data_syncer,
app_starter, web_app_admin and bolt_llm (look, scripts, docs, habits).

Read Docs/Development.md for the layout, build / test commands and development hooks; Docs/Format.md for the on-disk
format; Help/ (the user guide the app shows under Help › My Notes Help; Help/index.md lists its pages) for what
the person sees.

## Rules that exist for a reason

- **The on-disk format is the product.** `Tab_tab/dir/dir/Title_note/{note.yaml, attachments/, versions/}`; exact
  titles and order live in `_tab.yaml` / `_directory.yaml` / `_my_notes.yaml`. A change to it must keep reading what
  older versions wrote and be written up in Docs/Format.md. The body is Markdown-style text in a YAML block
  (`Markup.swift`); never a binary or app-only form.
- Empty lines at the end of a note are part of the note (Matt, Dec 15 2026: a Return left at the bottom was gone
  when he came back). A block that ends with empty lines is written `|2+` (YAML's keep mark), any other `|2-`,
  byte for byte as before; `Yaml.cleanBlock` keeps them. The writer leaves out the last empty piece, because
  YAML's own line break after the last written line counts as the first empty line, and `body` must stay the
  LAST key of note.yaml: the reader of every earlier version is exact only then. `saveNote` takes a stored text
  that differs only by that last line break as unchanged when it means the same (a note saved before that ends
  in a table), or every such note would be saved again and given a version for nothing.
- Never delete for good: removal goes through `NotesStore.trash` (Trash). Writes are whole-file (`.atomic`). A
  restore never overwrites (`Backup.restore`: `.whereItWas` puts back only what is missing; `.copy` brings in beside).
- A tab or directory with anything in it can't be deleted unless Settings › "Allow deleting…" is on.
- Compare paths with `standardizedFileURL` at the time of comparing, never stored: macOS spells a path differently
  before and after the folder exists (/private/tmp vs /tmp). This lost a tab's `_tab` ending on the first real run
  (test `testAStoreMadeBeforeItsFolderExistsStillKnowsItsTabs`).
- The editor is TextKit 1 on purpose (attachment cells for checkboxes, hit-testing). List markers are real characters
  marked `.noteMarker`; `RichText.doc(from:)` and `RichText.attributed` must stay exact inverses (RichTextTests).
- The view scale (Settings "Size of the note", `TextStandard.scale`) changes only what is DRAWN: every size the editor
  shows goes through `standard.draw` and comes back through `standard.real`, so nothing scaled is ever saved.
- A scene-level binding to something inside `model.settings` must only write when the value differs (see
  `menuBarShown` in MyNotesApp.swift): `MenuBarExtra(isInserted:)` writes its value straight back, `@Published` fires
  even for an equal value, and the app then rebuilds its scenes for ever and crashes at launch. After touching the
  App's scenes or menus, run the built app on a scratch home (`MYNOTES_SNAP`) — the tests don't start the App.
- Tables are AppKit's own text tables (`NSTextTable` / `NSTextTableBlock` on every cell paragraph's style), which is
  another reason the editor stays on TextKit 1. Core type `NoteTable` (not `Table`: SwiftUI has one). Every change to
  a table's shape or look goes through the model: `tableInfo(at:)` → change the `NoteTable` → `replaceTable` (one
  Undo step); never edit blocks in place except while a line is being dragged. `setParagraph` must keep
  `textBlocks`. A table is always followed by a paragraph (`Doc.tidied`). A line across the page is a paragraph
  whose marker is the line (`.rule`); list / indent / alignment changes skip it.
- Things side by side (`SideBySide`, `ParaKind.columns`) are a second, invisible text table (`LayoutTable`, told
  apart by its class) with one row; a table in a column carries BOTH blocks, the column's first. So: "the table
  cell here" is `block(at:)` (real tables only), "the column here" is `layoutBlock(at:)`, and anything that guards
  structure (Backspace at a start, typing after the end) uses `innermost(at:)`. Reading folds blocks outermost
  first (`RichText.fold`). No side-by-side inside a side-by-side or a table (`tidied` opens it out). Matt chose
  this (option A) over tables as movable objects, Dec 7 2026.
- Clicks in table cells: AppKit's own point-to-character mapping is wrong for a table nested in a column (and in a
  cell's padding), so `NoteTextView.cellHit(at:)` finds the cell from the cells' rectangles and the place from the
  line's glyph positions, and `mouseDown` uses it when AppKit's answer is outside the clicked cell.
  `testEveryPartOfATableCellCanBeClicked` sends real mouse events down every cell; keep it passing. A press on a
  table or column line that doesn't turn into a drag must still place the insertion point.
- The folder tree and the note are split by `FoldersSplit` → `FoldersController` (MainWindow.swift): the Mac's own
  `NSSplitViewController` (what HSplitView is made of, so the line drags exactly as before, 200–420), whose tree item
  can collapse (drag past its minimum, the grip, ⌃⌘S / View › Hide Folders). Matt asked for the grip (like My Business
  Manager's drawer handle) and for the line to keep working as it did, Dec 8 2026 — don't replace it with a hand-made
  line. The grip (`GripView`, an NSView above the split drawing `FoldersGrip`) is a click (moves < 3 points) or a drag
  that moves the line like the line itself (`gripDragged`: past half the minimum = closed); press places are taken in
  window coordinates because the grip moves with the line. `testTheGripClicksAndDragsLikeTheLine` sends it real mouse
  events in a real window — keep it passing. Settings `foldersWidth` / `foldersHidden`: a width is kept
  only while the mouse is down (the window's own layout passes through other widths at every start); the first width
  and close are put in place once the view is in its window; `FoldersSplit` takes `hidden` and `look` as values,
  because SwiftUI only updates a representable when what is passed in changes.
- The window's smallest size is 900 × 280 (Matt, Dec 8 2026: half the old height).
- The menu bar panel has ONE fixed size (`MenuBarPanel.width` × `MenuBarPanel.height`, 400 × 400 since the Quick Note… button was added, Dec 15 2026; its bottom buttons are words only, four with symbols did not fit): a panel that resizes with its content drifts away
  from the menu bar.
- SwiftUI can rebuild the editor's view: the new text view takes over through `EditorController.adopt` (never assign
  `textView` directly). Plain view and Page view are ONE layout with different numbers, so switching keeps the editor.
- Never call `close()` on the `QLPreviewView` in the preview window: Quick Look closes it with its window, and a
  second close aborts the whole app (Matt's first bug, Dec 7 2026; `MYNOTES_SHEET=previewClose` reproduces the path).
- Rules from the Dec 7 2026 review (16 findings, all fixed; tests in ReviewFixTests / ReviewFixAppTests):
  - A file that didn't read as UTF-8 (`NotesStore.read(...).sound == false`) is never written over by loading; a
    save over it keeps the bytes as found (`versions/…_as-found.yaml`). Don't add a "missing id → write" path that
    skips `sound`.
  - Note text and YAML indentation are handled per Unicode scalar / byte, never per Character (a space + accent is
    one Character and hid indentation and markup). That goes for looking for a mark too: `String.hasPrefix`
    compares Characters, so `</u>` followed by an accent was read as words until Dec 15 2026 (`AccentAfterMarkTests`).
  - In the editor, a change of marker characters and a change of paragraph style are two `shouldChangeText` steps
    (`setParagraph`), or Undo corrupts the text. Changes to several paragraphs go through `changeParagraphs`.
  - Losing focus only saves (`AppDelegate.save`); only really leaving the note (`leaveOpenNote`) removes unused
    attached files, never after a failed save, and never ones the clipboard still names (`NoteTextView.clipboard`).
  - The open note's pane stays in the window while search results show (hidden, not removed).
  - A folder of other things is never used as the notes folder (`NotesStore.kind(of:)`, `writesIDs`); backups never
    go inside the notes folder (`backupFolderProblem`).
  - When checking by running the app: never `pkill` by a pattern that could match the installed app, and note the
    release build won't start while Matt's installed copy is open (one copy at a time) — use the debug binary.
- Attached files the text no longer links to are removed when the note is LEFT (`leaveOpenNote`), not on every save,
  so an undo can bring a link back.
- The Edit menu carries the Find commands itself (`FindItems` → `FindInNote`, the Mac's find bar on the note's
  text). Don't drop them: a text view only answers ⌘F when a menu sends it, and with no such menu item ⌘F fell
  through to ⇧⌘F Search (found Dec 12 2026). To check a key from code, make the press with `CGEvent` →
  `NSEvent(cgEvent:)` and hand it to `NSApp.mainMenu.performKeyEquivalent`; a hand-made `NSEvent.keyEvent` gets
  Shift wrong.
- Numbered lists (Dec 12 2026): `ParaKind.number` keeps NO number. The number is the item's place
  (`Doc.listNumbers`, used by the writer and by `RichText.renumber` alike) and in the editor it is DRAWN by a
  `NumberCell` attachment (marker `"number"`, one character + tab, like a checkbox) — never text — so typing,
  paste and Undo can't leave a wrong number behind. `NoteTextView.didChangeText` and the controller's
  `textDidChange` both call `renumber()`, which changes only what the cells show. Shown 1. / a. / i. by indent,
  written `1.` at every level. Reading "1. " as an item is **format 2**: `NoteFile.format` (the `format:` line;
  none = 1) is kept as the file has it and only becomes `Doc.currentFormat` when the text itself is written
  (`saveNote`); `restoreVersion` copies a version's format with its body. Never parse a body without its
  format (`NoteFile.doc`), or words like "2. Call the bank" in an old note turn into a list and get renumbered.
  What other apps get on copy is `NoteTextView.writeSelection` (numbers and boxes as characters).
- A note in a window of its own (`NoteSession`, one per note, kept in `AppModel.sessions`; Dec 13 2026): it opens
  for reading and Edit makes it a second place to write, with auto-save and no Save button (Matt asked which was
  better; Claude recommended auto-save like the main window and built that — his own word on it was still to come). Both places can show the same note, so: a window saves the moment it stops
  being the one in front (`Windows.watchWindowsInFront` → `saveEverything`), every save is shown at once in the
  other place with its place kept (`EditorController.show`; `updateNode` → `NoteSession.refresh`, and
  `AppModel.saved(inItsOwnWindow:)`), and text typed and not yet saved is never replaced by a refresh. Anything
  that reads or rewrites note files calls `saveEverything()` first, not `saveNow()`. The formatting bar, the link /
  table / versions sheets and the Format menu act on a `NoteHost` (the model for the main note, a session for a
  window): never reach for `model.editor` from them. Unused attached files go only when the LAST place writing
  the note is done with it.
- Rules from the Dec 13 2026 review (39 findings, all fixed; tests in the ReviewDec13… files of both test targets):
  - A note that cannot be saved is never left without asking. `leaveOpenNote()` answers false when the save failed
    and the person chose Cancel, and everything that leaves the open note stops then (`open`, `closeNote`,
    `selectTab`, `useNotesFolder`, quitting through `AppDelegate.mayQuit` → `leaveEverything`). A note's own window
    asks the same through `NoteSession.mayClose` (its window's delegate in `Windows`). Where the caller asks
    itself, save with `saveNow(telling: false)`: one question, never a question and a message. The question goes
    through `AppModel.askToLeave`, which sets `asking`: its alert takes the front, and the watcher that saves
    when a window stops being in front must not save (and fail, and say so) behind it. When quitting or changing
    the notes folder, the notes' own windows are asked BEFORE the main window's note is left, so a Cancel leaves
    that note's attached files alone. `reveal` closes the open note before it shows another tab.
  - A note's own window compares what it shows with its file AS THE FILE WOULD HOLD IT (`NoteSession.asKept`: a
    file keeps no blank lines at its end), and is not told to look at its file after its own save
    (`updateNode(tellingItsWindow:)`). Compared as typed, an empty line just typed at the end was taken away
    again by the note's own save.
  - `useNotesFolder` saves and closes the notes' own windows first. `Windows.closed` clears what a closing window
    leaves behind at once (never in a Task: the same note opened again straight away lost its session). Tests
    keep these windows off the screen with `Windows.orderFront = { _ in }`.
  - Whatever puts the whole text in again must think about Undo, whose steps hold places in the OLD text:
    `redraw` empties Undo when the characters changed (pictures switched), `setScale` / `setStandard` always (a
    kept step brings back text drawn at the old size, which is then read back as a size nobody chose). A change
    of look goes through `setScale` / `setStandard`, which keep `dirty`, the selection and the line at the top of
    the pane; never through `load`.
  - List markers: words are never put in front of or inside a marker (`keepOutOfTheMarker`, in `insertText` and
    `insertStyled`; whole lines, text that ends with a line break, do go in above the item); a marker left in the middle of a line by a join is tidied after the change, never during
    Undo or Redo; text with no line break takes the look of the paragraph it goes into (`fitted`), or a link at
    the start of a table cell takes the cell out of its table; the note's own text dragged inside the note moves
    as a Doc (`moveSelection`), because what a drag carries is written for other apps; a drop in a table cell
    finds its place like a click (`placeForDrop`).
  - What the person chose is kept beside what AppKit can show, as `.noteFace` does for the typeface:
    `.noteBold` / `.noteItalic` (a typeface with no such letters), `.noteLinkTarget` (an address AppKit would
    spell another way). Text made before these existed carries none, so reading falls back to the font and the URL.
  - Store: EVERY writer of a file that did not read as UTF-8 keeps it as found first (`change`, used by rename
    and tags, and `restoreVersion`, not only `saveNote`; a settings file's copy goes beside it), and an
    `_as-found` copy is never removed by the thinning of versions. `saveNote` and `restoreVersion` compare
    meaning, not only letters, when the file's format is older: the letters `1. Milk` are words in format 1 and
    an item in format 2.
  - Reviews with helpers: Matt's plan has usage limits that a large run exhausts (Dec 13 2026: 16 reviewers at
    once used the whole allowance and locked him out). Keep such runs small (a handful of helpers, a few at a
    time, narrow parts of the code), have each commit or hand in as it goes, and do the fixing in separate
    copies of the code (`git worktree`) so nothing is lost when a run is cut off.
- A save that fails (Dec 15 2026): `AppModel.saveProblem` and, for a note in its own window, `NoteSession.saveProblem`
  are published and not nil exactly while that note holds words that could not be saved; the line under the title
  (`SavedLine`, shared by both windows) shows it. Every way through `saveNow` that works, or finds nothing to save,
  sets it back to nil, and opening another note clears it. One timer (`retryTimer`, every `retryEvery` seconds, 30;
  tests shorten it) runs only while some note has trouble and calls `retryUnsaved()`, the ONE retry function: it
  saves only the notes whose save failed, and does nothing while the leave question is up (`asking`). The app
  coming back to the front calls it too. The message window (`problem`) is shown only when there was no trouble
  before, so retries never repeat it. `pretendSavesFail` is for the `MYNOTES_UNSAVED` hook only.
- A notes folder that is not where it was (Dec 15 2026): `AppSettings.knownNotesFolder` is the folder the app last
  really used (set in `AppModel.startFolder` and `useNotesFolder`, only after the folder was found or made, never
  for a folder of other things). At launch, when the folder in the settings is the known one (compared with
  `Paths.same`) and is not on disk, `AppModel.missingFolder` is set: the store is made with `writesIDs = false`
  and `mayMakeFolder = false` (then `prepare()` throws), nothing is loaded, made or written, and the window shows
  `MissingFolderPane`. Every store write that could make the root must stay behind `prepare()`; `Backup.restore`
  makes the root by itself, so restore, backUp, chooseBackupToRestore and runAutomaticBackupIfDue each look at
  `missingFolder` first, and any new backup or restore path must too. A settings file with no known folder is
  never reported missing: a first launch (and every test) still makes the folder and its "Notes" tab.
- Tags and colour codes as a search option (Dec 15 2026; Matt asked for it "as part of a search option", and for
  the tags sheet to offer the tags he already has, so "car" and "cars" don't both get made): the option is
  `AppModel.filter` (a `SearchFilter`, not a setting), and `isSearching` is true while it is on, even with nothing
  typed. Whatever puts the search away (`open`, `reveal`, `selectTab`, Esc) must clear the filter as well as the
  words, or the open note stays hidden under the results. The filtering, the tags in use (`Tags.inUse`), the
  counts and the "nearly the same" rule (`Tags.near` / `Tags.same` / `Tags.key`) are in the core and work from
  the library in memory: the toolbar's menu runs them every time it is drawn, so they must never read the notes
  folder. The tags sheet does nothing itself: its work is `TagPicker` in the core. Return in a SwiftUI TextField
  reaches only its onSubmit, never the sheet's default button, so the sheet's `add()` also means Use while it is
  asking and Save when the box is empty. A toolbar draws a Menu's symbol in its own grey whatever colour it is
  given: the filter button shows that it is on with a background behind it.
- Backups that are checked (Dec 15 2026): `Backup.check` is the zip's own test for every file (`unzip -tq`), then
  only the small `.yaml` files are taken out (never a note's `attachments/` or `versions/`: gigabytes of pictures
  must not be unpacked every day) and read with a store that writes nothing. With the notes folder given, a
  note that does not read is never the backup's fault (the zip's test has proved its bytes), and a count a
  little different from `_backup.yaml` passes (a note added or removed meanwhile): no false alarms.
  `Backup.runAutomatic` is make → check → only then remove the oldest. A new backup that fails is renamed
  (`Backup.asidePrefix`; one such file at most, removed once a backup works again) and never goes to the Trash:
  a check failing every hour would fill the disk with full-size backups. `Backup.make` only reads the notes
  folder (`writesIDs = false`) and takes zip's exit 18 as made when its only complaint is a file gone
  meanwhile. Automatic backups never share a name (`_2`), never run in a `MYNOTES_SNAP` run
  (`AppModel.runsAutomaticBackups`), and nothing is ever made under a `/Volumes/<disk>` that is not there
  (`Backup.missingDisk`). `AppSettings.lastAutoBackup` is the last GOOD one; `backupTrouble` and
  `backupTroubleSince` are set exactly while tries fail, and `BackupStatus` makes the line in Settings from the
  settings alone (so its pictures come from a hand-written settings file: Docs/Development.md). The message
  about a failure is shown once per trouble and once per launch (`toldAboutBackupTrouble`); Back Up Now always
  says what happened. Every backup and restore path still looks at `missingFolder` first.
- Headings, the highlighter and strikethrough (Dec 15 2026; **format 3**). A Heading / Subheading is
  `ParaKind.heading(1|2)`, written `## ` / `### ` where a list mark stands; `Run.highlight` is `==…==` and
  `Run.strike` is `~~…~~`. They are read only from a file whose `format:` is 3 or more: in an older file those
  characters are words, so, as with numbered lists, never parse a body without its format. The writer puts a
  backslash where words would read as a mark (`\=` and `\~` only beside another of the same kind, `\#` at the
  start of a plain paragraph before a space); text that uses none of this is written byte for byte as before,
  and every earlier version reads those backslashes. `saveNote` compares MEANING for a file in an older format
  (other letters can be the same text: `## Steps` comes back written `\## Steps`), so a note that is only
  opened is never written again. In the editor a heading is the paragraph style's `headerLevel` (AppKit keeps
  one style for a whole paragraph) and every character of it carries `.noteHeading`, the level its look was
  made for; `NoteTextView.fitHeadings()`, run after every change beside `tidyMarkers` and never during Undo or
  Redo, gives words the look of the paragraph they are in now (`RichText.refit`; a size the person chose
  stays). A heading is bold by its kind: `Doc.tidied` drops `bold` there, and it is never written `## **x**`.
  Sizes come from `TextStandard.size(heading:)` (1.5 and 1.25 times, on the quarter-point grid `real` rounds
  to, or they are read back as sizes nobody chose). Two things Undo needs: `shouldChangeText` puts the style of
  the words after a join on record first, and `setParagraph` puts a new marker in with the paragraph's own
  style; without them Undo gave words back in the wrong paragraph's style. The highlighter's colour depends on
  the look and on a table cell's colour (`RichText.highlightColor(in:)`), so what was chosen is kept as
  `.noteHighlight` beside it; markers, pictures and line breaks are never highlighted or struck through. The
  list of headings is a popover (`HeadingsList`), not a menu, so pictures can show it (`MYNOTES_SHEET=headings`).
  The formatting bar must show whole at 900 points with the folders hidden (`FormatBar.items`,
  `testTheWholeBarFitsTheNarrowestWindow`): a control added to it has to fit. A borderless Menu takes no
  notice of a width given to its label. Matt's go-ahead was plain ("Lets work on the following: 8 and 11"),
  so the looks are Claude's defaults, shown to him in pictures afterwards; his word on them was still to come.
- Quick notes (Dec 15 2026; Matt: "I really like this", and asked for it in the panel by the clock too): a quick
  note is an ordinary note, made only by `NotesStore.addQuickNote` (the text is written in the same write as the
  new note; nothing in the format changed). Its name and words come from `QuickNote.split` (first line, 60
  characters), its tab from `QuickNote.tab(chosen:in:)`: the id in `AppSettings.quickNoteTab`, else the tab
  named Quick Notes, made when missing. `AppModel.saveQuickNote` calls `saveEverything()` first and `reload()`
  after, and never makes a notes folder that is missing. The shortcut for the whole system lives only in
  GlobalShortcut.swift (Carbon `RegisterEventHotKey`, no permission needed), registered in `AppModel.init` and
  again when the setting changes; `AppModel.takesShortcut` is false in tests and in `MYNOTES_SNAP` runs, so a
  picture run never takes the shortcut away from Matt's installed copy. File › Quick Note… must have NO key of
  its own (the window would open twice). The window is a `.nonactivatingPanel` at `.floating` level that never
  brings the app or its main window forward; Esc and ⌘Return are caught in `QuickNotePanel.sendEvent`, before
  the text box. Tests set `QuickNoteWindow.orderFront = { _ in }`.
- The user guide and Help › My Notes Help (Dec 15 2026; Matt asked for "a well formatted user guide with some
  picture references", and on seeing it: "I love the help notes", so keep this form — short pages, pictures from
  the app): the guide is the pages in `Help/` — plain Markdown, one short page per topic, `index.md`
  their groups and order, `pictures/` their pictures — and there is no other guide: what was Docs/Using.md and
  Docs/Backups.md is these pages. So anything the person can see is written up in a Help page (a new page is
  listed in `index.md`), using only what `HelpMarkdown` draws: headings, paragraphs, lists, `>` notes, code,
  tables, a picture on a line of its own, and links to other pages written `topic.md`. That is also ordinary
  Markdown on GitHub. `testTheRealHelpPagesAreSound` fails on a link that goes nowhere, a picture that is missing
  or not used, or a page the contents miss. The window (`HelpWindow.swift`, `HelpBook` in the core; modelled on
  Web App Admin's Help) is one of `Windows`' own windows, not a scene. Three things it must keep: (1) SwiftUI
  drops "?" as a menu key without a word, so `HelpMenuKey` puts ⌘? on the item by hand, again whenever the menus
  are rebuilt, and catches the press itself; (2) while it is in front no menu command may reach the note behind
  it: `AppModel.frontHost` is nil then (the Format menu beeps) and `FindInNote.runInHelp` sends Find to its search
  box; (3) opened again it keeps its page but not last time's search or Back (`HelpState.startAfresh`). The
  pictures are made by `tools/guide_pictures/make.sh` from the debug build on the example notes. The numbers on
  `the-window.png` and `formatting-bar.png` are drawn on afterwards and match a list and a table on their pages:
  change both together. A picture in the guide shows only the app, never a word or a path from Matt's Mac: the
  find bar shows the word last searched for anywhere on the Mac (so it has no picture), and a scratch run names
  its scratch folder (so the missing-folder picture is made from settings that name `/Volumes/Work disk/My Notes`).
  The guide's facts were checked against the code by two readers before it went in (8 of about 395 statements
  were wrong); do the same after a large rewrite.
- Drawing below the text (Dec 13 2026): the end-of-note mark and its shading are drawn by `NoteTextView.draw`
  under the last line, outside anything TextKit knows to redraw. So (1) every place that puts the whole text in
  again ends with `drawAllAgain()` — `apply`, `setScale`, and `keepPlace` for `redraw` / `show`, which also gives
  the view its new height at once and clamps the scroll (a tall picture turning into a one-line link left the
  note scrolled past its end); (2) `super.draw` is wrapped in save / restore graphics state, because NSTextView
  leaves the clip narrowed to the text's column and the mark was cut 24 points short at both sides. `MYNOTES_SNAP`
  draws afresh and so can NOT show stale drawing; to see what is really on screen, capture the window itself.
- Links between notes (Dec 12 2026): a link whose target is `note:<id>` (`Doc.noteLink` / `Doc.noteID`); ids
  never change, so nothing is rewritten when a note is renamed or moved, and the link's words are just words.
  Every click on a link goes through `AppModel.follow` (the reading window too): a note link → `reveal`, else the
  Mac opens it. `visited` / `visitedAt` are the Back / Forward trail (this run only; `open` adds to it except
  while `retracing`). A row dragged from the tree carries its id as plain words: `NoteTextView.treeItem(on:)`
  turns a note into a link and refuses directories and tabs — don't let that drag fall through to the text
  view's own handling, which inserts the id as text.
- After Export as PDF… the file is shown in `ExportPreview` (`Windows.showExport`, Dec 13 2026; Matt asked for
  the same kind of window as an attached file's, with Show in Finder and Delete). It is the same `QuickLook` view,
  so the never-`close()` rule holds there too; exporting to the same place again replaces the window (`fresh`).
  Delete goes through `store.trash` like everything else. Quick Look draws nothing in a scratch run started from
  Claude's shell (the attached-file preview is blank there too), so its inside can't be checked from pictures.
- A note on paper (`Printing.swift`, Dec 12 2026): Export as PDF and Print lay the note out again in a
  `PrintTextView` (light appearance, title and place on top, links made plain to see: the on-screen
  `linkTextAttributes` are not used when printing) and hand it to `NSPrintOperation` — `.save` to a file for the
  PDF, so it has real pages. Text tables squeeze into the sheet's width by themselves; pictures are capped to it.
- Keys in the folder tree (Dec 12 2026): the rows' scroll view is `.focusable(interactions: .edit)`; any click
  in it takes the keys (`hasKeys`, mirrored in `AppModel.treeHasKeys`), and `AppModel.treeKey` does the moving
  over `visibleRows`. The Delete key arrives in `onKeyPress` as the character 7F — none of SwiftUI's named keys —
  and ⌘-keys don't arrive there at all, so ⌘⌫ is File › Delete…, enabled ONLY while the tree has the keys: in a
  note ⌘⌫ deletes to the start of the line and must stay with the text. A test that sends real presses to
  SwiftUI needs a window that is really ordered in (`OffScreenWindow` in Version12AppTests keeps it off the
  screen) and `window.sendEvent`.
- Speed (measured Dec 12 2026, fixed the same day): `NotesStore.load()` keeps what it read of each note
  (`Remembered`, by the note file's `FileStamp`: time to the nanosecond, size, and which file it is) and reads a
  note again only when that changed; `noteFilesRead` counts the reads and the tests hold it still. Reading a
  note's text (`Doc.parse`) is the dear part of a load. So: nothing that runs for every key typed or every redraw
  may read the notes folder — the name boxes ask `AppModel.nameProblem` / `tabNameProblem`, which look only at
  the `library` in memory (the store checks the disk itself when the thing is really made).
- `testTheGripClicksAndDragsLikeTheLine` needs the display awake: while the screen sleeps the split's slide never
  finishes and the test fails at "a second click opened them". Run it as `caffeinate -u -t 120 swift test`.
- Tests and development runs never touch real notes: `Home.isTesting`, scratch `MYNOTES_HOME`. Never start the app
  for a check without `MYNOTES_HOME`. Pictures of the app come from `MYNOTES_SNAP` (it draws only its own windows).
- One commit per change with a CHANGELOG entry; never push (Matt pushes). README stays high level and points into Docs/ and Help/.

## Matt's decisions (Dec 7 2026)

- The version is **1.4.0** (Matt, Dec 15 2026: "bump the version to 1.4.0", his own number, once the five additions he
  chose from the review's report were in: the user guide under Help, a quick note from any app, notes by colour code
  or tag, a missing notes folder reported, a failed save tried again. 1.3.0 was set earlier the same day, asked for
  Dec 13 together with the deep review: editing a note in its own window, the window after a PDF export and the
  review's 39 fixes; that number was Claude's reading. 1.2.0 was Dec 12: colour codes, numbered lists, links between
  notes, PDF export and the speed fix; 1.1.0 Dec 8, the folders grip and the shorter window; 1.0.0 Dec 7; 0.5.0 while
  the first version was being built). He says when it moves again; don't bump it yourself.
- Names are unique within one place, capitals ignored: tabs (`NotesStore.tabNamed`), and directories among
  directories / notes among notes in one tab or directory (`NotesStore.sibling`), checked in create, rename and —
  before anything is moved — in `move`. A note may share a directory's name; the same name in another place is
  fine. Items that already share a name are left as they are.
- A sheet that checks what is typed (NameSheet's `check`) stops checking once its button is pressed (`done`): it
  stays on screen while closing, and by then the thing it made exists and would fail its own check.
- A tab in the strip is not a `Button` (a button swallows the press and the tab can't be dragged); tree rows likewise.
- Icon: "Stack of notes" (slate tile, blue / pink / yellow sheets) — `icon/icon.svg`.
- Look: mockup **A · Classic** with the coloured index tabs of **E · Paper**; a switch between the plain view and E's
  page view — in Settings › Appearance only (Matt took it out of the formatting bar, Dec 7 2026); the formatting bar
  always at the top.
- One `note.yaml` per note (metadata + Markdown-style body). Tabs end `_tab`, notes `_note`, directories nothing.
- Own order by dragging, plus Sort by Name. A tab can hold notes directly.
- Deletes go to the Trash. Autosave. Versions per note, how many set in Settings.
- Outside edits of the notes folder: tolerated (taken in at the next load), but nobody is expected to do it — don't
  build features around it.
- Pictures in a note: a per-note switch (shown or links) with a size control.
- Automatic backups configurable in Settings. Restore is flexible: in place for what is missing, or as a copy with a
  name ending (`_restore`) and, for a directory or note, another place.
- Deleting an attached file (asked first) removes its link; removing its link removes the file.
- BUILD_APP.sh / INSTALL_APP.sh are modelled on bolt_llm's.
- Colour codes (Matt, Dec 11 2026; mockups first): only NOTES are marked. A marked note's whole row is tinted
  (`TreeRow.ground`) — Matt refused a dot beside the note's name. A tab or directory is never marked: it shows
  dots for the colours of the notes inside it at any depth (`Node.colorCodeKeys`), which he approved. On disk a
  note names its code in plain words (`color_code:` in note.yaml, absent = none) and the list is `color_codes:` in
  `_my_notes.yaml` (`"blue: Current work"`); so renaming a code rewrites its notes (`NotesStore.remark`, which
  skips files that are not `sound`). Names are unique, capitals ignored (`ColorCode.key`). `NoteFile.yaml` writes
  a fixed set of keys: a new line in note.yaml must be a `NoteFile` field or the next save drops it. The Mac's
  colour window (a code's "Other…") also sends its colour to the text being edited, so `NoteTextView.changeColor`
  does nothing on purpose.
