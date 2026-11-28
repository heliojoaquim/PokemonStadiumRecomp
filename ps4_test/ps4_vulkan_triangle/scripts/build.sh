#!/usr/bin/env bash
# ==============================================================================
# Pokémon Stadium Recomp — Fase 5.3C: Vulkan Triangle Build & Package Script
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd -P)"
SRC_DIR="$SCRIPT_DIR/.."

PS4_SDK_BUNDLE="${PS4_SDK_BUNDLE:-/tmp/ps4-vulkan-triangle-20261127/orbis-sdk-v1}"
BUILD_DIR="${BUILD_DIR:-/tmp/ps4-vulkan-triangle-20261127/build}"
PKG_DIR="${PKG_DIR:-/tmp/ps4-vulkan-triangle-20261127/pkg}"

EXPECTED_BUNDLE_TXT_SHA256="b86155980a3f47d48f2dec7b55559afc41dcb6039020358ec001f5a0b6ec5639"

say() { echo -e "\n\033[1;34m[build.sh]\033[0m $*"; }
die() { echo -e "\n\033[1;31m[ERROR]\033[0m $*" >&2; exit 1; }

say "1. Validating SDK bundle..."
[[ -d "$PS4_SDK_BUNDLE" ]] || die "SDK bundle directory not found at: $PS4_SDK_BUNDLE"
[[ -f "$PS4_SDK_BUNDLE/BUNDLE.txt" ]] || die "BUNDLE.txt missing from $PS4_SDK_BUNDLE"

ACTUAL_BUNDLE_HASH=$(sha256sum "$PS4_SDK_BUNDLE/BUNDLE.txt" | awk '{print $1}')
if [[ "$ACTUAL_BUNDLE_HASH" != "$EXPECTED_BUNDLE_TXT_SHA256" ]]; then
    die "BUNDLE.txt hash mismatch! Expected: $EXPECTED_BUNDLE_TXT_SHA256, got: $ACTUAL_BUNDLE_HASH"
fi
say "SDK bundle validated: $PS4_SDK_BUNDLE (BUNDLE.txt SHA-256: $ACTUAL_BUNDLE_HASH)"

say "2. Setting up environment and tool paths..."
export PATH="/usr/lib/llvm-18/bin:/tmp/ps4-vulkan-triangle-20261127/tools/glslang/bin:$PATH"
export ORBIS_MESA_SRC="$PS4_SDK_BUNDLE/mesa"
export ORBIS_KIT_DIR="$PS4_SDK_BUNDLE/orbis-compat"
export OO_PS4_TOOLCHAIN="$PS4_SDK_BUNDLE/sdk"

command -v clang >/dev/null || die "clang not found on PATH (/usr/lib/llvm-18/bin)"
command -v ninja >/dev/null || die "ninja not found"

say "3. Configuring CMake with Ninja..."
mkdir -p "$BUILD_DIR"
cmake -S "$SRC_DIR" -B "$BUILD_DIR" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$PS4_SDK_BUNDLE/toolchain/orbis-sdk.cmake" \
    -DORBIS_KIT_DIR="$ORBIS_KIT_DIR" \
    -DORBIS_MESA_SRC="$ORBIS_MESA_SRC"

say "4. Compiling Vulkan triangle ELF and generating signed SELF (eboot.bin)..."
cmake --build "$BUILD_DIR" -v

[[ -f "$BUILD_DIR/triangle" ]] || die "ELF binary not created: $BUILD_DIR/triangle"
[[ -f "$BUILD_DIR/eboot.bin" ]] || die "SELF binary not created: $BUILD_DIR/eboot.bin"

say "5. Packaging into PS4 .pkg format using bundle packaging pipeline..."
TITLE_ID="BREW00083"
TITLE_NAME="PS4 Vulkan Triangle Smoke Test"
mkdir -p "$PKG_DIR"

# Generate 512x512 icon0.png
ICON_FILE="$BUILD_DIR/icon0.png"
if [[ -f "$PROJECT_ROOT/ps4_test/make_icon.py" ]]; then
    python3 "$PROJECT_ROOT/ps4_test/make_icon.py" "$ICON_FILE"
fi

# Invoke official bundle make-pkg.sh
MAKE_PKG_SCRIPT="$PS4_SDK_BUNDLE/orbis-compat/scripts/ps4/make-pkg.sh"
[[ -x "$MAKE_PKG_SCRIPT" ]] || die "make-pkg.sh not found at: $MAKE_PKG_SCRIPT"

"$MAKE_PKG_SCRIPT" \
    --eboot "$BUILD_DIR/eboot.bin" \
    --out-dir "$PKG_DIR" \
    --title-id "$TITLE_ID" \
    --title "$TITLE_NAME" \
    --icon "$ICON_FILE" \
    --sdk "$PS4_SDK_BUNDLE/sdk"

FINAL_PKG=$(find "$PKG_DIR" -maxdepth 1 -name "IV0000-${TITLE_ID}_00-*.pkg" | head -n 1)
[[ -n "$FINAL_PKG" && -f "$FINAL_PKG" ]] || die "PKG file not found in: $PKG_DIR"

say "6. Validating PKG structure with PkgTool.Core..."
export DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1
OPENSSL11_LIB="${HOME}/.cache/orbis-ports/openssl11/lib"
if [[ -d "$OPENSSL11_LIB" ]]; then
    export LD_LIBRARY_PATH="$OPENSSL11_LIB${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi

PKGTOOL="$PS4_SDK_BUNDLE/sdk/bin/linux/PkgTool.Core"
"$PKGTOOL" pkg_validate --verbose "$FINAL_PKG"

say "================================================================"
say "  Build and Packaging Completed Successfully!                   "
say "================================================================"
echo "ELF artifact:   $BUILD_DIR/triangle"
echo "SELF artifact:  $BUILD_DIR/eboot.bin"
echo "PKG artifact:   $FINAL_PKG"
echo ""
echo "Hashes (SHA-256):"
sha256sum "$BUILD_DIR/triangle" "$BUILD_DIR/eboot.bin" "$FINAL_PKG"
say "Done."
