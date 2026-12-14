#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.moon/bin:/opt/homebrew/bin:$PATH"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MOON_HOME="${MOON_HOME:-$HOME/.moon}"
OUT_DIR="$ROOT_DIR/ios/MoonCardsCore"
BUILD_DIR="$OUT_DIR/build"

# Default to iphonesimulator; pass SDK=iphoneos for device builds.
SDK="${SDK:-iphonesimulator}"
ARCH="${ARCH:-arm64}"
MIN_IOS="${MIN_IOS:-17.0}"

cd "$ROOT_DIR/core"
moon build --target native --release bridge

GENERATED_C="$ROOT_DIR/core/_build/native/release/build/bridge/bridge.c"
if [ ! -f "$GENERATED_C" ]; then
  echo "Expected generated C file not found: $GENERATED_C" >&2
  exit 1
fi

SDK_PATH="$(xcrun --sdk "$SDK" --show-sdk-path)"
CC="$(xcrun --sdk "$SDK" --find clang)"

if [ "$SDK" = "iphonesimulator" ]; then
  VERSION_FLAG="-mios-simulator-version-min=$MIN_IOS"
else
  VERSION_FLAG="-miphoneos-version-min=$MIN_IOS"
fi

mkdir -p "$BUILD_DIR"

COMMON_FLAGS=(
  -arch "$ARCH"
  -isysroot "$SDK_PATH"
  "$VERSION_FLAG"
  -O2
  -fwrapv
  -fno-strict-aliasing
  -Wno-unused-value
  -Wno-unused-parameter
  -I"$MOON_HOME/include"
  -I"$ROOT_DIR/native-bridge"
)

"$CC" "${COMMON_FLAGS[@]}" -c "$GENERATED_C" -o "$BUILD_DIR/bridge_mbt.o"
"$CC" "${COMMON_FLAGS[@]}" -c "$MOON_HOME/lib/runtime/runtime.c" -o "$BUILD_DIR/runtime.o"
"$CC" "${COMMON_FLAGS[@]}" -c "$MOON_HOME/lib/runtime/utf.c" -o "$BUILD_DIR/utf.o"
"$CC" "${COMMON_FLAGS[@]}" -c "$ROOT_DIR/native-bridge/moonbit_ios_runtime.c" -o "$BUILD_DIR/ios_runtime.o"
"$CC" "${COMMON_FLAGS[@]}" -c "$ROOT_DIR/native-bridge/mooncards_bridge.c" -o "$BUILD_DIR/mooncards_bridge.o"

libtool -static -o "$OUT_DIR/libmooncards_core.a" \
  "$BUILD_DIR/bridge_mbt.o" \
  "$BUILD_DIR/runtime.o" \
  "$BUILD_DIR/utf.o" \
  "$BUILD_DIR/ios_runtime.o" \
  "$BUILD_DIR/mooncards_bridge.o"

cp "$ROOT_DIR/native-bridge/mooncards_core.h" "$OUT_DIR/mooncards_core.h"
cp "$ROOT_DIR/native-bridge/module.modulemap" "$OUT_DIR/module.modulemap"

echo "Built iOS static library ($SDK/$ARCH) -> ios/MoonCardsCore/libmooncards_core.a ($(du -h "$OUT_DIR/libmooncards_core.a" | awk '{print $1}'))"
