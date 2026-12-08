#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(<"$ROOT_DIR/VERSION")"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid app version in $ROOT_DIR/VERSION: $VERSION" >&2
  exit 1
fi

APP_NAME="PaimonToolbox"
DISPLAY_NAME="派蒙工具箱"
EXTENSION_NAME="PaimonToolboxWidgetsExtension"

PROJECT_PATH="$ROOT_DIR/$APP_NAME.xcodeproj"
DIST_DIR="$ROOT_DIR/dist"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/${APP_NAME}.package.XXXXXX")"
DERIVED_DATA="${DERIVED_DATA:-$WORK_DIR/DerivedData}"
RELEASE_DIR="$WORK_DIR/release"
APP_BUNDLE="$RELEASE_DIR/$APP_NAME.app"
EXTENSION_BUNDLE="$APP_BUNDLE/Contents/PlugIns/$EXTENSION_NAME.appex"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
EXTENSION_BINARY="$EXTENSION_BUNDLE/Contents/MacOS/$EXTENSION_NAME"
APP_ENTITLEMENTS="$ROOT_DIR/Entitlements/$APP_NAME.entitlements"
EXTENSION_ENTITLEMENTS="$ROOT_DIR/Entitlements/$EXTENSION_NAME.entitlements"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
ARCH="${ARCH:-$(uname -m)}"
if [[ "$ARCH" == "universal" ]]; then
  BUILD_ARCH_ARGS=(-destination "generic/platform=macOS" "ARCHS=arm64 x86_64" ONLY_ACTIVE_ARCH=NO)
else
  BUILD_ARCH_ARGS=(-destination "platform=macOS,arch=$ARCH")
fi
DMG_STAGING="$WORK_DIR/dmg-staging"
DMG_PATH="$DIST_DIR/$APP_NAME-$VERSION.dmg"
TMP_DMG_PATH=""

cleanup() {
  if [[ -n "$TMP_DMG_PATH" ]]; then
    rm -f "$TMP_DMG_PATH"
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

clean_bundle_metadata() {
  local bundle="$1"
  xattr -cr "$bundle" 2>/dev/null || true
  find "$bundle" \
    -exec xattr -d com.apple.FinderInfo {} \; \
    -exec xattr -d 'com.apple.fileprovider.fpfs#P' {} \; \
    2>/dev/null || true
}

strip_release_symbols() {
  local binary="$1"
  if [[ -f "$binary" ]]; then
    /usr/bin/strip -S "$binary"
  fi
}

sign_app_bundle() {
  clean_bundle_metadata "$APP_BUNDLE"

  find "$APP_BUNDLE" -type f -name "*.dylib" -print0 | while IFS= read -r -d '' dylib; do
    codesign --force --sign "$CODESIGN_IDENTITY" "$dylib"
  done

  local sparkle="$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
  if [[ -d "$sparkle" ]]; then
    codesign --force --sign "$CODESIGN_IDENTITY" "$sparkle/Versions/Current/Autoupdate"
    find "$sparkle" -depth -type d \( -name '*.app' -o -name '*.xpc' \) -print0 | while IFS= read -r -d '' nested; do
      codesign --force --sign "$CODESIGN_IDENTITY" --preserve-metadata=entitlements "$nested"
    done
    codesign --force --sign "$CODESIGN_IDENTITY" "$sparkle"
  fi

  if [[ -d "$EXTENSION_BUNDLE" ]]; then
    codesign --force --sign "$CODESIGN_IDENTITY" --entitlements "$EXTENSION_ENTITLEMENTS" "$EXTENSION_BUNDLE"
  fi

  codesign --force --sign "$CODESIGN_IDENTITY" --entitlements "$APP_ENTITLEMENTS" "$APP_BUNDLE"
  codesign --verify --deep --strict "$APP_BUNDLE"
}

cd "$ROOT_DIR"

python3 "$ROOT_DIR/script/update_remote_data.py" --validate-public-dir "$ROOT_DIR/data/public"
python3 "$ROOT_DIR/script/fetch_sparkle.py" >/dev/null
"$ROOT_DIR/script/generate_xcode_project.py" >/dev/null

xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme "$APP_NAME" \
  -configuration Release \
  "${BUILD_ARCH_ARGS[@]}" \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=NO \
  build

mkdir -p "$RELEASE_DIR" "$DMG_STAGING" "$DIST_DIR"
TMP_DMG_PATH="$(mktemp "$DIST_DIR/.${APP_NAME}-${VERSION}.XXXXXX.dmg")"
rm -f "$TMP_DMG_PATH"
ditto --noextattr --noqtn "$DERIVED_DATA/Build/Products/Release/$APP_NAME.app" "$APP_BUNDLE"
python3 "$ROOT_DIR/script/validate_widget_metadata.py" "$APP_BUNDLE" "$EXTENSION_BUNDLE"

strip_release_symbols "$APP_BINARY"
strip_release_symbols "$EXTENSION_BINARY"
"$APP_BINARY" --self-check
sign_app_bundle

ditto --noextattr --noqtn "$APP_BUNDLE" "$DMG_STAGING/$APP_NAME.app"
clean_bundle_metadata "$DMG_STAGING/$APP_NAME.app"
codesign --verify --deep --strict "$DMG_STAGING/$APP_NAME.app"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
  -volname "$DISPLAY_NAME $VERSION" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -fs HFS+ \
  -format UDZO \
  "$TMP_DMG_PATH"

hdiutil verify "$TMP_DMG_PATH"
mv -f "$TMP_DMG_PATH" "$DMG_PATH"
TMP_DMG_PATH=""
hdiutil verify "$DMG_PATH"
codesign --verify --deep --strict "$APP_BUNDLE"
echo "$DMG_PATH"
