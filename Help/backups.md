# Backups and restoring

## What a backup is

A backup is an ordinary `.zip` file holding the same folders as your notes folder (see [Where your notes are kept](where-notes-are.md)), plus a small file, `_backup.yaml`, that says what the backup holds. Because it is a plain zip, it can also be opened by hand.

## Making one

- **Everything**: File › Back Up Everything…, or Settings › Backups › Back Up….
- **One tab, directory or note**: right-click it › Back Up This Tab… (or Directory, or Note), or pick it in Settings › Backups.

You choose where the file is saved. When it is made, a message says it was saved and checked. See “Every backup is checked” below.

## Automatic backups

Turn on Settings › Backups › **Back up everything automatically**. Choose how often (every day, week or month), how many to keep, and the folder they go in.

- A backup is made while the app is open, when one is due.
- The oldest are removed beyond the number kept.
- A folder on another disk or in a cloud folder is the safest place.
- The folder can't be inside the notes folder, because each backup would then hold all the earlier ones.

## Every backup is checked

A backup that can't be opened is no backup. So after My Notes makes one, by hand or automatically, it opens it again and checks it:

- every file in it is whole, the attached files too;
- every note in it can be read.

A backup made by hand tells you straight away: “The backup was saved as … and checked: all 12 notes in it can be read.” If it could not be read back, the message says so and why. Make it again, or save it somewhere else.

## How automatic backups stand

![The line at the top of Automatic backups, in Settings › Backups, when all is well.](pictures/backups-checked.png)

The line at the top of Settings › Backups › **Automatic backups** always says how they stand.

| The line says | What it means |
|---|---|
| **Last backup: today at 9:12 AM. Checked: all 412 notes in it can be read.** | All is well |
| **No backup has been made yet.** | Automatic backups are on, and the first one is still to come |
| **Automatic backups are off.** | Nothing is backed up by itself |
| **Backups have stopped.** | The last tries failed. The line says when the last good backup was made, since when they have failed, and why |

## If backups stop

![The same line when backups have stopped: since when, and why.](pictures/backups-stopped.png)

The usual reasons are that the folder for backups is on a disk that is not plugged in, or that the disk is full.

- My Notes tells you once, in a message, when the trouble starts, and once more each time you open the app while it lasts.
- It goes on trying by itself every hour, and whenever you press **Back Up Now**.
- When a backup works again, the line in Settings says so. There is no message for that.

What to do: plug the disk in, make some room on it, or choose another folder with **Choose Folder…**. A newly chosen folder is tried at once.

A new backup that fails its check never pushes out a good one: the backups made before it are all kept. The one that failed is set aside in the folder for backups, under a name that begins “Could not be read back”. Only the newest such file is kept, and it is removed when a backup works again.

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
