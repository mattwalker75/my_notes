# My Notes

My Notes is a Mac app for taking and organizing notes of any kind: checklists, plans, thoughts, lists of features to
build. It was made to fix the biggest problem with tools like OneNote: your notes are never locked inside a format
only the app can read.

**Your notes are ordinary folders and text files.** What you see in the window is exactly what is on the disk: one
folder per tab, per directory and per note. If the app is ever gone or something goes wrong, every note can still be
opened with Finder and any text editor.

```
My Notes/                                   the notes folder you choose in Settings
  My_work_tab/                              a tab
    project_1/                              a directory
      deployment_information/               a directory inside it
        How_I_do_a_deployment_note/         a note
          note.yaml                         its title, tags and text
          attachments/                      the files and pictures attached to it
```

## What it does

- **Tabs across the top, a folder tree on the left, the note on the right.** Make, rename, reorder and colour tabs;
  make directories inside directories; drag notes and directories to another directory or another tab.
- **A real editor.** Headings and subheadings, with a list of a note's headings to jump to; typefaces and sizes,
  bold, italic, underline, strikethrough and a highlighter; tabbed-over paragraphs, bullets and sub-bullets,
  numbered lists that number themselves (sub-items too), checklists you tick with a click, and links with a
  friendly name — to a web address or to another note.
- **Attached files.** Paste or drop a file or picture into a note and it is copied into the note's own folder. Click
  it to see it in its own window (pictures, PDFs, Word, Excel and PowerPoint files, text, Markdown, JSON, YAML…),
  download a copy, or delete it. Pictures can be shown inside the note, at the size you choose, or kept as links.
- **Two ways to look at a note**, chosen in Settings: Plain (the note fills the window) or Page (a sheet of paper
  on a desk). The formatting bar stays at the top in both.
- **Colour codes.** Give a colour a name of your own ("Current work") and mark notes with it: the note's row takes
  the colour, and every directory above it shows a small dot, so you can see where those notes are.
- **Search everything.** One box searches titles, text and tags across every tab and shows where each result is.
  Notes, directories and tabs can all have tags, chosen from the ones you already use. A button beside the box
  lists every note with one colour code or one tag.
- **A quick note from any app.** One shortcut opens a small window in front of whatever you are doing. Type the
  thought, press Command-Return, and it is a note.
- **Nothing is lost by accident.** Notes save themselves. Earlier versions of each note are kept (you choose how
  many). A tab or directory must be empty before it can be deleted, unless you turn that rule off. Whatever is
  deleted goes to the Mac's Trash.
- **A note as a PDF or on paper.** Export any note as a PDF to send or keep, or print it.
- **Backup and restore.** Back up everything, or one tab, directory or note, as an ordinary .zip file; optionally
  on a schedule. Every backup is opened again and checked, and Settings says how automatic backups stand, or
  that they have stopped and why. Restoring never replaces anything: put back only what is missing, or bring the
  backup in as a copy.
- **Light and dark looks**, an accent colour, a size control for reading notes larger or smaller, and a note open in
  a window of its own when you want two side by side.
- **An optional item by the clock** in the menu bar: search your notes, reopen a recent one, start a new one or
  jot a quick note.
- **A guide inside the app.** Help › My Notes Help opens the user guide, with pictures, in a window of its own.
  It comes with the app, so it works with no internet.

## Install

You need a Mac with macOS 14 or newer and Xcode (or the Xcode command-line tools: `xcode-select --install`).

```
./INSTALL_APP.sh
```

It checks this Mac has what is needed, runs the tests, builds the app and puts it in /Applications. An older copy
goes to the Trash; your notes and settings are never touched. `./INSTALL_APP.sh --help` lists the options
(`--check` only checks, `--to DIR` installs somewhere else).

The first time it opens, your notes go in a folder called "My Notes" in your home folder. Choose another folder at
any time in Settings › General.

## More detail

| Document | What is in it |
|---|---|
| [Help/index.md](Help/index.md) | The user guide, with pictures: every part of the app, from the window and the editor to search, backups and the keys. The same pages open in the app with Help › My Notes Help |
| [Docs/Format.md](Docs/Format.md) | Exactly how notes are kept on disk, and how to read or repair them by hand |
| [Docs/Development.md](Docs/Development.md) | How the code is laid out, how to build and test it, the scripts |
| [CHANGELOG.md](CHANGELOG.md) | What changed in each version |
