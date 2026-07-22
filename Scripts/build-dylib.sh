#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_DIR="$ROOT/dist"
STUB_OUTPUT="$OUTPUT_DIR/libFaux.dylib"
CAPTURE_OUTPUT="$OUTPUT_DIR/libFauxCapture.dylib"
DEPLOYMENT_TARGET="15.0"
ARCHITECTURES=(arm64 x86_64)

SDK_PATH="$(xcrun --sdk iphonesimulator --show-sdk-path)"
mkdir -p "$OUTPUT_DIR"

STAGING="$OUTPUT_DIR/.staging.$$"
mkdir -p "$STAGING"
trap 'rm -rf "$STAGING"' EXIT

CAPTURE_SOURCES=()
for source in "$ROOT"/Guest/*.m "$ROOT"/Guest/*.c; do
    base="$(basename "$source")"
    [[ "$base" == "StubBootstrap.c" ]] && continue
    CAPTURE_SOURCES+=("$source")
done

build_fat_dylib() {
    local output_path="$1"
    local install_name="$2"
    shift 2
    local slices=()
    for arch in "${ARCHITECTURES[@]}"; do
        local slice="$STAGING/$(basename "$output_path" .dylib)-$arch.dylib"
        xcrun clang -arch "$arch" \
            -dynamiclib \
            -isysroot "$SDK_PATH" \
            -target "$arch-apple-ios$DEPLOYMENT_TARGET-simulator" \
            -fobjc-arc \
            -fmodules \
            -install_name "@rpath/${install_name}" \
            "$@" \
            -o "$slice"
        slices+=("$slice")
    done
    local staged="$STAGING/$(basename "$output_path")"
    xcrun lipo -create "${slices[@]}" -output "$staged"
    xcrun codesign --force --sign - --timestamp=none "$staged"
    mv -f "$staged" "$output_path"
}

build_fat_stub() {
    local output_path="$1"
    local install_name="$2"
    shift 2
    local slices=()
    for arch in "${ARCHITECTURES[@]}"; do
        local slice="$STAGING/$(basename "$output_path" .dylib)-$arch.dylib"
        xcrun clang -arch "$arch" \
            -dynamiclib \
            -isysroot "$SDK_PATH" \
            -target "$arch-apple-ios$DEPLOYMENT_TARGET-simulator" \
            -install_name "@rpath/${install_name}" \
            "$@" \
            -o "$slice"
        slices+=("$slice")
    done
    local staged="$STAGING/$(basename "$output_path")"
    xcrun lipo -create "${slices[@]}" -output "$staged"
    xcrun codesign --force --sign - --timestamp=none "$staged"
    mv -f "$staged" "$output_path"
}

build_fat_dylib "$CAPTURE_OUTPUT" "libFauxCapture.dylib" \
    -framework Foundation \
    -framework CoreMedia \
    -framework CoreVideo \
    -framework AVFoundation \
    -framework UIKit \
    -framework CoreGraphics \
    -framework Vision \
    "${CAPTURE_SOURCES[@]}"

build_fat_stub "$STUB_OUTPUT" "libFaux.dylib" \
    "$ROOT/Guest/StubBootstrap.c"

"$ROOT/Scripts/verify-dylib.sh" "$STUB_OUTPUT"
"$ROOT/Scripts/verify-dylib.sh" "$CAPTURE_OUTPUT"

if xcrun otool -L "$STUB_OUTPUT" | grep -E 'AVFoundation|UIKit|Vision\.framework|Foundation' >/dev/null; then
    echo "FAIL: libFaux.dylib stub links heavy frameworks — would break WebKit.Networking"
    xcrun otool -L "$STUB_OUTPUT"
    exit 1
fi

echo "built $STUB_OUTPUT"
echo "built $CAPTURE_OUTPUT"
