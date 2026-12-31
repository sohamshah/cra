#!/bin/bash
# Downloads the pinned engine (Chrome's framework with Cra's layer and patches, built by
# scripts/build-chromium.sh and published by scripts/publish-engine.sh) into vendor/engine
# (ENGINE_DIR overrides; scripts/build.sh puts the other CPU's in vendor/engine-<arch>). Safe to re-run;
# skips what is already there. docs/chromium-engine.md says what the engine is.
set -euo pipefail
cd "$(dirname "$0")/.."

RELEASE_BY_HAND="${ENGINE_VERSION:-}${ENGINE_RELEASE:-}"
ENGINE_VERSION="${ENGINE_VERSION:-159.0.8154.113}"
# Bump the suffix when the build changes but the Chrome version does not.
ENGINE_RELEASE="${ENGINE_RELEASE:-engine-${ENGINE_VERSION}-44}"
# The SHA-256 of each file of that release, which scripts/publish-engine.sh writes here: a file changed on GitHub
# afterwards isn't used. Another release or address (ENGINE_RELEASE, ENGINE_URL) has none here.
PINNED_RELEASE="engine-159.0.8154.113-44"
SHA256_arm64="382a4ba86b17068b19f2ab26bf5ad5b3924c156a65f848dec237a036eb3878e6"
SHA256_x64="119246b9b3a774e5b2fe3dfade8e45724c077c653cc9f5330529aed43ed966b3"
CPU="${ENGINE_CPU:-$([ "$(uname -m)" = arm64 ] && echo arm64 || echo x64)}"
DIR="${ENGINE_DIR:-vendor/engine}"
URL="${ENGINE_URL:-https://github.com/crabrowser/cra/releases/download/${ENGINE_RELEASE}/cra_framework_${CPU}.tar.xz}"

SHA256=""
if [ -z "${ENGINE_URL:-}" ]; then
  if [ "$ENGINE_RELEASE" = "$PINNED_RELEASE" ]; then
    pinned="SHA256_$CPU"
    SHA256="${!pinned}"
  fi
  # A new release goes in with its fingerprints, or not at all; only a name given by hand does without.
  if [ -z "$SHA256" ] && [ -z "$RELEASE_BY_HAND" ]; then
    echo "scripts/fetch-engine.sh has no SHA-256 for $ENGINE_RELEASE ($CPU); scripts/publish-engine.sh writes it" >&2
    exit 1
  fi
fi

if [ -d "$DIR/Cra Framework.framework" ] && [ "$(cat "$DIR/.cra-source" 2>/dev/null)" = "$URL" ]; then
  exit 0
fi
echo "Downloading the engine ${ENGINE_RELEASE} (${CPU})..."
rm -rf "$DIR-download"
mkdir -p "$DIR-download"
python3 scripts/download-release.py "$URL" "$DIR-download/engine.tar.xz" $SHA256
tar -xJf "$DIR-download/engine.tar.xz" -C "$DIR-download"
[ -d "$DIR-download/Cra Framework.framework" ] || { echo "No Cra Framework.framework in $URL" >&2; exit 1; }
rm -rf "$DIR"
mkdir -p "$DIR"
mv "$DIR-download/Cra Framework.framework" "$DIR/"
rm -rf "$DIR-download"
echo "$URL" > "$DIR/.cra-source"
