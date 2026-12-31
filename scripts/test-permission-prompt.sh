#!/bin/bash
# The permission prompt's buttons (PermissionPromptView, PermissionPopover's card) under mouse events and accessibility presses.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-permission-prompt.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
  "${CRACORE[@]}" "${LOOK[@]}" Sources/Cra/App/L10nText.swift Sources/Cra/UI/BrandMark.swift \
  Sources/Cra/UI/Windows/DialogComponents.swift Sources/Cra/UI/Windows/DialogClick.swift \
  Sources/Cra/UI/Windows/PermissionPromptView.swift Sources/Cra/UI/Windows/PermissionPopover.swift \
  Tests/PermissionPromptClickTests.swift -o "$TEST_DIR/permission-prompt-tests"
"$TEST_DIR/permission-prompt-tests"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/permission-prompt-tests" "$CRA_TEST_KEEP/"
