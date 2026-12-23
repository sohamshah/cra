#!/bin/bash
# scripts/memex.sh adopt on made-up profiles: everything comes over, Memex's own files stay, an open profile is refused.
set -euo pipefail
cd "$(dirname "$0")/.."
DIR="$(mktemp -d "${TMPDIR:-/tmp}/memex-adopt.XXXXXX")"
trap 'rm -rf "$DIR"' EXIT
export MEMEX_SUPPORT_DIR="$DIR/With Space"
CRA="$MEMEX_SUPPORT_DIR/Cra" MEMEX="$MEMEX_SUPPORT_DIR/Memex"
fail() { echo "FAIL $1" >&2; exit 1; }
adopt() { scripts/memex.sh adopt > "$DIR/out" 2>&1; }

adopt && fail "copied without a Cra profile"
mkdir -p "$CRA/Chromium/Default" "$CRA/Perf" "$MEMEX"
echo tabs > "$CRA/sidebar.json"; echo cookies > "$CRA/Chromium/Default/Cookies"; echo old > "$CRA/settings.json"; echo "[]" > "$CRA/history.json"; echo "{}" > "$MEMEX/memex-rules.json"
ln -s "host-$$" "$CRA/Chromium/SingletonLock"
adopt && fail "copied a profile that is open"
[ ! -e "$MEMEX/sidebar.json" ] || fail "an open profile left a sidebar behind"
rm "$CRA/Chromium/SingletonLock"; ln -s "host-999999" "$CRA/Chromium/SingletonLock"
adopt || { cat "$DIR/out"; fail "a profile left by a crash wasn't copied"; }
[ "$(cat "$MEMEX/sidebar.json")$(cat "$MEMEX/Chromium/Default/Cookies")$(cat "$MEMEX/memex-rules.json")" = "tabscookies{}" ] || fail "something is missing"
[ ! -L "$MEMEX/Chromium/SingletonLock" ] && [ ! -e "$MEMEX/Perf" ] || fail "the lock or the recordings came along"
[ -L "$CRA/Chromium/SingletonLock" ] && [ "$(cat "$CRA/settings.json")" = old ] || fail "Cra's own profile changed"
echo changed > "$MEMEX/sidebar.json"
adopt && fail "copied over a profile"
[ "$(cat "$MEMEX/sidebar.json")" = changed ] || fail "overwrote Memex's sidebar"

# An account that may not write to the shared folder gets an app folder of its own.
mkdir "$DIR/apps"
[ "$(MEMEX_SHARED_APPS="$DIR/apps" scripts/memex.sh where)" = "$DIR/apps/Memex.app" ] || fail "a folder it may write to wasn't used"
chmod 555 "$DIR/apps"
[ "$(HOME="$DIR/home" MEMEX_SHARED_APPS="$DIR/apps" scripts/memex.sh where)" = "$DIR/home/Applications/Memex.app" ] || fail "no way round a folder it may not write to"
echo "memex adopt: passed"
