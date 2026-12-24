#!/bin/bash
# scripts/blas.sh adopt on made-up profiles: everything comes over, Blas's own files stay, an open profile is refused.
set -euo pipefail
cd "$(dirname "$0")/.."
DIR="$(mktemp -d "${TMPDIR:-/tmp}/blas-adopt.XXXXXX")"
trap 'rm -rf "$DIR"' EXIT
export BLAS_SUPPORT_DIR="$DIR/With Space"
CRA="$BLAS_SUPPORT_DIR/Cra" BLAS="$BLAS_SUPPORT_DIR/Blas"
fail() { echo "FAIL $1" >&2; exit 1; }
adopt() { scripts/blas.sh adopt > "$DIR/out" 2>&1; }

adopt && fail "copied without a Cra profile"
mkdir -p "$CRA/Chromium/Default" "$CRA/Perf" "$BLAS"
echo tabs > "$CRA/sidebar.json"; echo cookies > "$CRA/Chromium/Default/Cookies"; echo old > "$CRA/settings.json"; echo "[]" > "$CRA/history.json"; echo "{}" > "$BLAS/blas-rules.json"
ln -s "host-$$" "$CRA/Chromium/SingletonLock"
adopt && fail "copied a profile that is open"
[ ! -e "$BLAS/sidebar.json" ] || fail "an open profile left a sidebar behind"
rm "$CRA/Chromium/SingletonLock"; ln -s "host-999999" "$CRA/Chromium/SingletonLock"
adopt || { cat "$DIR/out"; fail "a profile left by a crash wasn't copied"; }
[ "$(cat "$BLAS/sidebar.json")$(cat "$BLAS/Chromium/Default/Cookies")$(cat "$BLAS/blas-rules.json")" = "tabscookies{}" ] || fail "something is missing"
[ ! -L "$BLAS/Chromium/SingletonLock" ] && [ ! -e "$BLAS/Perf" ] || fail "the lock or the recordings came along"
[ -L "$CRA/Chromium/SingletonLock" ] && [ "$(cat "$CRA/settings.json")" = old ] || fail "Cra's own profile changed"
echo changed > "$BLAS/sidebar.json"
adopt && fail "copied over a profile"
[ "$(cat "$BLAS/sidebar.json")" = changed ] || fail "overwrote Blas's sidebar"

# Memex's profile, Blas's first name, comes before Cra's, with its memory and its own pages' addresses renamed.
rm -rf "$BLAS"
MEMEX="$BLAS_SUPPORT_DIR/Memex"
mkdir -p "$MEMEX/Memex Backups" "$MEMEX/Chromium"
printf '%s' '{"url":"memex:\/\/today","b":"memex://graph","c":"https:\/\/a.com\/memex:"}' > "$MEMEX/sidebar.json"
echo day > "$MEMEX/Memex Backups/memex-2026-12-23.sqlite"; echo '{"p":"/u/Application Support/Memex/Chromium/SODA"}' > "$MEMEX/Chromium/Local State"
echo graph > "$MEMEX/memex.sqlite"; echo rules > "$MEMEX/memex-rules.json"; echo new > "$MEMEX/settings.json"
adopt || { cat "$DIR/out"; fail "Memex's profile wasn't copied"; }
[ "$(cat "$BLAS/sidebar.json")" = '{"url":"blas:\/\/today","b":"blas://graph","c":"https:\/\/a.com\/memex:"}' ] || fail "the sidebar's addresses"
[ "$(cat "$BLAS/blas.sqlite")$(cat "$BLAS/blas-rules.json")$(cat "$BLAS/settings.json")" = "$(printf 'graph%srules%snew' '' '')" ] && [ "$(cat "$BLAS/Blas Backups/blas-2026-12-23.sqlite")" = day ] || fail "the memory"
[ "$(cat "$BLAS/Chromium/Local State")" = '{"p":"/u/Application Support/Blas/Chromium/SODA"}' ] || fail "Chromium's own paths"
[ "$(cat "$MEMEX/memex.sqlite")" = graph ] || fail "Memex's own profile changed"

# An account that may not write to the shared folder gets an app folder of its own.
mkdir "$DIR/apps"
[ "$(BLAS_SHARED_APPS="$DIR/apps" scripts/blas.sh where)" = "$DIR/apps/Blas.app" ] || fail "a folder it may write to wasn't used"
chmod 555 "$DIR/apps"
[ "$(HOME="$DIR/home" BLAS_SHARED_APPS="$DIR/apps" scripts/blas.sh where)" = "$DIR/home/Applications/Blas.app" ] || fail "no way round a folder it may not write to"
echo "blas adopt: passed"
