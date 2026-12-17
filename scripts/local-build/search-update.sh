#!/bin/bash
# Keeps a self-built Search installed and current on this Mac.
#
#   search-update           fetch, rebuild if anything changed, install
#   search-update --force   rebuild and install even if nothing changed
#   search-update --status  what is installed, and from which commit
#
# It works in its own clone (WORKDIR below), never in the checkout you edit,
# so a scheduled run can't touch work in progress. Each run:
#
#   1. fetches BRANCH from ORIGIN (your fork, where your own changes go),
#   2. merges UPSTREAM_BRANCH from UPSTREAM on top of it, locally only and
#      never pushed, so you get upstream's new work along with yours. If that
#      merge conflicts, it builds your branch alone and says so,
#   3. builds with ./build.sh if the result differs from the last build,
#   4. swaps the app into INSTALL_DIR. A running copy keeps running and the
#      new build is what opens next time, as with Search's own updater.
#
# Settings live in $CONFIG (written by install.sh), as plain KEY=value lines.
set -euo pipefail

HOME_DIR="$HOME/Library/Application Support/SearchBuilder"
CONFIG="$HOME_DIR/config"
LOG="$HOME_DIR/update.log"

# Defaults, overridden by $CONFIG.
ORIGIN="https://github.com/JanFicko/Search.git"
BRANCH="main"
UPSTREAM="https://github.com/driceroland/Search.git"
UPSTREAM_BRANCH="main"
MERGE_UPSTREAM=1
# side: a dev build on the yellow icon, named APP_NAME, next to the official
#       Search. replace: a plain build installed as Search.app.
MODE="side"
APP_NAME="Search (J)"
INSTALL_DIR="/Applications"
WORKDIR="$HOME_DIR/repo"
NOTIFY=1
# shellcheck disable=SC1090
[ -f "$CONFIG" ] && . "$CONFIG"

export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin:$PATH"

case "$MODE" in
  side) ;;
  replace) APP_NAME="Search" ;;
  *) echo "MODE is side or replace, not “$MODE”" >&2; exit 1 ;;
esac
TARGET="$INSTALL_DIR/$APP_NAME.app"
STAMP="$HOME_DIR/built-commit"

say() { printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
notify() {
  [ "$NOTIFY" = 1 ] || return 0
  /usr/bin/osascript -e "display notification \"$1\" with title \"Search updater\"" >/dev/null 2>&1 || true
}

if [ "${1:-}" = "--status" ]; then
  if [ -d "$TARGET" ]; then
    echo "installed: $TARGET"
    echo "version:   $(defaults read "$TARGET/Contents/Info.plist" CFBundleShortVersionString) (build $(defaults read "$TARGET/Contents/Info.plist" CFBundleVersion))"
  else
    echo "not installed at $TARGET"
  fi
  [ -f "$STAMP" ] && echo "built from: $(cat "$STAMP")"
  echo "log: $LOG"
  exit 0
fi

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

mkdir -p "$HOME_DIR"
# Everything below also goes to the log, for scheduled runs nobody watches.
exec > >(tee -a "$LOG") 2>&1

# One run at a time: a manual run during a scheduled one waits its turn.
LOCK="$HOME_DIR/.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  say "another update is running ($LOCK); skipping"
  exit 0
fi
trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT

say "update: $BRANCH of $ORIGIN, mode $MODE → $TARGET"

if [ ! -d "$WORKDIR/.git" ]; then
  say "cloning into $WORKDIR"
  git clone --quiet "$ORIGIN" "$WORKDIR"
fi
cd "$WORKDIR"
git remote set-url origin "$ORIGIN"
git remote remove upstream 2>/dev/null || true
git remote add upstream "$UPSTREAM"

git fetch --quiet origin "$BRANCH"
# The build clone holds nothing of its own: it is always exactly the branch,
# plus upstream merged below.
git checkout --quiet -B build FETCH_HEAD
git reset --quiet --hard FETCH_HEAD
git clean -fdq -e .build -e build
SOURCE="origin/$BRANCH $(git rev-parse --short HEAD)"

if [ "$MERGE_UPSTREAM" = 1 ]; then
  git fetch --quiet upstream "$UPSTREAM_BRANCH"
  UP="$(git rev-parse --short FETCH_HEAD)"
  if git merge-base --is-ancestor FETCH_HEAD HEAD; then
    SOURCE="$SOURCE (already has upstream $UP)"
  elif git -c user.name="Search updater" -c user.email="updater@localhost" \
      merge --quiet --no-edit FETCH_HEAD >/dev/null 2>&1; then
    SOURCE="$SOURCE + upstream $UP"
  else
    git merge --abort 2>/dev/null || true
    git reset --quiet --hard HEAD
    say "upstream $UP doesn't merge cleanly into $BRANCH: building $BRANCH alone"
    notify "Upstream changes conflict with $BRANCH; built your branch without them."
    SOURCE="$SOURCE (upstream $UP conflicts, left out)"
  fi
fi

# The tree being built, not the commit: a merge commit made on another run
# has a new hash for the same files.
TREE="$(git rev-parse HEAD^{tree})"
if [ "$FORCE" = 0 ] && [ -d "$TARGET" ] && [ -f "$STAMP" ] && grep -q "$TREE" "$STAMP"; then
  say "nothing new ($SOURCE); installed build is current"
  exit 0
fi

say "building $SOURCE"
if [ "$MODE" = side ]; then
  SEARCH_DEV=1 SEARCH_FEATURE=local nice -n 10 ./build.sh release
else
  nice -n 10 ./build.sh release
fi

BUILT="$WORKDIR/build/Search.app"
[ -d "$BUILT" ] || { say "build finished without $BUILT"; notify "Build failed, see update.log"; exit 1; }

# build.sh names a dev build Search-<feature>, letters and dashes only; the
# name people see here is APP_NAME, as the localised name build.sh writes,
# and as the folder. Re-signed ad hoc, as build.sh signed it, since the
# strings file is part of the signature.
if [ "$MODE" = side ]; then
  printf '"CFBundleDisplayName" = "%s";\n"CFBundleName" = "%s";\n' "$APP_NAME" "$APP_NAME" \
    > "$BUILT/Contents/Resources/en.lproj/InfoPlist.strings"
  codesign --force --deep --sign - "$BUILT"
fi

# Swap, not overwrite: copy next to the target, then two renames. A copy that
# fails half way leaves the installed app untouched.
NEW="$INSTALL_DIR/.$APP_NAME.app.new"
OLD="$INSTALL_DIR/.$APP_NAME.app.old"
rm -rf "$NEW" "$OLD"
ditto "$BUILT" "$NEW"
[ -d "$TARGET" ] && mv "$TARGET" "$OLD"
mv "$NEW" "$TARGET"
rm -rf "$OLD"
# So Spotlight, Launchpad and "Open With" see the new copy at once.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET" >/dev/null 2>&1 || true

printf '%s %s\n' "$TREE" "$SOURCE" > "$STAMP"
VERSION="$(defaults read "$TARGET/Contents/Info.plist" CFBundleShortVersionString)"
say "installed $APP_NAME $VERSION from $SOURCE"
if ps -axo command= | grep -qF "$TARGET/Contents/MacOS/"; then
  notify "$APP_NAME $VERSION is installed. Quit and reopen it to use the new build."
else
  notify "$APP_NAME $VERSION is installed."
fi
