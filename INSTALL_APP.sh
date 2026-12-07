#!/usr/bin/env bash
#
# INSTALL_APP.sh — check the tools, run the tests, build "My Notes.app" and put it in /Applications.
#
# Usage:  ./INSTALL_APP.sh [options…]
#
#   (no options)     Test, build, install to /Applications (asks before replacing an app that is there)
#   -c, --check      Only check that this Mac has what is needed; change nothing
#   -t, --to DIR     Install somewhere else (for example ~/Applications)
#   -y, --yes        Do not ask before replacing the app that is there
#   -s, --skip-tests Build and install without running the tests
#   -h, --help       This help.
#
# The app that was there before is not deleted: it is moved to your Trash.
# Your notes and settings are not touched — notes live in the notes folder named in Settings › General
# (to begin with: "My Notes" in your home folder), settings in ~/Library/Application Support/My Notes.
#
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; cd "$HERE"
info() { echo "==> $*"; }; ok() { echo "OK  $*"; }; err() { echo "ERROR $*" >&2; }
usage() { awk 'NR>=3 { if (/^#/) { sub(/^# ?/, ""); print } else { exit } }' "${BASH_SOURCE[0]}"; }
DEST="/Applications"; CHECK=0; YES=0; TESTS=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    -c|--check) CHECK=1 ;;
    -t|--to) [[ $# -ge 2 ]] || { err "--to needs a folder"; exit 2; }; DEST="$2"; shift ;;
    -y|--yes) YES=1 ;;
    -s|--skip-tests) TESTS=0 ;;
    -h|--help) usage; exit 0 ;;
    *) err "Unknown option: $1"; echo; usage; exit 2 ;;
  esac; shift
done

missing=0
if command -v swift >/dev/null 2>&1; then ok "Swift: $(swift --version 2>&1 | head -n 1)"; else err "Swift is missing (install Xcode from the App Store, or run: xcode-select --install)."; missing=1; fi
for tool in codesign ditto zip unzip; do
  if command -v "$tool" >/dev/null 2>&1; then ok "$tool"; else err "$tool is missing (it comes with macOS; backups need zip, unzip and ditto)."; missing=1; fi
done
sw="$(sw_vers -productVersion 2>/dev/null || echo 0)"
if [[ "${sw%%.*}" -ge 14 ]]; then ok "macOS $sw"; else err "macOS 14 or newer is needed (this Mac has $sw)."; missing=1; fi
[[ $missing -eq 0 ]] || exit 1
[[ $CHECK -eq 0 ]] || { ok "This Mac has everything the app needs."; exit 0; }

if [[ $TESTS -eq 1 ]]; then ./BUILD_APP.sh --test; else ./BUILD_APP.sh; fi
APP="$HERE/build/My Notes.app"
[[ -d "$APP" ]] || { err "The build did not leave an app in build/."; exit 1; }

DEST="${DEST/#\~/$HOME}"
mkdir -p "$DEST"
TARGET="$DEST/My Notes.app"
if [[ -e "$TARGET" ]]; then
  if [[ $YES -eq 0 ]]; then
    read -r -p "My Notes is already in $DEST. Replace it? (the old one goes to the Trash) [y/N] " answer
    [[ "$answer" == "y" || "$answer" == "Y" ]] || { info "Left as it was. The new build is in $APP"; exit 0; }
  fi
  if pgrep -f "$TARGET/Contents/MacOS/My Notes" >/dev/null 2>&1; then err "My Notes is running. Quit it and run this again."; exit 1; fi
  mv "$TARGET" "$HOME/.Trash/My Notes $(date +%Y%m%d-%H%M%S).app"
fi
ditto "$APP" "$TARGET"
ok "Installed $TARGET"
echo "    Your notes are in the folder named in Settings › General (to begin with: $HOME/My Notes)."
echo "    Settings are in: $HOME/Library/Application Support/My Notes"
echo "    Open it from Launchpad, Spotlight, or:  open \"$TARGET\""
