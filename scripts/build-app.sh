#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
CONFIGURATION="${CONFIGURATION:-release}"
OUTPUT_DIR="${OUTPUT_DIR:-$PROJECT_ROOT/dist}"
VERSION="${VERSION:-0.1.2}"
BUILD_NUMBER="${BUILD_NUMBER:-3}"
APP_DIR="$OUTPUT_DIR/MicTrigger.app"
SPARKLE_FEED_URL="${SPARKLE_FEED_URL:-https://github.com/josh-vincent/dji-mic-mini/releases/latest/download/appcast.xml}"
SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-187xpDyPXXdL8VbSOvNGKu5alS306sJ2LYhhbgSV+KA=}"

cd "$PROJECT_ROOT"
swift build --disable-keychain -c "$CONFIGURATION" --product MicTrigger
BIN_DIR="$(swift build --disable-keychain -c "$CONFIGURATION" --show-bin-path)"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$APP_DIR/Contents/Frameworks"
install -m 755 "$BIN_DIR/MicTrigger" "$APP_DIR/Contents/MacOS/MicTrigger"
ditto "$BIN_DIR/Sparkle.framework" "$APP_DIR/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP_DIR/Contents/MacOS/MicTrigger"
"$PROJECT_ROOT/scripts/generate-icons.sh" \
  "$APP_DIR/Contents/Resources/AppIcon.icns" \
  "$OUTPUT_DIR/AppIcon.iconset" >/dev/null

/usr/libexec/PlistBuddy -c "Clear dict" "$APP_DIR/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleExecutable string MicTrigger" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string com.mictrigger.app" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleName string MicTrigger" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string MicTrigger" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundlePackageType string APPL" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $VERSION" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $BUILD_NUMBER" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :LSMinimumSystemVersion string 14.0" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :LSUIElement bool true" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :NSHighResolutionCapable bool true" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :NSHumanReadableCopyright string 'MicTrigger contributors'" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :SUFeedURL string $SPARKLE_FEED_URL" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_ED_KEY" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool true" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :SUAutomaticallyUpdate bool false" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :SUAllowsAutomaticUpdates bool true" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :SUVerifyUpdateBeforeExtraction bool true" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :SURequireSignedFeed bool true" "$APP_DIR/Contents/Info.plist"

SIGNING_IDENTITY="${SIGNING_IDENTITY:-}"
if [[ -z "$SIGNING_IDENTITY" ]]; then
  SIGNING_IDENTITY="$(security find-identity -v -p codesigning | awk -F\" '/Developer ID Application:/{print $2; exit}')"
fi
if [[ -z "$SIGNING_IDENTITY" ]]; then
  SIGNING_IDENTITY="$(security find-identity -v -p codesigning | awk -F\" '/Apple Development:/{print $2; exit}')"
fi

if [[ -n "$SIGNING_IDENTITY" ]]; then
  TIMESTAMP_ARGUMENT="--timestamp=none"
  if [[ "$SIGNING_IDENTITY" == Developer\ ID\ Application:* ]]; then
    TIMESTAMP_ARGUMENT="--timestamp"
  fi
  codesign --force --deep --options runtime "$TIMESTAMP_ARGUMENT" --sign "$SIGNING_IDENTITY" \
    "$APP_DIR/Contents/Frameworks/Sparkle.framework"
  codesign --force --options runtime "$TIMESTAMP_ARGUMENT" --sign "$SIGNING_IDENTITY" "$APP_DIR"
  echo "Signed with: $SIGNING_IDENTITY"
else
  codesign --force --deep --sign - "$APP_DIR"
  echo "Warning: no stable signing identity found; permissions may need approval after each rebuild."
fi

DESIGNATED_REQUIREMENT="$(codesign -d --requirements - "$APP_DIR" 2>&1)"
if [[ "$DESIGNATED_REQUIREMENT" == *"cdhash"* ]]; then
  echo "Warning: this bundle has a code-hash identity. Rebuilding it will reset macOS permissions."
fi
echo "$APP_DIR"
