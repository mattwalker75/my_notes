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
  Backup.swift           zip backups, their check (Backup.check), the restore modes, automatic backups, and the
                         words Settings › Backups shows about them (BackupStatus)
  Settings.swift         the app's own folder, AppSettings, settings.json
  Version.swift          the version (BUILD_APP.sh reads it)
  HelpBook.swift         the help pages: reading Help/index.md, splitting a page into blocks, search, problems()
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
  HelpWindow.swift       Help › My Notes Help: the help pages in a window of their own (HelpLibrary, HelpState)
  Sample.swift           an example library for development runs
Tests/                   MyNotesCoreTests (the core), MyNotesTests (editor + app logic)
Help/                    the user guide: index.md (the contents), one <topic>.md per page, pictures/ (PNG at 2x);
                         plain Markdown, also readable on GitHub; BUILD_APP.sh copies it into the app
tools/guide_pictures/    make.sh takes the guide's pictures again from the debug build (see The help pages)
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
| `MYNOTES_SAMPLE=1` | fills an empty notes folder with an example (with colour codes on some notes; "Garden plans", in Home, has headings, highlighted and struck-through words) |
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
| `MYNOTES_SHEET=versions\|link\|noteLink\|newNote\|tags\|find\|recent\|noteWindow\|noteWindowEdit\|headings\|missingFolder\|quickNote\|menubar\|preview\|previewClose` | opens that sheet or window (`noteLink` = the link sheet at "To another note"; `find` = the find bar over the open note; `recent` = the list of recent notes; `noteWindowEdit` = the open note in its own window with Edit already pressed; `headings` = the formatting bar's list of the open note's headings, open (its picture is a window of its own); `missingFolder` = the window as it is when the notes folder is not where it was (no file is touched); `quickNote` = the Quick Note window; `menubar` = the menu bar panel in a plain window; `previewClose` opens a picture's preview and closes it again) |
| `MYNOTES_SHEET=help` | opens the Help window (Help › My Notes Help) |
| `MYNOTES_HELP=<folder>` | reads the help pages from that folder (for example the repo's `Help`) instead of the app's own |
| `MYNOTES_HELP_TOPIC=<topic>` | with `MYNOTES_SHEET=help`: opens at that page (`keys`, `the-window`, …) |
| `MYNOTES_HELP_SEARCH=<words>` | with `MYNOTES_SHEET=help`: those words typed in its search box |
| `MYNOTES_HELP_WINDOW=<width>x<height>` | with `MYNOTES_SHEET=help`: the Help window's size; it may be taller than the screen, so a whole long page fits in one picture |
| `MYNOTES_SETTINGS=1\|quickNotes\|appearance\|colours\|backups` | shows the Settings view (that pane) in a plain window |
| `MYNOTES_SNAP=<folder>` | after a moment draws each of the app's own windows into a PNG there, then quits (`MYNOTES_SNAP_WAIT=<seconds>`) |

## Pictures of Settings › Backups

A run with `MYNOTES_SNAP` never starts an automatic backup and never puts a message over the picture
(`AppModel.runsAutomaticBackups`), so the line at the top of Automatic backups shows exactly what a hand-written
`settings.json` in the scratch home says. Dates in that file are seconds since 1 January 2001 (UTC), as the app
writes them. Name a backup folder that says nothing about this Mac, such as `/Volumes/Backup disk/My Notes backups`
(nothing is made there: the folder is only shown).

| State | Keys in settings.json |
|---|---|
| off | `"autoBackup": false` |
| none yet | `"autoBackup": true`, no `lastAutoBackup` |
| good | `"autoBackup": true`, `"lastAutoBackup": <date>`, `"lastBackupNotes": 412` (leave `lastBackupNotes` out for a backup made before backups were checked) |
| stopped | as good, plus `"backupTrouble": "<why, as the app says it>"` and `"backupTroubleSince": <date>` |

```
MYNOTES_HOME=/tmp/mn MYNOTES_SAMPLE=1 MYNOTES_SETTINGS=backups MYNOTES_SNAP=/tmp/mn-pictures .build/debug/MyNotes
```

with, for example, this `/tmp/mn/settings.json` for "stopped":

```
{ "notesFolder": "/tmp/mn/Notes", "autoBackup": true, "backupFolder": "/Volumes/Backup disk/My Notes backups",
  "lastAutoBackup": 818068320, "lastBackupNotes": 412, "backupTroubleSince": 818154900,
  "backupTrouble": "The folder for backups, “/Volumes/Backup disk/My Notes backups”, is on the disk “Backup disk”, which is not plugged in. Plug the disk in, or choose another folder for backups." }
```

Add `MYNOTES_LOOK=dark` (and `MYNOTES_THEME=…`) for the dark look.

## The help pages

`Help/index.md` lists the pages: a `# ` title and any paragraphs (shown on GitHub only), then for each group a
`## Group title` heading and a list in which every item is one link, `- [Page title](topic.md)`. A page may hold
`#`/`##`/`###` headings, paragraphs, `- ` lists (one level under), `1. ` lists, `> ` notes, fenced code, tables
(`| a | b |` then `|---|---|`) and pictures on a line of their own (`![caption](pictures/name.png)`, taken at 2x:
drawn at half their pixels). A link to another page is `[words](topic.md)`. The test `testTheRealHelpPagesAreSound`
fails on a page the contents miss, a broken link or a picture that is not there (`HelpBook.problems()`). To look at
the pages as the app draws them: `MYNOTES_SHEET=help MYNOTES_HELP=$PWD/Help` (with `MYNOTES_HOME`, as always).

The pictures in `Help/pictures` come from the app itself: `tools/guide_pictures/make.sh` (after `swift build`)
starts the debug build on a scratch home with the example notes once per picture, lets it draw its windows
(`MYNOTES_SNAP`) and cuts out the part the guide shows. Two pictures carry numbers that are drawn on afterwards,
`the-window.png` and `formatting-bar.png`; the numbers match the list in `Help/the-window.md` and the table in
`Help/writing.md`, and their places are written in `make.sh`, so when the window's layout changes, move them
there and look at the result. One picture is put together from two: `headings-list.png` (the list of headings
is a popover, which the app draws into a picture of its own; `paste.swift` puts it back under its button). A whole
window is taken 1160 points wide, the narrowest at which all of the formatting bar shows beside the folder tree.
The script needs a screen of at least 1180 × 1000 points and takes about two minutes; the app's windows flash up
while it runs.

## Rules

- Notes must stay readable without the app: any change to what is written on disk goes in [Format.md](Format.md),
  and the reader keeps understanding what older versions wrote.
- Nothing is deleted for good: removal goes through `NotesStore.trash` (the Mac's Trash). Files are written whole
  (`.atomic`).
- A restore never overwrites.
- One commit per change, with a CHANGELOG entry. The version (1.4.0) changes only when Matt says so.
