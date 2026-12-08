# Changelog

## 0.5.0 — Dec 7 2026 (the first version)

- **Notes as plain folders and files.** The notes folder mirrors the window: one folder per tab (`My_work_tab`), per
  directory and per note (`…_note`), each note with a readable `note.yaml` and an `attachments` folder. Exact titles
  are kept inside the files. (Docs/Format.md)
- **Tabs, a folder tree, and the note.** Coloured index tabs you can add, rename, recolour and reorder; directories
  inside directories, closed to begin with; drag notes and directories to another directory or tab; your own order,
  plus Sort by Name.
- **The editor.** Typefaces, sizes, bold, italic, underline, tabbed-over paragraphs, bullets and sub-bullets,
  checklists you tick with a click, links with a friendly name. The formatting bar is always at the top.
- **Plain view and Page view** of a note (the note filling the window, or a sheet of paper on a desk).
- **Attached files.** Paste, drop or choose files and pictures; they are copied into the note. Each opens in its own
  window with Download, Open and Delete. Pictures can be shown inside a note at a size you set, or kept as links.
  Deleting a file removes its link, and removing its link removes the file.
- **A note in a window of its own**, for reading beside another.
- **Search** across every tab: titles, text and tags, with where each result is. Tags on notes, directories and tabs.
- **Saves by itself**, and keeps **earlier versions** of each note; how many is set in Settings (0 to 1000).
- **Safe deleting.** A tab or directory must be empty to be deleted unless the switch in Settings is on. Everything
  deleted goes to the Mac's Trash.
- **Backup and restore.** Everything, or one tab, directory or note, as an ordinary .zip; automatic backups on a
  schedule (Settings). Restoring never replaces anything: put back only what is missing, or bring it in as a copy
  with a name ending and place you choose.
- **Settings**: the notes folder, versions kept, the deleting switch, light / dark look, accent colour, standard
  typeface and size, backups.
- The app icon (a stack of notes), `BUILD_APP.sh` and `INSTALL_APP.sh`.

Added the same day, after Matt's first try:

- **Left, centre and right alignment**, as a menu in the formatting bar like the typeface and size (and in the Format menu). In the note file a centred or
  right-aligned line starts with `{center}` or `{right}`.
- **Fixed: closing an attached file's preview window quit the app.** The preview was being closed twice.
- **Size of the note** (Settings › Appearance, the View menu, and ⌘+ / ⌘− / ⌘0 as in other apps): draw notes larger or smaller, 50% to 300%. Only
  the view changes; the notes and the text sizes chosen in them stay as they are.
- **An optional item by the clock in the menu bar** (Settings › General; off to begin with), like Data Syncer's: a
  search box, the six most recently changed notes, New Note, Open My Notes and Quit.
