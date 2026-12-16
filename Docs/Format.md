# How notes are kept on disk

Everything is in the **notes folder** (Settings › General; to begin with `~/My Notes`). The folders mirror the
window one for one, so the notes can be read, copied or rescued with Finder and a text editor.

## Folders

```
<notes folder>/
  _my_notes.yaml                         the order of the tabs, and your colour codes
  My_work_tab/                           a tab — the folder name ends in _tab
    _tab.yaml                            the tab's exact title, colour, tags, and the order of what it holds
    Quick_thoughts_note/                 a note directly in the tab
    project_1/                           a directory — no ending
      _directory.yaml                    the directory's exact title, tags, and the order of what it holds
      deployment_information/
        _directory.yaml
        How_I_do_a_deployment_note/      a note — the folder name ends in _note
          note.yaml                      the note
          attachments/                   its attached files, under their own names
          versions/                      earlier copies of note.yaml, named by date and time
```

### Names

A folder's name comes from the title:

- spaces become underscores, and so do the three characters a folder name can't hold (`/`, `:`, `\`);
- a tab gets `_tab` at the end and a note `_note`; a directory gets nothing;
- if the name is taken, a number is added: `Plan_note`, `Plan_2_note`.

Tabs must have different titles (the app refuses a second "My work", in any capitals). So must the directories in
one place, and the notes in one place; the same title in another tab or directory is fine.

The **exact title is kept inside the YAML file**, so "My notes" and "My_notes" can both exist and nothing about a
title is lost. Renaming in the app renames the folder too.

What makes a folder a note is the `note.yaml` inside it, not its name. A folder at the top of the notes folder is a
tab; any other folder without a `note.yaml` is a directory.

## The files

All of them are plain YAML: `key: value` lines you can read and edit.

`_tab.yaml` / `_directory.yaml`:

```yaml
id: "6F2C…"                 # stays the same when the item is renamed or moved
title: "My work"
color: "yellow"             # tabs only: yellow, pink, blue, green, orange, purple, teal, red
tags: []
order:                      # the folder names of what it holds, in the order shown
  - "project_1"
  - "Quick_thoughts_note"
```

`_my_notes.yaml` (at the top of the notes folder):

```yaml
order:                      # the tabs' folder names, in the order shown
  - "My_work_tab"
  - "Home_tab"
color_codes:                # your colour codes, in the order shown: the colour, then its name
  - "blue: Current work"
  - "orange: Waiting on someone"
  - "#12ABEF: Reference"
```

`note.yaml`:

```yaml
id: "A91B…"
title: "How I do a deployment"
tags:
  - "deploy"
  - "checklist"
color_code: "Current work"  # the colour code the note is marked with, by its name; no such line = none
created: "2026-12-07T15:42:10Z"
modified: "2026-12-07T16:03:55Z"
pictures: "shown"           # "shown" = pictures are drawn in the note; "links" = they are links
picture_width: "320"        # how wide they are drawn, in points
format: "3"                 # how the text below is written (see "Numbered items" and "Headings, highlighter
                            # and strikethrough"); no such line = 1
body: |2-
  ## Before you start
  Every release goes out the same way. **Never skip the backup step**. ==Ask Sam first.==

  - [x] Tell the team
  - [ ] Back up the database
      - a sub-bullet (four spaces in)
  1. Copy the build to the server
      1. Check the free disk space first (a numbered sub-item: four spaces in)
  2. Restart the service
  See the [Deployment dashboard](https://example.com) and [diagram.png](attachments/diagram.png).
```

### Colour codes

A colour code is a colour with a name of your own. The list is in `_my_notes.yaml`, one line each: the colour, a
colon, the name. The colour is one of `blue`, `purple`, `pink`, `red`, `orange`, `yellow`, `green`, `teal`,
`graphite`, or any colour written `#RRGGBB`. Names must be different (capitals don't make a name different).

- A note says which one it is marked with in plain words: `color_code: "Current work"`. A note without one has no
  such line, so notes written before there were colour codes are read exactly as before.
- Only notes have one. A tab or directory has no line for it: the window works out which colours are inside it.
- Renaming a colour code in Settings writes the new name into the notes marked with it. Removing one takes the line
  out of those notes. Nothing else in those files changes (not the text, not the dates).
- A note that names a colour code the list doesn't have keeps its line and is simply shown without a colour. Add a
  line with that name to the list and it has its colour again.
- Typed by hand, a line of the list without a colour in front (`- Reference`) is a grey one.
- A backup of one tab, directory or note also holds `_my_notes.yaml`, so the colour codes its notes are marked with
  can come back with them: restoring adds the ones you don't have, and never changes the colour of one you do.

### The text (`body`)

One line per paragraph, written Markdown-style. Every line of the body is two spaces in (that is YAML's rule for a
block of text; `|2-` says so).

A note that ends with empty lines is written `body: |2+` instead. The `+` is YAML's own way of saying "keep the
empty lines at the end"; with `-` they would be dropped. After the last line of text come the empty lines, one
fewer than the note has, because the line break that ends the last written line counts as the first. Every
version of the app reads both forms. Until Dec 15 2026 the app only ever wrote `|2-`, and empty lines left at the
end of a note were not kept.

| Written | Means |
|---|---|
| `plain text` | a paragraph |
| four spaces before a line | one level of indent (tabbed over); eight spaces = two levels |
| `- text` | a bullet (indent it for a sub-bullet) |
| `- [ ] text` / `- [x] text` | a checkbox, empty / ticked |
| `1. text` | a numbered item (indent it for a numbered sub-item); see below |
| `## text` | a Heading; see below |
| `### text` | a Subheading; see below |
| `{center} text` / `{right} text` | a centred / right-aligned paragraph (left-aligned needs nothing) |
| `---` on a line of its own | a line across the page |
| `{table widths="200,120"}` … `{/table}` | a table (see below) |
| `{side-by-side widths="220,220"}` … `{/side-by-side}` | things side by side (see below) |
| `**bold**`, `*italic*`, `<u>underline</u>` | styles |
| `==highlighted==`, `~~struck through~~` | words marked with the highlighter, words with a line through them; see below |
| `<font face="Georgia" size="18">text</font>` | another typeface and / or size (either part may be left out; a size that is not between 1 and 2000 is ignored) |
| `[name](https://example.com)` | a link |
| `[name](attachments/file.png)` | an attached file (in the note's `attachments` folder) |
| `[name](note:6F2C…)` | a link to another note: `note:` and that note's `id` |
| `\*`, `\[`, `\<`, `\\`, and `\-` or `\{` at the start | a backslash keeps the next character as plain text |
| `1\. text` | ordinary words that start with a number and a full stop (not a numbered item) |
| `\## text`, `\# text` | ordinary words that start with one or more `#` and then a space (not a heading) |
| `a \=\= b`, `\~\~` | `=` or `~` that would stand beside another of its kind (two typed in a row, or one right beside a `==` or `~~` mark); a single one between other characters, as in `a = b`, needs nothing |

#### Numbered items

A line that starts with a number, a full stop and a space is an item of a numbered list: `1. Copy the build`.
Four spaces in front make it a sub-item, numbered on its own under the item above it.

- **The numbers are counted again whenever the note is read**, from the order of the lines: the first item of a
  list is 1, the next 2, and so on; a list starts again at 1 after any line at its level that is not a numbered
  item, and under each new item above it. So `7.`, `7.`, `7.` typed by hand is shown and saved as 1, 2, 3, and
  you never have to renumber after moving a line.
- In the window a sub-item is shown as a. b. c. and a sub-sub-item as i. ii. iii., then the same three ways come
  round again further in. In the file every level is written with plain numbers, which is what Markdown readers
  expect.
- Words that merely start like an item are written with a backslash before the full stop: `2\. Call the bank`.
- **`format: "2"`** says the text is written this way. A note file without that line is from before numbered
  lists (version 1.1.0 or earlier): in it, a line such as `2. Call the bank` is exactly those words, and the app
  shows it as such. The line is added the next time the note's text is saved by the app. If you write a note file
  by hand and want numbered items in it, put `format: "2"` (or `"3"`, see below) above `body`.

#### Headings, highlighter and strikethrough

```
## Before you start
### What to check
Keep the ==spare key== in the drawer. ~~Ask at the desk~~ The desk is closed now.
```

- A line that starts with exactly two `#` and a space is a **Heading**; three `#` and a space is a **Subheading**.
  The mark stands where a list mark would: after the indent and after `{center}` or `{right}`
  (`{center} ## Title`). `##` alone on a line is an empty heading. One `#`, or four, are words.
- A heading is not also a list item. Its words may be italic, underlined, highlighted, struck through, in another
  typeface or size, or a link; they are never written bold, because a heading is shown bold anyway.
- `==words==` are marked with the highlighter, `~~words~~` have a line through them. Like `**bold**` they may cover
  part of a line, and may be combined with the other styles. Written by the app, the marks open in the order
  `<font>`, `<u>`, `==`, `~~`, `**`, `*` and close in the reverse order.
- Headings work in table cells and in things side by side too.
- Words that would otherwise read as one of these marks get a backslash: `\## Steps` is the words "## Steps", and
  `a \=\= b` is "a == b". A single `=` or `~` between other characters (`a = b`, `x ~ y`) is written as it is.
- **`format: "3"`** says the text is written this way (and with numbered items, as in format 2). A note file that
  says `format: "2"`, or nothing, is from before (version 1.4.0 or earlier): in it, `## Steps`, `==words==` and
  `~~words~~` are exactly those characters, and the app shows them as such. The line becomes `"3"` the next time
  the app saves the note's text; a note that is only opened and read is not written again. Words like `## Steps`
  in such a note stay words when that happens: they are then written `\## Steps`.
- **An older version of the app** (1.4.0 or earlier) reading a format 3 note shows the marks as typed characters:
  `## Before you start`, `==spare key==`. No words are lost. If that older version then saves the note, the marks
  are saved as typed characters too, and stay characters when the note is opened in this version again.
- If you write a note file by hand and want headings, highlighting or strikethrough in it, put `format: "3"` above
  `body`.

#### Links to other notes

A link to another note is written `[Rollback steps](note:6F2C…)`: the words shown, then `note:` and the `id` of the
note it goes to (the `id:` line at the top of that note's `note.yaml`). Because the id never changes, the link keeps
working when that note is renamed or moved. The words are simply what was typed or chosen when the link was made;
they do not change by themselves when the note is renamed.

To follow such a link by hand, search the notes folder for the id (in Finder, or `grep -r 6F2C… .`): the `note.yaml`
that starts with `id: "6F2C…"` is the note. If no file has it, the note was deleted.

#### Tables

```
{table widths="170,110,220" heights="0,40"}
| **Server** | **Status** | **Notes** |
| mac-mini | {bg=#D3F5DC} Running | text that is longer than the column simply wraps |
| backup-disk | {bg=#FFF3B0} Check | - [x] Tested<br>- [ ] Rotated |
{/table}
```

- One line per row; cells sit between `|` marks, with one space each side.
- `widths` are the columns' widths in points. `heights` (optional) are the rows' least heights; 0 or no `heights`
  at all means "as tall as the text needs".
- A cell holds the same text as any paragraph (bold, links, checkboxes, `{center}`…). `<br>` starts a new paragraph
  inside the cell. `{bg=#RRGGBB}` at the start of a cell is its background colour.
- A `|` that is part of the text is written `\|`.
- A table is always followed by a paragraph (an empty line if nothing else), so there is somewhere to click after it.

#### Things side by side

```
{side-by-side widths="150,210,230"}
{column}
Left column: plain text, or a picture.
- [x] Done
{column}
{table widths="95,85"}
| **Server** | **Status** |
| mac-mini | {bg=#D3F5DC} Running |
{/table}

{column}
Right column: both servers are in the hall cupboard.
{/side-by-side}
```

- One row of columns with no lines around them. `widths` are the columns' widths in points.
- After each `{column}` line come that column's own lines, written exactly as anywhere else: paragraphs, lists,
  pictures, a line across, a table.
- There is no side-by-side inside a side-by-side or inside a table. For a second row, write a second
  `{side-by-side}` right under the first.

## Doing things by hand

The app is meant to be the only thing that changes the notes folder, but it copes when something else does:

- **A folder made or copied by hand** is taken in the next time the app opens: it gets a title from its name
  (underscores become spaces) and its own `id`.
- **A missing or damaged `_tab.yaml` / `_directory.yaml`** only loses the exact title, tags and order; the notes
  inside are untouched.
- **A note whose `note.yaml` you edit by hand** shows your changes the next time it is opened. Plain values without
  quotes, `[a, b]` lists and `#` comments are understood.
- **Save hand-edited files as UTF-8** (what TextEdit and most editors do). A file in another encoding is still read
  as well as it can be, and the app never writes over it on its own; the first time you change that note in the
  app, the file as it was found is kept in the note's `versions` folder (its name ends in `_as-found.yaml`). That
  copy stays until you delete it yourself: it is never thinned out with the earlier versions. The same goes for a
  tab's or directory's own settings file: before the app writes it again, the file as found is kept beside it
  (`_tab_2026-12-13_10-00-00_as-found.yaml`, likewise `_directory_…` and `_my_notes_…`); the app ignores such
  files when it reads the folder.
- **A folder that isn't a notes folder is never taken over.** The app writes a small settings file into every folder
  of the notes folder, so it only uses a folder that is empty or already holds notes.
- Quit the app before changing things by hand, so it does not save over your change.

The app's own settings are not in the notes folder: they are in `~/Library/Application Support/My Notes/settings.json`
(automatic backups go in `Backups` there unless you choose another folder).
