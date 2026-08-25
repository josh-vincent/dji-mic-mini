#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
OUTPUT_DIR="${OUTPUT_DIR:-$PROJECT_ROOT/dist}"
VERSION="${VERSION:?Set VERSION, for example VERSION=0.1.2}"
PRIVATE_KEY_FILE="${SPARKLE_PRIVATE_KEY_FILE:?Set SPARKLE_PRIVATE_KEY_FILE to the Ed25519 private seed file}"
DMG_PATH="$OUTPUT_DIR/MicTrigger-$VERSION.dmg"
APP_PATH="$OUTPUT_DIR/MicTrigger.app"
NOTES_PATH="${RELEASE_NOTES_FILE:-$OUTPUT_DIR/MicTrigger-$VERSION.md}"
APPCAST_PATH="${APPCAST_PATH:-$OUTPUT_DIR/appcast.xml}"
SPARKLE_BIN="$PROJECT_ROOT/.build/artifacts/sparkle/Sparkle/bin"
RELEASE_BASE_URL="https://github.com/josh-vincent/dji-mic-mini/releases/download/v$VERSION/"

[[ -f "$DMG_PATH" ]] || { print -u2 "Missing update archive: $DMG_PATH"; exit 66; }
[[ -f "$APP_PATH/Contents/Info.plist" ]] || { print -u2 "Missing packaged app: $APP_PATH"; exit 66; }
[[ -f "$NOTES_PATH" ]] || { print -u2 "Missing release notes: $NOTES_PATH"; exit 66; }
[[ -f "$PRIVATE_KEY_FILE" ]] || { print -u2 "Missing Sparkle private key file: $PRIVATE_KEY_FILE"; exit 66; }

DERIVED_PUBLIC_KEY="$($PROJECT_ROOT/scripts/generate-sparkle-key.swift --public-from-private "$PRIVATE_KEY_FILE")"
EMBEDDED_PUBLIC_KEY="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$APP_PATH/Contents/Info.plist")"
if [[ "$DERIVED_PUBLIC_KEY" != "$EMBEDDED_PUBLIC_KEY" ]]; then
  print -u2 "Sparkle private key does not match the public key embedded in MicTrigger.app."
  exit 65
fi

if [[ ! -x "$SPARKLE_BIN/generate_appcast" ]]; then
  swift package --package-path "$PROJECT_ROOT" --disable-keychain resolve
fi

FEED_DIR="$(mktemp -d "$OUTPUT_DIR/.appcast.XXXXXX")"
trap 'rm -rf "$FEED_DIR"' EXIT
cp "$DMG_PATH" "$FEED_DIR/"
cp "$NOTES_PATH" "$FEED_DIR/MicTrigger-$VERSION.md"

"$SPARKLE_BIN/generate_appcast" \
  --ed-key-file "$PRIVATE_KEY_FILE" \
  --download-url-prefix "$RELEASE_BASE_URL" \
  --release-notes-url-prefix "$RELEASE_BASE_URL" \
  --link "https://github.com/josh-vincent/dji-mic-mini" \
  -o "$APPCAST_PATH" \
  "$FEED_DIR"

cp "$FEED_DIR/MicTrigger-$VERSION.md" "$OUTPUT_DIR/MicTrigger-$VERSION.md"
"$SPARKLE_BIN/sign_update" --verify --ed-key-file "$PRIVATE_KEY_FILE" "$APPCAST_PATH"
print "$APPCAST_PATH"
