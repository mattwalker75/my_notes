# Development

## Layout

```
Package.swift            SwiftPM: a core library, the app, two test targets. No dependencies.
Sources/MyNotesCore/     no UI — everything about the notes on disk
  Yaml.swift             the small part of YAML the files use (write + read)
  Markup.swift           a note's text: Doc / Para / Run, and its Markdown-style written form
  Naming.swift           titles → folder names
  Models.swift           Node, Library, NoteFile, Tags
  Store.swift            NotesStore: load, create, rename, delete, move, save, versions, attached files
  Search.swift           search across the library, and the notes with one colour code or tag
  QuickNote.swift        a quick note's name and words, and the tab it goes in
  Links.swift            web addresses: finding one in pasted words, tidying a typed one
  Backup.swift           zip backups, the restore modes, automatic backups
  Settings.swift         the app's own folder, AppSettings, settings.json
  Version.swift          the version (BUILD_APP.sh reads it)
Sources/MyNotes/         the app (SwiftUI, with AppKit for the editor)
  MyNotesApp.swift       scenes, menus, the app delegate, development hooks
  AppModel.swift         the app's state and every action the windows ask for
  MainWindow.swift       tabs, folder tree, note pane, formatting bar, search results
  Editor.swift           NoteTextView (lists, checkboxes, paste and drop), EditorController, NoteEditorView
  RichText.swift         Doc ⇄ the attributed text the editor shows
  Sheets.swift           name, tags, link, versions, restore
  NoteSession.swift      a note in a window of its own (read, and after Edit written there too), and NoteHost
  Windows.swift          the separate windows: a file's preview, a PDF just exported, a note on its own
  Printing.swift         a note laid out for paper: Export as PDF and Print
  MenuBarPanel.swift     the optional item by the clock (search, recent notes, new note)
  SettingsView.swift     Settings
  Design.swift, Themes.swift   colours, sizes, the look
  QuickNoteWindow.swift  the small Quick Note window that opens in front of any app
  GlobalShortcut.swift   the one keyboard shortcut that works in every app (for the quick note)
  Sample.swift           an example library for development runs
Tests/                   MyNotesCoreTests (the core), MyNotesTests (editor + app logic)
icon/                    icon.svg → MyNotes.icns (make_icns.sh)
BUILD_APP.sh             builds build/My Notes.app
INSTALL_APP.sh           checks, tests, builds, installs to /Applications
```

## Build and test

```
swift build                 # compile
swift test                  # all tests
./BUILD_APP.sh              # release app in build/ (-d debug, -t tests first)
./INSTALL_APP.sh            # check, test, build, install (--check, --to DIR, --yes, --skip-tests)
```

One test (the folders' grip, which slides a real window's split) needs the display awake: if it fails while the
screen is asleep, run `caffeinate -u -t 120 swift test`.

Tests never touch the real notes: under XCTest the app's own folder is a temporary one (`Home.isTesting`), and every
test makes its own scratch notes folder with a stand-in for the Trash.

## Running on scratch data

Never run a development build against the real notes. Set a scratch home:

```
MYNOTES_HOME=/tmp/mn MYNOTES_SAMPLE=1 .build/debug/MyNotes
```

| Variable | Does |
|---|---|
| `MYNOTES_HOME=<folder>` | the app's own folder; notes then go in `<folder>/Notes`. The hooks below work only with it. |
| `MYNOTES_SAMPLE=1` | fills an empty notes folder with an example (with colour codes on some notes) |
| `MYNOTES_LOOK=light\|dark` | the look for this run |
| `MYNOTES_THEME=<name>` | the colour theme (standard, paper, sky, mint, rose, midnight, forest, graphite, plum) |
| `MYNOTES_PAGE=1\|0` | page view or plain view |
| `MYNOTES_ZOOM=<percent>` | the size the note is drawn at (50–300) |
| `MYNOTES_FOLDERS=1\|0` | the folder tree shown or hidden |
| `MYNOTES_WINDOW=<width>x<height>` | the main window's size (it goes no smaller than it allows: 900 × 280) |
| `MYNOTES_SEARCH=<words>` | starts with these words in the search box |
| `MYNOTES_NOTE=<title>` | opens the note with that title |
| `MYNOTES_MENUBAR=1\|0` | turns the item by the clock on or off |
| `MYNOTES_FILTER=tag:<tag>` or `colour:<name>` | starts with every note that has that tag or colour code showing (words from `MYNOTES_SEARCH` narrow it) |
| `MYNOTES_TAG_TYPED=<words>` | with `MYNOTES_SHEET=tags`: the tags sheet as if those words had been typed and Return pressed |
| `MYNOTES_UNSAVED=1` | every save fails as if the disk said no (no file is touched), so the open note shows "Not saved yet. Trying again." |
| `MYNOTES_PDF=<file>` | exports the open note as a PDF there (what File › Export as PDF… writes); with `MYNOTES_SHEET=pdfPreview` the window that follows an export is shown too |
| `MYNOTES_SHEET=versions\|link\|noteLink\|newNote\|tags\|find\|recent\|noteWindow\|noteWindowEdit\|missingFolder\|quickNote\|menubar\|preview\|previewClose` | opens that sheet or window (`noteLink` = the link sheet at "To another note"; `find` = the find bar over the open note; `recent` = the list of recent notes; `noteWindowEdit` = the open note in its own window with Edit already pressed; `missingFolder` = the window as it is when the notes folder is not where it was (no file is touched); `quickNote` = the Quick Note window; `menubar` = the menu bar panel in a plain window; `previewClose` opens a picture's preview and closes it again) |
| `MYNOTES_SETTINGS=1\|quickNotes\|appearance\|colours\|backups` | shows the Settings view (that pane) in a plain window |
| `MYNOTES_SNAP=<folder>` | after a moment draws each of the app's own windows into a PNG there, then quits (`MYNOTES_SNAP_WAIT=<seconds>`) |

## Rules

- Notes must stay readable without the app: any change to what is written on disk goes in [Format.md](Format.md),
  and the reader keeps understanding what older versions wrote.
- Nothing is deleted for good: removal goes through `NotesStore.trash` (the Mac's Trash). Files are written whole
  (`.atomic`).
- A restore never overwrites.
- One commit per change, with a CHANGELOG entry. The version (1.3.0) changes only when Matt says so.
