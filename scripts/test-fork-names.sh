#!/bin/bash
# Blas goes by its own name (docs/blas.md, "The name"): no text in the code says Cra without a reason, and what CraCore gives
# the menus, the files and the agents says Blas while the look is on. With a built app it reads that one's plists too.
#   scripts/test-fork-names.sh [App.app]
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/fork-names.py ${1:+"$1"}
CRA_BLAS_LOOK=1 swift test --package-path Packages/CraCore --filter 'ForkNames'
