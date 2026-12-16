#!/bin/bash
# Makes the pictures of the user guide (Help/pictures) again, from the app itself.
#
# Usage: tools/guide_pictures/make.sh            (from the top of the repository, after `swift build`)
#
# What it does: for each picture it starts the debug build (.build/debug/MyNotes) on a scratch home holding the
# example notes — never your own notes — lets it draw its own windows into PNG files (MYNOTES_SNAP) and quit, then
# cuts out the part the guide shows. Windows of the app flash up on the screen for a few seconds each; that is
# expected. It takes about two minutes and needs a screen at least 1180 x 1000 points.
#
# Two pictures carry numbers: the-window.png (a number on each part of the window) and formatting-bar.png (a
# number under each control). The numbers match the list in Help/the-window.md and the table in Help/writing.md,
# and their places are written below in points from the picture's top-left corner: when the window's layout
# changes, look at the new picture and move them.
#
# One picture is put together from two: headings-list.png. The app draws the list of headings (a popover) into a
# picture of its own, so paste.swift puts it back under its button in the picture of the window.
#
# The widths used here (1160 for a whole window) are the narrowest at which all of the formatting bar shows beside
# the folder tree.
#
# Not made here, on purpose: a picture of the find bar (it shows the word last searched for anywhere on this
# Mac), and pictures of Settings panes with pop-up menus (those come out as empty boxes in these pictures).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
app="$repo/.build/debug/MyNotes"
out="$repo/Help/pictures"
[[ -x "$app" ]] || { echo "Build the app first: swift build" >&2; exit 1; }

work="$(mktemp -d "${TMPDIR:-/tmp}/mynotes-guide-pictures.XXXXXX")"
echo "Working in $work"
swiftc -O "$here/annotate.swift" -o "$work/annotate"
swiftc -O "$here/crop.swift" -o "$work/crop"
swiftc -O "$here/paste.swift" -o "$work/paste"

# take <name> <home> VAR=value ...  — one run of the app that draws its windows into $work/raw/<name>
take() {
    local name=$1 home=$2; shift; shift
    mkdir -p "$work/raw/$name" "$work/$home"
    env MYNOTES_HOME="$work/$home" MYNOTES_SAMPLE=1 MYNOTES_LOOK=light MYNOTES_SNAP="$work/raw/$name" "$@" "$app" > "$work/run.log" 2>&1 &
    local pid=$! n=0
    while kill -0 $pid 2>/dev/null && [[ $n -lt 75 ]]; do sleep 0.2; n=$((n + 1)); done
    if kill -0 $pid 2>/dev/null; then kill $pid; echo "The app was still open after 15 seconds while making “$name” and was stopped." >&2; exit 1; fi
}
# the picture of the window called <title> in the run <name>
shot() { ls "$work/raw/$1/"*"-$2.png" | head -1; }
crop() { "$work/crop" "$@" > /dev/null; }

main="My Notes"; note="How I do a deployment"

echo "The window, with numbers"
take overview home MYNOTES_WINDOW=1160x700
"$work/annotate" "$(shot overview "$main")" "$out/the-window.png" \
    1:110,47 2:344,26 3:738,26 4:782,52 5:847,26 6:395,80 7:130,440 8:262,450 9:640,140 10:565,191 11:640,221 12:974,221

echo "The formatting bar, lists, a table, the folder tree"
take tall home MYNOTES_WINDOW=1180x994
crop "$(shot tall "$main")" "$work/bar.png" 262 98 892 37
BAND=34 "$work/annotate" "$work/bar.png" "$out/formatting-bar.png" \
    1:56,54 2:125,54 3:203,54 4:346,54 5:475,54 6:549,54 7:620,54 8:676,54 9:709,54 10:768,54 11:833,54 12:867,54
crop "$(shot tall "$main")" "$out/lists.png" 276 322 480 330
crop "$(shot tall "$main")" "$out/table.png" 276 735 566 172
crop "$(shot tall "$main")" "$out/colour-codes.png" 0 98 262 290

echo "Headings, the highlighter and strikethrough, and the list of headings open under its button"
# (on a home of its own: the note that is open is remembered, and the pictures after these need the first one)
take headings home-headings "MYNOTES_NOTE=Garden plans" MYNOTES_WINDOW=1160x640
crop "$(shot headings "$main")" "$out/headings.png" 262 98 898 504
take headingslist home-headings "MYNOTES_NOTE=Garden plans" MYNOTES_SHEET=headings MYNOTES_WINDOW=1160x640
LIGHT=1 "$work/paste" "$(shot headingslist "$main")" "$(shot headingslist window)" "$work/withlist.png" 229 138 > /dev/null
crop "$work/withlist.png" "$out/headings-list.png" 170 98 640 250

echo "Side by side and the end-of-note mark (the note drawn at 75% so all of it fits)"
take zoom home-zoom MYNOTES_ZOOM=75 MYNOTES_WINDOW=1180x994
crop "$(shot zoom "$main")" "$out/side-by-side.png" 280 752 500 80
crop "$(shot zoom "$main")" "$out/end-of-note.png" 262 846 918 60

echo "Search, and notes by colour code or tag"
take search home MYNOTES_SEARCH=server MYNOTES_WINDOW=900x500
cp "$(shot search "$main")" "$out/search.png"
take colour home "MYNOTES_FILTER=colour:Current work" MYNOTES_WINDOW=900x420
cp "$(shot colour "$main")" "$out/notes-by-colour-code.png"
take tag home "MYNOTES_FILTER=tag:deploy" MYNOTES_WINDOW=900x420
cp "$(shot tag "$main")" "$out/notes-by-tag.png"

echo "Tags"
take tags home MYNOTES_SHEET=tags
cp "$(shot tags window)" "$out/tags.png"
take tagsnear home MYNOTES_SHEET=tags MYNOTES_TAG_TYPED=meeting
cp "$(shot tagsnear window)" "$out/tags-nearly-the-same.png"

echo "A quick note, the panel by the clock, a note in its own window, a link to a note"
take quick home MYNOTES_SHEET=quickNote
cp "$(shot quick "Quick Note")" "$out/quick-note.png"
take panel home MYNOTES_SHEET=menubar
crop "$(shot panel "Menu bar panel")" "$out/by-the-clock.png" 0 28 400 400
take notewin home MYNOTES_SHEET=noteWindowEdit
crop "$(shot notewin "$note")" "$out/note-window.png" 0 0 980 400
take notelink home MYNOTES_SHEET=noteLink
cp "$(shot notelink window)" "$out/link-to-a-note.png"

echo "Settings"
take colours home MYNOTES_SETTINGS=colours
crop "$(shot colours Settings)" "$out/colour-codes-settings.png" 0 0 640 342
take appearance home MYNOTES_SETTINGS=appearance
crop "$(shot appearance Settings)" "$out/themes.png" 0 0 640 346

echo "Settings › Backups: how automatic backups stand (from settings written by hand: a picture run makes no backup)"
# dates are seconds since 1 January 2001, as the app writes them: today at 09:12, then twelve and eleven days ago
at() { echo $(( $(date "$@" +%s) - 978307200 )); }
mkdir -p "$work/home-backups-good" "$work/home-backups-stopped"
cat > "$work/home-backups-good/settings.json" <<EOF
{ "look" : "light", "autoBackup" : true, "backupFolder" : "/Volumes/Backup disk/My Notes backups",
  "lastAutoBackup" : $(at -v9H -v12M -v0S), "lastBackupNotes" : 412 }
EOF
cat > "$work/home-backups-stopped/settings.json" <<EOF
{ "look" : "light", "autoBackup" : true, "backupFolder" : "/Volumes/Backup disk/My Notes backups",
  "lastAutoBackup" : $(at -v-12d -v9H -v12M -v0S), "lastBackupNotes" : 412, "backupTroubleSince" : $(at -v-11d -v9H -v15M -v0S),
  "backupTrouble" : "The folder for backups, “/Volumes/Backup disk/My Notes backups”, is on the disk “Backup disk”, which is not plugged in. Plug the disk in, or choose another folder for backups." }
EOF
take backupsgood home-backups-good MYNOTES_SETTINGS=backups
crop "$(shot backupsgood Settings)" "$out/backups-checked.png" 32 368 580 40
take backupsstopped home-backups-stopped MYNOTES_SETTINGS=backups
crop "$(shot backupsstopped Settings)" "$out/backups-stopped.png" 32 368 580 108

echo "A note that could not be saved"
take unsaved home MYNOTES_UNSAVED=1 MYNOTES_WINDOW=900x560
crop "$(shot unsaved "$main")" "$out/not-saved.png" 262 150 638 86

echo "The Page view and a dark theme (each on a home of its own: the choice is remembered)"
take page home-page MYNOTES_PAGE=1 MYNOTES_WINDOW=1160x700
crop "$(shot page "$main")" "$out/page-view.png" 0 0 1160 520
take dark home-dark MYNOTES_THEME=midnight MYNOTES_WINDOW=1160x700
crop "$(shot dark "$main")" "$out/dark-theme.png" 0 0 1160 520

echo "A notes folder that is not where it was (settings that name a folder which is not there; nothing is made)"
mkdir -p "$work/home-missing"
cat > "$work/home-missing/settings.json" <<'EOF'
{ "notesFolder" : "/Volumes/Work disk/My Notes", "knownNotesFolder" : "/Volumes/Work disk/My Notes", "look" : "light" }
EOF
take missing home-missing MYNOTES_WINDOW=900x520
crop "$(shot missing "$main")" "$out/missing-folder.png" 130 165 640 225

rm -rf "$work"
echo "Done: the pictures are in Help/pictures. Look at each one before committing (git diff --stat shows which changed)."
