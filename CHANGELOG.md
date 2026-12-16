# Changelog

## After 1.4.0 (no version number yet)

- **Underlined words followed at once by an accent are read back right** (Dec 15 2026). An accent can be a
  character of its own that joins the letter before it. When underlined words, or words in another typeface or
  size, were followed at once by such an accent, the note came back with the mark typed in its text (`</u>`) and
  the underline running to the end of the line. No words were lost; only the styling was read wrong. It takes
  unusual pasted text to meet it. A checker's generated notes found it while the new headings were being
  tested, and the fault was as old as the app.
- **Backups that are checked** (Dec 15 2026). After My Notes makes a backup, by hand or automatically, it opens
  it again and checks it: every file in it is whole, the attached files too, and every note in it can be read. A
  backup made by hand then says "The backup was saved as … and checked: all 12 notes in it can be read."
  Settings › Backups has a new line at the top of Automatic backups that always says how they stand: "Last
  backup: today at 9:12 AM. Checked: all 412 notes in it can be read.", or that none has been made yet, or that
  they are off, or **"Backups have stopped"**, with when the last good one was made, since when they have failed
  and why in plain words (the disk for backups is not plugged in, there is not enough room, the folder can't be
  written to, the backup could not be read back). When automatic backups stop, the message window now comes up
  once when the trouble starts and once each time the app is opened while it lasts; it used to come up every
  hour. The app goes on trying every hour, and a newly chosen folder is tried at once.
  A new backup that fails its check never pushes out a good one: the oldest backups are removed only after the
  new one has passed, and the one that failed is set aside in the folder for backups under a name that begins
  "Could not be read back" (one such file at most; it goes when a backup works again). Found and fixed on the
  way: two automatic backups made in the same second no longer share a name (the second used to replace the
  first); a note deleted while a backup is being made no longer makes the backup fail; Show in Finder no longer
  tries to make the backups folder on a disk that is not plugged in; and making a backup no longer writes
  anything into the notes folder. The check does not unpack attached files, so a notes folder with gigabytes of
  pictures is checked in a moment (2,000 notes and a 300 MB file: under two seconds). The guide's page on
  backups says all this, with two new pictures.
- **Headings, a highlighter and strikethrough** (Dec 15 2026). A paragraph can now be a **Heading** or a smaller
  **Subheading**: choose it from the new first menu in the formatting bar, which always says what the line is,
  or press ⌥⌘1 and ⌥⌘2 (⌥⌘0 makes it Ordinary Text again). The button beside that menu lists the note's
  headings; click one to go there. After B, I and U there are two new buttons: **strikethrough** (⇧⌘X), a line
  through the words, and the **highlighter** (⇧⌘H), yellow behind them (a deep amber in the dark looks, so the
  words stay easy to read). All of it is in the Format menu too, works in tables and in things side by side, and
  comes out in a PDF and on paper. A heading is always bold, and Return at its end starts ordinary text again.
  In the note file these are written the way other programs write them, `## Heading`, `### Subheading`,
  `==highlighted==` and `~~struck through~~`, and the file says `format: "3"`. **Your existing notes are read
  exactly as before**: a note written earlier keeps characters such as `## ` and `==` as the words they are, and
  it is written in the new form only the next time you change its text. An older copy of the app shows the new
  marks as typed characters and loses no words. Docs/Format.md has the details.
  To make room, the formatting bar is a little tighter (it still shows whole in the narrowest window with the
  folders hidden, and a test now keeps it so); a note's own window opens 980 points wide instead of 840, so its
  whole bar shows beside Done; and on paper the note's name is larger when the text is, so it stays above a
  Heading. The guide has a new page, "Headings, the highlighter and strikethrough", its pictures of the window
  and of the bar were taken again, and the example notes have one more, "Garden plans".

## 1.4.0 — Dec 15 2026

A user guide inside the app, a quick note from any app, every note with one colour code or tag in one list, and
a plain word when the notes folder is not where it was or a note can't be saved.

- **Help › My Notes Help: the user guide in a window of its own, with pictures** (Dec 15 2026). The guide is now 22
  short pages instead of one long document: what My Notes is, the window at a glance, tabs and directories,
  writing, lists, tables, files and pictures, links, searching, tags, colour codes, quick notes, a note in its own
  window, the item by the clock, PDF and print, saving and earlier versions, deleting, backups, where your notes
  are kept, a notes folder that is not where it was, Settings, and the keys. It has 22 pictures taken from the app
  on example notes. The picture of the window has a number on each part, and the formatting bar a number under
  each control, matching the list and the table beside them. Open it with Help › My Notes Help or ⌘?; **Help ›
  Keyboard Shortcuts** goes straight to the keys. The pages are listed on the left in six groups, **Search the
  help** shows only the pages that mention a word, a link in a page opens that page and **Back** returns, ⌘F
  goes to the search box, and Esc clears a search and then closes the window. The window follows your colour theme, and the guide comes with
  the app, so it works with no internet. While it is in front, the Format menu and the other note commands leave
  the note behind it alone.
  The pages are plain Markdown in `Help/` (`index.md` lists them) and read the same on GitHub; BUILD_APP.sh copies
  them into the app. `Docs/Using.md` and `Docs/Backups.md` are gone: their words are these pages now, so there is
  one guide, not two. While it was rewritten, two readers checked about 395 of its statements against the code
  and 8 were wrong or misleading; they are corrected (the List menu's items are Bulleted List and Numbered List;
  a new note goes beside the selected note, not inside it; a quick note put away with Esc is kept only while My
  Notes stays open; on a new Mac set up by hand, copy the notes over before opening the app).
  `tools/guide_pictures/make.sh` takes the pictures again when a screen changes.
- **A quick note from any app** (Dec 15 2026). While you are working in another app, press ⌃⌥⌘N and a small Quick
  Note window opens in front. Type the thought and press ⌘Return: it is saved as an ordinary note in a tab called
  "Quick Notes", named after its first line, and the window goes away. Esc puts the window away and keeps what
  you typed for next time. The window also opens from **Quick Note…** in the panel by the clock and from File ›
  Quick Note…. Settings › General has the shortcut (three others to choose from, or Off) and the tab quick notes
  go in. The panel by the clock is a little wider, to fit its fourth button.
- **Every note with one colour code or one tag, and tags chosen from the ones you have** (Dec 15 2026). A small
  button beside the search box lists your colour codes and your tags, each with how many notes have it. Choose
  one and the results show every note with it, from every tab, most recently changed first; words typed in the
  search box narrow the list. A click on a tag under a note's title does the same. The tags sheet is new too:
  the note's tags are at the top, and under "Your tags" are all the tags you already use, to click. As you
  type a new tag the list narrows to the ones like it, and if you type one that is nearly a tag you have
  ("cars" when there is "car"), My Notes asks whether to use the one you have or add the new one anyway.
- **A notes folder that is not where it was is reported** (Dec 15 2026). If the notes folder is not there when My
  Notes starts (it is on a disk that is not plugged in, or it was moved or renamed in the Finder), the app used to
  make a new, empty folder in its place, or show an empty window, without a word. It now changes nothing and
  says "Your notes folder is not where it was", with the place your notes were kept and three choices: **Look
  Again** (after plugging the disk in or putting the folder back), **Choose the Folder…** (where it is now) and
  **Start New Notes There** (asked first; only if the notes are gone for good). No backup runs meanwhile.
- **A note that can't be saved says so, and My Notes keeps trying** (Dec 15 2026). When a note can't be saved (the
  disk is full, or the notes folder is on a disk that was unplugged), the line under its title now says "Not saved
  yet. Trying again." in orange, where it said "Saved" and the time; rest the pointer on it for the reason. My
  Notes tries again by itself every 30 seconds and whenever you come back to it, and the message about the
  trouble appears once, not at every try. A note being edited in its own window does the same. Leaving such a
  note still asks first.

## 1.3.0 — Dec 15 2026

Editing a note in its own window, a window to check a PDF you export, and the 39 fixes of a full review.

- **A blank line left at the end of a note is kept** (Dec 15 2026). Press Return at the end of a note, go to
  another note and come back: the empty line used to be gone, unless you had typed at least a space on it. Empty
  lines at the end are now saved like the rest of the note, in the main window and in a note's own window. In the
  files this shows only for a note that ends with empty lines: its text starts `body: |2+` in place of
  `body: |2-`, which is YAML's own mark for "keep the empty lines at the end". Every earlier version of the app
  reads that form, and no existing note is touched.
- **Review of Dec 13 2026: 39 findings, all fixed, each with a test.** Six reviewers read everything written since
  the last review. What is different now:
  - **Your words.** An empty line typed at the end of a note in its own window no longer vanishes when the note
    saves itself. A note that cannot be saved is no longer left without asking: open another note, change tab,
    close its window, change the notes folder or quit, and My Notes asks first (Cancel keeps the note open with
    your words in it; Leave Anyway gives up what was typed since the last save that worked). Changing the notes
    folder saves and closes the notes' own windows of the folder you leave. Undo after pictures are switched, or
    after the note is made larger or smaller, can no longer change the wrong words or write a wrong size into
    the note: there is then nothing to undo back to, as after opening a note.
  - **Lists.** A line joined onto the item below it no longer leaves that item's bullet in the middle of the
    line. What is typed, pasted or dropped in front of a bullet, box or number goes to the start of the item's
    words, and the item stays an item. Text dragged to another place in the same note keeps its list form. An
    item pasted into an empty item no longer shows two bullets. The list buttons switch a list off again when a
    line across the page is among the chosen lines. Underline leaves bullets, numbers and boxes alone.
  - **Tables, links and attached files.** A link, a file or a note put in at the start of a table cell, or
    dropped on a cell, stays in that cell and the table stays whole. Words typed in a coloured cell are dark in
    the dark look too. A letter typed inside a link's words belongs to the link. A web address with a space or
    an accented letter is kept exactly as you wrote it. Deleting an attached file of a note that is not open
    takes its links out of tables and side-by-side columns as well.
  - **Looking at a note.** Making the note larger or smaller, or changing the standard typeface, keeps the place
    you were reading. Pictures narrower than the picture width, and text lined up with Tab, grow and shrink
    with the note. A long number (100.) no longer pushes its item to the right. Bold and italic stay in a
    typeface that has no such letters (italic in Marker Felt). The insertion point stays at the same words when
    pictures are switched on or off. Find Next leaves the keys in the find bar.
  - **Windows, tabs and search.** Opening a note while search results show puts the search away, so the note is
    never opened out of sight. A tab no longer reopens a note that was moved to another tab. A note's own window
    is named after the note also after a rename, and closes cleanly when opened again straight away. Duplicate,
    Export as PDF and Print in the File menu go by the note in the window in front.
  - **The note files.** A file that is not ordinary text is kept as it was found before a rename, a tag or a
    restored version writes over it, and that copy is never thinned out with the earlier versions. A line
    numbered by hand that you turn into a real numbered item in an older note is now saved as one. Words that
    only look like a line across the page (three dashes and a space) come back as words. A table cell ending in
    a backslash no longer gains a space. A size no text can have, in a file edited by hand, no longer stops the
    app.
- **No more "Tags" box when saving a file** (Dec 13 2026). The panel that asks where to save an exported PDF had a
  Tags box in it. Those were the Finder's own tags, nothing to do with a note's tags, and there was no reason to
  be asked. It is gone, there and in the two other places the app saves a file (a copy of an attached file, a
  backup).
- **A PDF you export opens in a window to check it** (Dec 13 2026). Export as PDF… still asks where to save the
  file. Once it is saved, the PDF now opens in a window of its own, like an attached file: **Show in Finder**
  opens the folder with the file selected, **Open** opens it in your Mac's PDF app, and **Delete…** moves it to
  the Trash (asked first; the note is not changed). Under the file's name the window says where it was saved.
- **Fix: the panel by the clock** (Dec 13 2026). It lists your five most recently changed notes instead of six
  (and five search results). With six, the buttons along its bottom — New Note…, Open My Notes, Quit — were cut
  off. The panel keeps its size.
- **Fix: a picture as the last line of a note** (Dec 13 2026). Switching pictures on and off (the picture button
  in the bar) with a picture at the very end of a note left the window in a muddle: the note stayed scrolled past
  its own end, with nothing drawn under "End of note" and sometimes part of the picture still showing, until
  something made the window draw again. The note now takes its new height straight away, stays where you were
  looking, and is drawn afresh whenever its whole text is put in again (another note opened, pictures switched,
  another size). Also: the "End of note" line and the shading under it were cut off a little short of the pane's
  sides in any note with words in it, and ran the whole width only in an empty note; they now run the whole width
  everywhere, as they were meant to.
- **Edit a note in its own window** (Dec 13 2026). A note opened with Open in a New Window still opens for
  reading, and now has an **Edit** button at the top right. Click it and you can change the note there: the
  formatting bar appears along the top, and Edit becomes **Done**, which makes the window a place to read again.
  There is no Save button: it saves by itself like the main window does — a moment after you stop typing, and
  when you click another window, close this one or quit. If the same note is also open in the main window, each
  shows what the other saved straight away, so nothing typed in one is lost to the other. While a note's own
  window is in front, the Format menu, ⌘K, Print and Export as PDF are for that note.
## 1.2.0 — Dec 12 2026

Colour codes, numbered lists, links between notes, a note as a PDF, and a faster app as the notes pile up.

- **Colour codes for notes** (Dec 11 2026). In Settings › Colour Codes you make your own: a colour and a name for
  it, such as blue for "Current work". Right-click a note › Colour Code to mark it (or use the menu under the open
  note's title); No Colour takes it off. A marked note's whole row in the folder tree is tinted in its colour.
  Tabs and directories can't be marked: a directory shows a small dot for each colour of the notes inside it, in
  its sub-directories too, so you can see where your marked notes are without opening everything (a switch in
  Settings turns the dots off). Renaming a colour code keeps its notes marked; removing one only takes the colour
  off them. In the note's file it is one plain line, `color_code: "Current work"`, and the list is in
  `_my_notes.yaml` (Docs/Format.md). Backups bring the colour codes of their notes back with them.
- **Fixed: ⌘F did not find anything inside a note** (Dec 12 2026). The menus had no Find command, so ⌘F went to
  the search box at the top instead. Edit now has **Find in This Note…** (⌘F), Find and Replace… (⌥⌘F), Find Next
  (⌘G), Find Previous (⇧⌘G) and Use Selection for Find (⌘E): the Mac's own find bar opens over the note's text,
  also in a note's reading window. ⇧⌘F is still the search through every note.
- **Fixed: the app got slower as notes piled up** (Dec 12 2026). After every new note, rename, move, tag or colour
  it read every note again from the disk, and it did so twice for every letter typed in a New Note or Rename box.
  Now a note is read again only when its file has changed, and a name is checked against what the window already
  shows. Measured on scratch notes: with 1,000 notes each of those went from 0.6 seconds to about 0.02, with 3,000
  from 1.9 seconds to about 0.07; opening the app with 1,000 notes went from 0.6 seconds to about 0.16. Nothing
  about the note files changed.
- **A pasted web address is a link straight away** (Dec 12 2026). It used to arrive as plain words that could not
  be clicked. An address among other pasted words becomes a link too (one that starts with http://, https:// or
  www.). Select some words and paste an address over them, and the words become the link. One Undo takes it back.
- **Duplicate** (Dec 12 2026). Right-click a note or directory › Duplicate (or File › Duplicate This Note, ⌘D)
  makes a copy right after it, called "… copy", with the same text, tags, colour code and attached files and no
  earlier versions. A copied note opens straight away. Made for things written again and again, such as a checklist.
- **Untick Every Box** (Dec 12 2026), in the formatting bar's list menu and the Format menu: every ticked box in
  the open note is emptied, in tables and side-by-side columns too, so a checklist is ready for next time. One
  Undo puts every tick back.
- **Numbered lists** (Dec 12 2026), in the formatting bar's list menu (Numbers) and Format › Numbered List
  (⇧⌘7). The list numbers itself — 1. 2. 3. — and is counted again whenever an item is added, removed or moved.
  **Sub-items are numbered too** (Tab): a. b. c. under their item, i. ii. iii. one step further in. Bullets and
  checkboxes can sit under an item without interrupting the count. In the note file an item is a plain line,
  `1. Copy the build` (sub-items four spaces in), and the file says `format: "2"`; a note from before, where a
  line like "2. Call the bank" was just words, keeps exactly those words. Copied into another app, a list keeps
  its numbers, and a checkbox goes as ☐ or ☑. Lines numbered by hand become a real list when you select them and
  choose Numbers: the typed "1. ", "2. " go and the list's own numbers take their place.
- **Links from one note to another** (Dec 12 2026). The link button (and Format › Link to Another Note…, ⌥⌘K) now
  offers **To another note**: type part of its name, pick it from the list, Add. Or right-click a note in the
  folder tree › Copy Link to This Note and paste it, or drag the note from the tree into the text. Clicking the
  link opens that note wherever it is; new **‹ ›** buttons at the top left (Go › Back / Forward, ⌃⌘← / ⌃⌘→) take
  you back to where you were and forward again. A link keeps working when its note is renamed or moved, and says
  so if the note has been deleted. In the note file it is `[Rollback steps](note:…)` with that note's id.
  (Before, a row dragged from the tree onto the text dropped a meaningless row of letters and digits into it.)
- **Export as PDF, and Print** (Dec 12 2026). File › Export as PDF… (⇧⌘E; also in a note's right-click menu)
  saves a note as a PDF to send to someone who doesn't have the app, or to keep; File › Print… (⌘P) prints it.
  The note is laid out for paper: its name and place at the top, dark on white whatever look the window has, its
  lists, checkboxes, tables and pictures, and its name with the page number at the foot of every page.
- **Recent notes in the main window** (Dec 12 2026): a clock button to the left of the search box lists the ten
  notes you changed last, newest first, with where each is and when it was changed; click one to open it. The
  same list is under Go › Recent Notes. (Until now it was only in the optional item by the clock.)
- **Arrow keys in the folder tree** (Dec 12 2026). Click anywhere in the tree and the keys work in it: ↓ ↑ move
  through the rows (a note opens as you reach it), → opens a directory or goes into it, ← closes it or goes to
  the directory around, Return opens or closes a directory and on a note puts the insertion point in the note,
  and Delete (⌫, or File › Delete… ⌘⌫) deletes the selected row after asking. The row the keys move to is kept
  in sight. Clicking in the note gives the keys back to the note.
- **Fixed: a long note reopened when the app starts began a little way down** (Dec 12 2026): its first line sat
  tight under its title, the space above it scrolled out of sight. There since 1.0. It now starts at its top.
- **Fixed: Settings › Colour Codes opened with the first colour code's name selected** (Dec 12 2026), so a stray
  key would have renamed it. No box has the keys until you click in one.

## 1.1.0 — Dec 8 2026

- **Hide the folders so the note has the whole window** (Dec 8 2026). The line between the folders and the note
  drags just as before (200 to 420 points) and now has a small grip on it, like the drawer handle in My Business
  Manager: click it (or press ⌃⌘S, View › Hide Folders) and the folders slide away; the grip then waits at the
  window's left edge to bring them back. Dragging the line past the narrowest the folders go closes them too. The
  folders' width and whether they are hidden are remembered.
- **The grip drags as well** (Dec 8 2026): press on it and drag to move the line, just like dragging the line itself
  — wider, narrower, past the narrowest to close the folders, out from the window's edge to open them. A press that
  doesn't move is still a click.
- **The window can be much shorter** (Dec 8 2026): 280 points at the least, half of the 560 it was.

## 1.0.0 — Dec 7 2026 (the first release)

- **Fixed: a table inside a Side by Side column could not be clicked into properly.** A click in the top or
  bottom part of a cell, or in an empty cell beside a taller one, put the insertion point somewhere else. Any click
  inside a cell now lands in that cell. A press on a table line that is not followed by a drag is now an ordinary click.

- **Easier to make things at the top level of a tab.** A line under the Note / Directory buttons says where new
  items will go, with a **Top Level** button beside it; clicking anywhere in the tree that is not a row selects
  nothing; and right-clicking the empty part offers New Note / New Directory at the Top Level.

- **Fixed after the release: a red "there is already one called that" message flashed** when a new tab, directory
  or note was made, although it had been made correctly. The name box was checking the name once more while it closed.

Everything below was built during the day as version 0.5.0 and became 1.0.0 that evening.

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
- **A full review of the code, and all 16 things it found fixed**, each with a test:
  - A note file saved by another program in another text encoding is no longer replaced by an empty note; it is read
    as well as it can be and left untouched until you change it in the app (the file as found is then kept as a version).
  - A note is no longer cut short at a line that starts with an accent or an invisible character (common in text
    pasted from the web).
  - Undo after making or removing a bullet or checkbox puts back exactly what was there.
  - Attached files are removed only when you leave a note, never because you switched to another app, and never
    after a save that failed.
  - Cutting or copying a picture or file from one note and pasting it into another brings the file along.
  - Starting a search right after typing no longer loses the last words.
  - Choosing a folder that already holds other things as the notes folder is refused; the app offers a new
    "My Notes" folder inside it instead. A wrong folder in the settings file is shown empty and left untouched.
  - A link typed as `localhost:3030` or `mac-mini:3030/page` now opens (as http://); `example.com` still becomes https://.
  - Automatic backups can't be put inside the notes folder.
  - After Tab, a list button or an alignment on several selected lines, the lines stay selected.
  - Smaller ones: backing up a tab whose name starts with "-", a line starting with `{Center}` in capitals, dragging
    a tab to the end (drop it on the +), the preview window reading its file once.
- **Earlier versions can be deleted.** In the versions window, Delete This Version… removes the selected version
  (asked first; to the Trash). After a restore the window stays open with the version you came from selected, so it
  can be deleted straight away.
- **Tabs must have names of their own.** Making or renaming a tab to a name another tab has (in any capitals) is
  refused, and the name box says so while you type.
- **Dragging in the tree can place things precisely.** Drop on a row's top or bottom edge to put the item before or
  after it (a line shows where), or on the middle of a directory to put it inside. A note can now go above the first
  directory of a tab.
- **Pictures and links can be dragged to another place in the note.** Press, hold and drag; the insertion point
  shows where it will land. A plain click still opens them.
- **Edit Link… changes the friendly name too.** Right-click a link for a window with both its name and its address;
  for an attached file or picture, its name. The menu also has Open, Remove Link and Copy Address.
- **Checkboxes tick in a note's own reading window.** The rest of that window stays read-only.
- **Bullets and checklist are one menu in the formatting bar** (No List / Bulleted List / Checklist), like alignment.
- **Plain view / Page view is chosen in Settings › Appearance only**; its switch was taken out of the formatting bar.
- **A + menu in the formatting bar** (after the versions button), with:
  - **Line Across the Page**: a separator to split a note into sections.
  - **Table…**: a table of the rows and columns you ask for. Text wraps in its cells; Tab moves between them;
    right-click for adding and deleting rows and columns, a cell's colour, the table's size and deleting it; drag
    the table's lines to resize a column or a row. In the note file a table is plain rows of `| cell | cell |`.
  - **Side by Side** (2, 3 or 4 columns): one row of invisible columns that hold text, pictures or a table, so a
    picture can sit next to a small table next to some text. A faint outline shows the columns while you are in
    them; drag the line between two to resize; right-click to add or delete a column or to remove the layout and
    keep its contents. In the note file it is `{side-by-side}` with a `{column}` line before each column.
- **Fixed: the menu bar panel came loose from the menu bar** and drifted down the screen while searching. It now
  keeps one size.
- **An "End of note" mark** under the last line of a note (below any blank lines at the end), with everything below
  it lightly tinted, so the real end is easy to see. Settings › Appearance turns it off.
- **Colour themes** in Settings › Appearance: Standard (the Mac's light or dark), four light ones (Paper, Sky, Mint,
  Rose) and four dark ones (Midnight, Forest, Graphite, Plum). The accent colour works with all of them.
- **Fixed: Return under a table at the end of a note** made the table's last row taller each time.
- **Names must be different within one place.** Two directories, or two notes, in the same tab or directory can't
  share a name (capitals ignored); the name box says so while you type, and moving something onto a taken name is
  refused with the reason. The same name elsewhere is fine.
- **Tabs can be dragged to a new place**: press, hold and drag onto another tab (left half = before, right half = after).
- **Clicking the empty part of the folder tree selects nothing**, so new notes and directories go at the top level
  of the tab.
- **An optional item by the clock in the menu bar** (Settings › General; off to begin with), like Data Syncer's: a
  search box, the six most recently changed notes, New Note, Open My Notes and Quit.
