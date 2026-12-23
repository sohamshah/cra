# Sourced by scripts/build.sh and scripts/test-sdk-version.sh: SWIFT_SDK_ARGS, the `swift build` arguments that give
# the link step the macOS SDK as -isysroot. Xcode 27.2's Swift driver passes the SDK to clang as --sysroot, and clang
# reads the SDK's version only from -isysroot (or SDKROOT, which Swift Build doesn't pass on), so ld recorded the
# deployment target (14.0) as the SDK and AppKit gave Cra macOS 14's windows: 0.1.59's flat, small traffic lights on
# macOS 26 (GitHub #876). scripts/check-sdk-version.sh catches a binary that still says otherwise.
MACOS_SDK="$(xcrun --sdk macosx --show-sdk-path)"
SWIFT_SDK_ARGS=(-Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$MACOS_SDK")
# CRA_SDK_MACOS27 compiles in what needs the macOS 27 SDK's symbols (`#if CRA_SDK_MACOS27`), so an older Xcode still builds.
if [ "$(xcrun --sdk macosx --show-sdk-version | cut -d. -f1)" -ge 27 ]; then SWIFT_SDK_ARGS+=(-Xswiftc -DCRA_SDK_MACOS27); fi
