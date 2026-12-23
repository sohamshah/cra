#!/bin/bash
# Memex, this fork as an app of its own: its name, icon, bundle id and data folder, beside an installed Cra.
#   scripts/memex.sh                build it into build/Memex/Memex.app
#   scripts/memex.sh install [dir]  build it, then copy it to /Applications (or dir) and tell macOS of it. An account that
#                                   may not write there gets it in ~/Applications, where macOS finds apps just as well.
#   scripts/memex.sh adopt          copy Cra's profile (tabs, history, sign-ins, extensions) into Memex's data folder
#   scripts/memex.sh start          adopt if there is a Cra profile and Memex has none, install if needed, and open it
#   scripts/memex.sh where          print where it is installed
#   scripts/memex.sh sync           merge upstream's changes, which bring Chromium's security fixes, then build
# Signed ad hoc unless a code signing certificate is named, once: git config memex.signIdentity "<its name>". One made in
# Keychain Access will do. Saved sign-ins and passwords are then encrypted with a secret in the Keychain, and macOS keeps
# what the app was allowed from one build to the next.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=Memex
BUNDLE_ID=com.sohamshah.memex  # ForkIdentity.bundleID
SUPPORT="${MEMEX_SUPPORT_DIR:-$HOME/Library/Application Support}"
CRA_DATA="$SUPPORT/Cra"
DATA="$SUPPORT/$NAME"          # ForkIdentity.dataFolder
BUILT="$PWD/build/$NAME/$NAME.app"
MEMEX_CLI="$BUILT/Contents/MacOS/memex"
SHARED_APPS="${MEMEX_SHARED_APPS:-/Applications}"
if [ -w "$SHARED_APPS" ]; then APPS="$SHARED_APPS"; else APPS="$HOME/Applications"; fi

# The process that has a data folder's profile open: Chromium's lock is a link to <host>-<pid>.
holder() {
  local pid
  pid="$(readlink "$1/Chromium/SingletonLock" 2>/dev/null | sed 's/.*-//')" || true
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then echo "$pid"; fi
}

build() {
  local identity
  identity="$(git config --get memex.signIdentity || true)"
  CRA_APP_NAME="$NAME" CRA_BUNDLE_ID="$BUNDLE_ID" CRA_APP_ICON=resources/Memex.icon \
    CRA_VERSION="${CRA_VERSION:-0.1.0}" CRA_SIGN_IDENTITY="${identity:--}" CRA_SIGN_LOCAL="$([ -n "$identity" ] && echo 1 || echo 0)" \
    scripts/build.sh release
}

install_app() {
  local dir="${1:-$APPS}"
  [ -z "$(holder "$DATA")" ] || { echo "$NAME is open. Quit it first." >&2; exit 1; }
  scripts/install-app.sh "$BUILT" "$dir"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$dir/$NAME.app"
  echo "Installed $dir/$NAME.app"
}

adopt() {
  [ -d "$CRA_DATA" ] || { echo "No Cra profile in $CRA_DATA" >&2; exit 1; }
  [ ! -e "$DATA/sidebar.json" ] || { echo "$NAME already has a profile in $DATA; nothing was copied." >&2; exit 1; }
  # A profile in use is written to all the time: a copy of it could be half of one state and half of the next.
  [ -z "$(holder "$CRA_DATA")" ] || { echo "Cra is open. Quit it (⌘Q), then run this again." >&2; exit 1; }
  [ -z "$(holder "$DATA")" ] || { echo "$NAME is open. Quit it first." >&2; exit 1; }
  mkdir -p "$DATA"
  chmod 700 "$DATA"
  # sidebar.json last: it is what says that the whole profile is here.
  local item
  for item in "$CRA_DATA"/* "$CRA_DATA"/.[!.]*; do
    [ -e "$item" ] || continue
    case "$(basename "$item")" in sidebar.json|mcp.sock|Perf|.DS_Store) continue ;; esac
    if [ -e "$DATA/$(basename "$item")" ]; then echo "Kept $NAME's own $(basename "$item")"; continue; fi
    cp -cRp "$item" "$DATA/" 2>/dev/null || ditto "$item" "$DATA/$(basename "$item")"
  done
  rm -f "$DATA"/Chromium/Singleton*
  if [ -e "$CRA_DATA/sidebar.json" ]; then cp -p "$CRA_DATA/sidebar.json" "$DATA/sidebar.json"; fi
  echo "Copied Cra's profile to $DATA. Cra's own is as it was."
  if [ -x "$MEMEX_CLI" ] && [ -e "$DATA/history.json" ]; then
    "$MEMEX_CLI" import "$DATA/history.json" --data "$DATA"
    "$MEMEX_CLI" link --data "$DATA"
  fi
}

case "${1:-build}" in
  build) build ;;
  install) build; install_app "${2:-}" ;;
  adopt) adopt ;;
  start)
    if [ -z "$(holder "$DATA")" ]; then
      [ -d "$BUILT" ] || build
      if [ -d "$CRA_DATA" ] && [ ! -e "$DATA/sidebar.json" ]; then adopt; fi
      if [ ! -d "$APPS/$NAME.app" ] || [ "$BUILT/Contents/Info.plist" -nt "$APPS/$NAME.app/Contents/Info.plist" ]; then install_app; fi
    fi
    open -a "$APPS/$NAME.app" ;;
  sync)
    [ -z "$(git status --porcelain)" ] || { echo "Commit or stash your changes first." >&2; exit 1; }
    git fetch upstream
    git merge --no-edit upstream/main
    build ;;
  where) echo "$APPS/$NAME.app" ;;
  *) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac
