#!/bin/zsh
set -euo pipefail

if [[ $# -ne 1 || ! -f "$1" ]]; then
  print -u2 "Usage: read-dmg-version.sh <MicTrigger.dmg>"
  exit 64
fi

DMG_PATH="${1:A}"
MOUNT_POINT="$(mktemp -d)"
DEVICE=""

cleanup() {
  if [[ -n "$DEVICE" ]]; then
    hdiutil detach "$DEVICE" -quiet || true
  fi
  rm -rf "$MOUNT_POINT"
}
trap cleanup EXIT

hdiutil verify "$DMG_PATH" >/dev/null
ATTACH_OUTPUT="$(hdiutil attach "$DMG_PATH" -readonly -nobrowse -noautoopen -mountpoint "$MOUNT_POINT")"
DEVICE="$(print -r -- "$ATTACH_OUTPUT" | awk '/^\/dev\// {print $1; exit}')"
[[ -n "$DEVICE" ]] || { print -u2 "Could not determine mounted DMG device."; exit 65; }

APP_INFO_FILES=("$MOUNT_POINT"/*.app/Contents/Info.plist(N))
if [[ ${#APP_INFO_FILES[@]} -ne 1 ]]; then
  print -u2 "Expected exactly one app bundle in the DMG."
  exit 65
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_INFO_FILES[1]")"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_INFO_FILES[1]")"
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || { print -u2 "Invalid app version in DMG."; exit 65; }
[[ "$BUILD_NUMBER" =~ '^[1-9][0-9]*$' ]] || { print -u2 "Invalid app build in DMG."; exit 65; }

print -r -- "$VERSION $BUILD_NUMBER"
