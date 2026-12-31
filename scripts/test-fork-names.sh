#!/bin/bash
# Blas goes by its own name (docs/blas.md, "The name"): no text in the code says Cra without a reason, and what CraCore gives
# the menus, the files and the agents says Blas while the look is on. With a built app it reads that one's plists too.
#   scripts/test-fork-names.sh [App.app]
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/fork-names.py ${1:+"$1"}
# The test hooks (CraCore TestHooks) stay out of the everyday profile, which is the fork's folder here: a merge that drops it
# from the list would let any local program drive the installed app.
grep -A4 'static var everydayFolders' Sources/Cra/Services/Persistence.swift | grep -q 'ForkIdentity.dataFolder' \
  || { echo "AppPaths.everydayFolders no longer names the fork's data folder" >&2; exit 1; }
CRA_BLAS_LOOK=1 swift test --package-path Packages/CraCore --filter 'ForkNames'
