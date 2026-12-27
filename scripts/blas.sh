#!/bin/bash
# Blas, this fork as an app of its own: its name, icon, bundle id and data folder, beside an installed Cra.
#   scripts/blas.sh                build it into build/Blas/Blas.app
#   scripts/blas.sh install [dir]  build it, then copy it to /Applications (or dir) and tell macOS of it. An account that
#                                  may not write there gets it in ~/Applications, where macOS finds apps just as well.
#   scripts/blas.sh adopt          copy Memex's or Cra's profile (tabs, history, sign-ins, memory) into Blas's data folder
#   scripts/blas.sh start          adopt if there is an earlier profile and Blas has none, install if needed, and open it
#   scripts/blas.sh where          print where it is installed
#   scripts/blas.sh sync           merge Cra's newest release, which brings Chromium's security fixes, then build
# Signed ad hoc unless a code signing certificate is named, once: git config blas.signIdentity "<its name>". One made in
# Keychain Access will do. Saved sign-ins and passwords are then encrypted with a secret in the Keychain, and macOS keeps
# what the app was allowed from one build to the next.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=Blas
BUNDLE_ID=com.blaslabs.blas  # ForkIdentity.bundleID
SUPPORT="${BLAS_SUPPORT_DIR:-$HOME/Library/Application Support}"
DATA="$SUPPORT/$NAME"          # ForkIdentity.dataFolder
BUILT="$PWD/build/$NAME/$NAME.app"
BLAS_CLI="$BUILT/Contents/MacOS/blas"
SHARED_APPS="${BLAS_SHARED_APPS:-/Applications}"
if [ -w "$SHARED_APPS" ]; then APPS="$SHARED_APPS"; else APPS="$HOME/Applications"; fi

# The process that has a data folder's profile open: Chromium's lock is a link to <host>-<pid>.
holder() {
  local pid
  pid="$(readlink "$1/Chromium/SingletonLock" 2>/dev/null | sed 's/.*-//')" || true
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then echo "$pid"; fi
}

build() {
  local identity
  identity="$(git config --get blas.signIdentity || true)"
  CRA_APP_NAME="$NAME" CRA_BUNDLE_ID="$BUNDLE_ID" CRA_APP_ICON=resources/Blas.icon \
    CRA_APP_COLORS=resources/Blas.xcassets \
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

# Copies the profile of an earlier copy of this browser: Memex, which Blas was called first, or else Cra.
adopt() {
  local from="" old item name
  for old in Memex Cra; do
    if [ -e "$SUPPORT/$old/sidebar.json" ]; then from="$SUPPORT/$old"; break; fi
  done
  [ -n "$from" ] || { echo "No earlier profile in $SUPPORT" >&2; exit 1; }
  [ ! -e "$DATA/sidebar.json" ] || { echo "$NAME already has a profile in $DATA; nothing was copied." >&2; exit 1; }
  # A profile in use is written to all the time: a copy of it could be half of one state and half of the next.
  [ -z "$(holder "$from")" ] || { echo "$old is open. Quit it (⌘Q), then run this again." >&2; exit 1; }
  [ -z "$(holder "$DATA")" ] || { echo "$NAME is open. Quit it first." >&2; exit 1; }
  mkdir -p "$DATA"
  chmod 700 "$DATA"
  # sidebar.json last: it is what says that the whole profile is here.
  for item in "$from"/* "$from"/.[!.]*; do
    [ -e "$item" ] || continue
    name="$(basename "$item")"
    case "$name" in sidebar.json|mcp.sock|Perf|.DS_Store) continue ;; esac
    name="${name/#memex/blas}"
    name="${name/#Memex/$NAME}"
    if [ -e "$DATA/$name" ]; then echo "Kept $NAME's own $name"; continue; fi
    cp -cRp "$item" "$DATA/$name" 2>/dev/null || ditto "$item" "$DATA/$name"
  done
  rm -f "$DATA"/Chromium/Singleton*
  for item in "$DATA/$NAME Backups"/memex-*; do
    [ ! -e "$item" ] || mv -n "$item" "$(dirname "$item")/blas-${item##*/memex-}"
  done
  # Where Chromium keeps the parts it fetched (live captions).
  [ ! -e "$DATA/Chromium/Local State" ] || sed -i '' "s#/Application Support/$old/Chromium/#/Application Support/$NAME/Chromium/#g" "$DATA/Chromium/Local State"
  # Tabs left on the memory's own pages: their addresses have the new name too.
  sed -E 's#memex:(\\?/\\?/)#blas:\1#g' "$from/sidebar.json" > "$DATA/.sidebar.json.new"
  mv "$DATA/.sidebar.json.new" "$DATA/sidebar.json"
  echo "Copied $old's profile to $DATA. The one in $from is as it was."
  if [ "$old" = Cra ] && [ -x "$BLAS_CLI" ] && [ -e "$DATA/history.json" ]; then
    "$BLAS_CLI" import "$DATA/history.json" --data "$DATA"
    "$BLAS_CLI" link --data "$DATA"
  fi
}

case "${1:-build}" in
  build) build ;;
  install) build; install_app "${2:-}" ;;
  adopt) adopt ;;
  start)
    if [ -z "$(holder "$DATA")" ]; then
      [ -d "$BUILT" ] || build
      if [ ! -e "$DATA/sidebar.json" ] && { [ -e "$SUPPORT/Memex/sidebar.json" ] || [ -e "$SUPPORT/Cra/sidebar.json" ]; }; then adopt; fi
      if [ ! -d "$APPS/$NAME.app" ] || [ "$BUILT/Contents/Info.plist" -nt "$APPS/$NAME.app/Contents/Info.plist" ]; then install_app; fi
    fi
    open -a "$APPS/$NAME.app" ;;
  sync)
    [ -z "$(git status --porcelain)" ] || { echo "Commit or stash your changes first." >&2; exit 1; }
    # A release, not the newest code: Cra changes hundreds of times between two, and tests a release as a whole.
    release="$(git ls-remote --tags --refs upstream | sed -nE 's#.*refs/tags/(v[0-9]+(\.[0-9]+)+)$#\1#p' | sort -V | tail -1)"
    [ -n "$release" ] || { echo "No release found at $(git remote get-url upstream)." >&2; exit 1; }
    git fetch --no-tags upstream "refs/tags/$release:refs/tags/$release"
    if git merge-base --is-ancestor "$release" HEAD; then echo "Cra $release is in already."; else git merge --no-edit -m "Merge Cra ${release#v}" "$release"; fi
    build ;;
  where) echo "$APPS/$NAME.app" ;;
  *) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac
