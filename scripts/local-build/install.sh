#!/bin/bash
# Sets up search-update (next to this script) on this Mac: its settings, a
# copy of it that doesn't move when the repo does, and a daily schedule.
#
#   scripts/local-build/install.sh                 side by side, as "Search (J)"
#   scripts/local-build/install.sh --mode replace  installed as Search.app
#   scripts/local-build/install.sh --branch my-features --name "Search (J)" --at 12:30
#   scripts/local-build/install.sh --no-schedule   no daily run, manual only
#   scripts/local-build/install.sh --uninstall     schedule and settings go;
#                                                  the installed app stays
#
# Run it again to change a setting; it keeps the ones you don't name. Then
# run the first update by hand: search-update
set -euo pipefail

HOME_DIR="$HOME/Library/Application Support/SearchBuilder"
CONFIG="$HOME_DIR/config"
LABEL="com.local.search-updater"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
BIN="$HOME/.local/bin/search-update"
HERE="$(cd "$(dirname "$0")" && pwd)"

MODE="side"; APP_NAME="Search (J)"; BRANCH="main"; AT="12:30"; SCHEDULE=1
ORIGIN="https://github.com/JanFicko/Search.git"
UPSTREAM="https://github.com/driceroland/Search.git"
MERGE_UPSTREAM=1
# shellcheck disable=SC1090
[ -f "$CONFIG" ] && . "$CONFIG"
[ -f "$HOME_DIR/schedule" ] && AT="$(cat "$HOME_DIR/schedule")"

while [ $# -gt 0 ]; do
  case "$1" in
    --mode) MODE="$2"; shift ;;
    --name) APP_NAME="$2"; shift ;;
    --branch) BRANCH="$2"; shift ;;
    --origin) ORIGIN="$2"; shift ;;
    --no-upstream) MERGE_UPSTREAM=0 ;;
    --upstream) MERGE_UPSTREAM=1 ;;
    --at) AT="$2"; shift ;;
    --no-schedule) SCHEDULE=0 ;;
    --uninstall)
      launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
      rm -f "$AGENT" "$BIN"
      rm -rf "$HOME_DIR"
      echo "removed the schedule, settings and build clone; the installed app is still in /Applications"
      exit 0 ;;
    *) echo "unknown option $1 (see the top of $0)" >&2; exit 1 ;;
  esac
  shift
done

case "$MODE" in side|replace) ;; *) echo "--mode is side or replace" >&2; exit 1 ;; esac
[[ "$AT" =~ ^([0-9]{1,2}):([0-9]{2})$ ]] || { echo "--at is HH:MM" >&2; exit 1; }
HOUR=$((10#${BASH_REMATCH[1]})); MINUTE=$((10#${BASH_REMATCH[2]}))
case "$APP_NAME" in ""|*/*|*\"*|*\$*|*\`*) echo "--name can't be empty or have / \" \$ or \` in it" >&2; exit 1 ;; esac

mkdir -p "$HOME_DIR" "$(dirname "$BIN")" "$HOME/Library/LaunchAgents"
cat > "$CONFIG" <<EOF
# search-update settings. Edit here, or run install.sh again with options.
ORIGIN="$ORIGIN"
BRANCH="$BRANCH"
UPSTREAM="$UPSTREAM"
MERGE_UPSTREAM=$MERGE_UPSTREAM
MODE="$MODE"
APP_NAME="$APP_NAME"
EOF
echo "$AT" > "$HOME_DIR/schedule"
install -m 755 "$HERE/search-update.sh" "$BIN"
echo "settings: $CONFIG"
echo "command:  $BIN"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$AGENT"
if [ "$SCHEDULE" = 1 ]; then
  # A calendar interval missed while the Mac slept runs when it wakes.
  cat > "$AGENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$BIN</string></array>
  <key>StartCalendarInterval</key>
  <dict><key>Hour</key><integer>$HOUR</integer><key>Minute</key><integer>$MINUTE</integer></dict>
  <key>ProcessType</key><string>Background</string>
  <key>LowPriorityIO</key><true/>
  <key>StandardOutPath</key><string>/dev/null</string>
  <key>StandardErrorPath</key><string>$HOME_DIR/launchd.err</string>
</dict>
</plist>
EOF
  launchctl bootstrap "gui/$(id -u)" "$AGENT"
  printf 'schedule: daily at %02d:%02d (%s)\n' "$HOUR" "$MINUTE" "$AGENT"
else
  echo "schedule: none, run search-update when you want a new build"
fi
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "note: add ~/.local/bin to PATH to type search-update, or run $BIN" ;; esac
