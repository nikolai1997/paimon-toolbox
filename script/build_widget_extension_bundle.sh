#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "usage: $0 <PaimonToolboxWidgetsExtension.appex> [debug|release] [CODESIGN_IDENTITY]" >&2
  exit 2
fi

EXTENSION_BUNDLE_INPUT="$1"
if [[ "$EXTENSION_BUNDLE_INPUT" = /* ]]; then
  EXTENSION_BUNDLE="$EXTENSION_BUNDLE_INPUT"
else
  EXTENSION_BUNDLE="$PWD/$EXTENSION_BUNDLE_INPUT"
fi
CONFIGURATION_INPUT="${2:-debug}"
CONFIGURATION="$(printf '%s' "$CONFIGURATION_INPUT" | tr '[:upper:]' '[:lower:]')"
case "$CONFIGURATION" in
  release) CONFIGURATION="Release" ;;
  *) CONFIGURATION="Debug" ;;
esac

EXTENSION_NAME="PaimonToolboxWidgetsExtension"
EXTENSION_ENTITLEMENTS="Entitlements/PaimonToolboxWidgetsExtension.entitlements"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(<"$ROOT_DIR/VERSION")"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid app version in $ROOT_DIR/VERSION: $VERSION" >&2
  exit 1
fi
CODESIGN_IDENTITY="${3:-${CODESIGN_IDENTITY:--}}"

if [[ "$EXTENSION_BUNDLE" != *.appex || -L "$EXTENSION_BUNDLE" ]]; then
  echo "Expected a non-symlink .appex output path: $EXTENSION_BUNDLE" >&2
  exit 2
fi

cd "$ROOT_DIR"

mkdir -p "$(dirname "$EXTENSION_BUNDLE")"
BUILD_ROOT="$(mktemp -d "$(dirname "$EXTENSION_BUNDLE")/.paimon-widget.XXXXXX")"
trap 'rm -rf "$BUILD_ROOT"' EXIT
ARCHS="${ARCH:-$(uname -m)}"
if [[ "$ARCHS" == universal ]]; then
  ARCHS="arm64 x86_64"
fi

# Build the same target as the app so Xcode also extracts App Intents metadata.
"$ROOT_DIR/script/generate_xcode_project.py" >/dev/null
xcodebuild -project PaimonToolbox.xcodeproj -target "$EXTENSION_NAME" \
  -configuration "$CONFIGURATION" -sdk macosx \
  "ARCHS=$ARCHS" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
  "SYMROOT=$BUILD_ROOT/products" "OBJROOT=$BUILD_ROOT/intermediates" \
  "CONFIGURATION_BUILD_DIR=$BUILD_ROOT/product" build

BUILT_BUNDLE="$BUILD_ROOT/product/$EXTENSION_NAME.appex"
test -s "$BUILT_BUNDLE/Contents/Resources/Metadata.appintents/extract.actionsdata"
xattr -cr "$BUILT_BUNDLE" 2>/dev/null || true
codesign --force --sign "$CODESIGN_IDENTITY" --entitlements "$EXTENSION_ENTITLEMENTS" "$BUILT_BUNDLE"
codesign --verify --strict "$BUILT_BUNDLE"

if [[ -e "$EXTENSION_BUNDLE" ]]; then
  mv "$EXTENSION_BUNDLE" "$BUILD_ROOT/previous.appex"
fi
if ! mv "$BUILT_BUNDLE" "$EXTENSION_BUNDLE"; then
  if [[ -e "$BUILD_ROOT/previous.appex" ]] && ! mv "$BUILD_ROOT/previous.appex" "$EXTENSION_BUNDLE"; then
    trap - EXIT
    echo "Previous extension retained at $BUILD_ROOT/previous.appex" >&2
  fi
  exit 1
fi

echo "$EXTENSION_BUNDLE"
