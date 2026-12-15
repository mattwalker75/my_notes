# Where your notes are kept

Your notes are ordinary folders and text files. What you see in the window is exactly what is on the disk: one folder for each tab, each directory and each note.

```
My Notes/                                 the notes folder
  My_work_tab/                            a tab
    project_1/                            a directory
      deployment_information/             a directory inside it
        How_I_do_a_deployment_note/       a note
          note.yaml                       its name, tags and text
          attachments/                    the files and pictures attached to it
          versions/                       its earlier versions
```

- A tab's folder ends in `_tab` and a note's in `_note`. A directory's folder is just its name.
- `note.yaml` is a plain text file. The note's words are in it, written much as you typed them, so any text editor can open it.
- Small files whose names begin with `_` (such as `_tab.yaml`) keep the exact names and the order of what is in a folder.

To see a note's folder, right-click the note › **Show in Finder**.

## Which folder

The first time My Notes opens, your notes go in a folder called “My Notes” in your home folder.

To start keeping notes in another folder, choose it in **Settings › General › Notes folder**. Choosing another folder does not move the notes you have.

To move your notes to another place:

1. Quit My Notes.
2. Move the notes folder in the Finder.
3. Open My Notes again. It says the folder is not where it was. Click **Choose the Folder…** and choose the folder where it is now.

See [If your notes folder is not where it was](missing-folder.md).

## On a new Mac

Copy your notes folder to the new Mac first, then open My Notes.

- If you put the folder in the usual place (a folder called “My Notes” in your home folder), My Notes finds it by itself.
- If you put it anywhere else, choose it in **Settings › General › Notes folder**. My Notes will have started a new “My Notes” folder in your home folder, holding only an empty tab called “Notes”.

## Changing the files yourself

You can read the files with any app. If you change them outside My Notes, the changes are taken in the next time My Notes opens. It is safer to change notes in the app, and to keep a backup. See [Backups and restoring](backups.md).

Every line of these files is described in `Docs/Format.md`, which comes with the project.
