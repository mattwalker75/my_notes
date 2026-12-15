# Backups and restoring

## What a backup is

A backup is an ordinary `.zip` file holding the same folders as your notes folder (see [Where your notes are kept](where-notes-are.md)), plus a small file, `_backup.yaml`, that says what the backup holds. Because it is a plain zip, it can also be opened by hand.

## Making one

- **Everything**: File › Back Up Everything…, or Settings › Backups › Back Up….
- **One tab, directory or note**: right-click it › Back Up This Tab… (or Directory, or Note), or pick it in Settings › Backups.

You choose where the file is saved.

## Automatic backups

Turn on Settings › Backups › **Back up everything automatically**. Choose how often (every day, week or month), how many to keep, and the folder they go in.

- A backup is made while the app is open, when one is due.
- The oldest are removed beyond the number kept.
- A folder on another disk or in a cloud folder is the safest place.
- The folder can't be inside the notes folder, because each backup would then hold all the earlier ones.

## Restoring

Choose File › Restore From a Backup…, or use Settings › Backups. After you choose the file, the app says what it holds and asks how to bring it back.

> Restoring never replaces anything you have.

| Choice | What happens |
|---|---|
| **Put it back where it was** | Only what is missing is put back. A note that is still there is left exactly as it is, even if the backup's copy is different. Use this for something deleted by mistake |
| **Bring it in as a copy** | The backup comes in beside what you have, under a name with the ending you type (to begin with, `restore`): the tab “My work” comes in as “My work restore”. A backup of everything brings every tab in as a new tab |
| …and **Put it in** | For a backup of a directory or a note, the copy can go into any tab or directory you pick, instead of where it was |

Notes that are marked with a colour code come back marked. If the backup's notes use a colour code you no longer have, it is added to your list. One you do have keeps the colour it has now.

To get an older text of a note that still exists, bring the backup in as a copy and compare, or use the note's earlier versions. See [Saving and earlier versions](saving-and-versions.md).
