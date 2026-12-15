#!/bin/bash
# Build a styled Unfo disk image: brand background, icon positions, volume icon.
# The window layout matches tool/render_icons.py (680×400 pt).
#
# SIGN_IDENTITY defaults to "-" (ad-hoc). Set it to a Developer ID Application
# identity to sign for distribution. That path also notarizes and staples when
# APPLE_API_KEY_PATH and APPLE_API_KEY_ID are set. APPLE_API_ISSUER_ID is
# required for a Team App Store Connect API key.

set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "usage: tool/package_macos_dmg.sh Unfo.app [Unfo-macOS.dmg]" >&2
  exit 1
fi

APP="$1"
OUT="${2:-Unfo-macOS.dmg}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VOL="Unfo"
WIN_W=680
WIN_H=400
# Finder bounds include the title bar. The background fills the content below it.
TITLE_H=28
APP_X=176
APP_Y=180
APPS_X=504
APPS_Y=180
ICON_SIZE=128
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

if [[ ! -d "$APP" ]]; then
  echo "app not found: $APP" >&2
  exit 1
fi
if [[ -d "/Volumes/$VOL" ]]; then
  echo "/Volumes/$VOL is already mounted. Eject it and run again." >&2
  exit 1
fi

for tool in hdiutil iconutil tiffutil osascript codesign; do
  command -v "$tool" >/dev/null
done

STAGE="$(mktemp -d)"
MOUNT="/Volumes/$VOL"
RW="$STAGE/rw.dmg"
cleanup() {
  if mount | grep -F " on $MOUNT " >/dev/null 2>&1; then
    hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
  fi
  rm -rf "$STAGE"
}
trap cleanup EXIT

notarize_file() {
  local artifact="$1"
  local log="$STAGE/notary.log"
  local status=0
  echo "Submitting $(basename "$artifact") for notarization"
  run_submit() {
    xcrun notarytool submit "$artifact" \
      --key "$APPLE_API_KEY_PATH" \
      --key-id "$APPLE_API_KEY_ID" \
      "$@" \
      --wait \
      --timeout 20m \
      >"$log" 2>&1
  }
  set +e
  if [[ -n "${APPLE_API_ISSUER_ID:-}" ]]; then
    run_submit --issuer "$APPLE_API_ISSUER_ID"
    status=$?
    if [[ $status -ne 0 ]] && grep -q 'HTTP status code: 401' "$log"; then
      echo "Notary auth with the issuer was rejected. Retrying without --issuer."
      run_submit
      status=$?
    fi
  else
    run_submit
    status=$?
  fi
  set -e
  cat "$log"
  if [[ $status -ne 0 ]] || grep -q 'status: Invalid' "$log"; then
    submission_id="$(sed -n 's/^  id: //p' "$log" | head -1)"
    if [[ -n "$submission_id" ]]; then
      issuer_args=()
      if [[ -n "${APPLE_API_ISSUER_ID:-}" ]]; then
        issuer_args=(--issuer "$APPLE_API_ISSUER_ID")
      fi
      xcrun notarytool log "$submission_id" \
        --key "$APPLE_API_KEY_PATH" \
        --key-id "$APPLE_API_KEY_ID" \
        "${issuer_args[@]}" || true
    fi
    echo "notarization failed for $artifact" >&2
    exit 1
  fi
}

sign_app() {
  local app="$1"
  if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$app"
    return
  fi
  # Nested code first, and only the outer app gets entitlements.
  find "$app/Contents" -depth \( -name "*.framework" -o -name "*.dylib" -o -name "*.so" -o -name "*.xpc" \) -print0 |
    while IFS= read -r -d '' item; do
      codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$item"
    done
  codesign --force --options runtime --timestamp \
    --entitlements "$ROOT/macos/Runner/Release.entitlements" \
    --sign "$SIGN_IDENTITY" \
    "$app"
  codesign --verify --strict --verbose=2 "$app"
}

if [[ "$SIGN_IDENTITY" != "-" ]]; then
  if [[ -z "${APPLE_API_KEY_PATH:-}" || -z "${APPLE_API_KEY_ID:-}" ]]; then
    echo "SIGN_IDENTITY is set, but APPLE_API_KEY_PATH and APPLE_API_KEY_ID are required to notarize." >&2
    exit 1
  fi
  security find-identity -v -p codesigning | grep -F "$SIGN_IDENTITY" >/dev/null
fi

kb="$(du -sk "$APP" | awk '{print $1}')"
mb="$((kb / 1024 + 40))"

hdiutil create -size "${mb}m" -fs HFS+ -volname "$VOL" -ov "$RW" >/dev/null
# Finder only sees the disk when it is mounted under /Volumes, without nobrowse.
hdiutil attach "$RW" -mountpoint "$MOUNT" -noautoopen >/dev/null

ditto "$APP" "$MOUNT/Unfo.app"
ln -s /Applications "$MOUNT/Applications"

# The picture lives inside the app so the disk window has no extra folder.
# A sibling ".background" folder stays visible in Finder on current macOS.
tiffutil -cathidpicheck \
  "$ROOT/packaging/dmg-background.png" \
  "$ROOT/packaging/dmg-background@2x.png" \
  -out "$MOUNT/Unfo.app/Contents/Resources/dmg-background.tiff" >/dev/null

ICONSET="$STAGE/VolumeIcon.iconset"
SRC="$ROOT/macos/Runner/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$ICONSET"
cp "$SRC/app_icon_16.png" "$ICONSET/icon_16x16.png"
cp "$SRC/app_icon_32.png" "$ICONSET/icon_16x16@2x.png"
cp "$SRC/app_icon_32.png" "$ICONSET/icon_32x32.png"
cp "$SRC/app_icon_64.png" "$ICONSET/icon_32x32@2x.png"
cp "$SRC/app_icon_128.png" "$ICONSET/icon_128x128.png"
cp "$SRC/app_icon_256.png" "$ICONSET/icon_128x128@2x.png"
cp "$SRC/app_icon_256.png" "$ICONSET/icon_256x256.png"
cp "$SRC/app_icon_512.png" "$ICONSET/icon_256x256@2x.png"
cp "$SRC/app_icon_512.png" "$ICONSET/icon_512x512.png"
cp "$SRC/app_icon_1024.png" "$ICONSET/icon_512x512@2x.png"
# Finder deletes a volume icon that is already on the disk while it saves the
# window, so this file is copied on after the window is closed.
iconutil -c icns "$ICONSET" -o "$STAGE/VolumeIcon.icns"

# The background path is a disk-relative alias, so it still resolves after the
# image is opened from /Volumes.
osascript - "$APP_X" "$APP_Y" "$APPS_X" "$APPS_Y" "$ICON_SIZE" "$WIN_W" "$WIN_H" "$TITLE_H" <<'EOF'
on run argv
  set appX to item 1 of argv as number
  set appY to item 2 of argv as number
  set appsX to item 3 of argv as number
  set appsY to item 4 of argv as number
  set iconPt to item 5 of argv as number
  set winW to item 6 of argv as number
  set winH to item 7 of argv as number
  set titleH to item 8 of argv as number
  with timeout of 45 seconds
  tell application "Finder"
    set appeared to false
    repeat with attempt from 1 to 30
      if exists disk "Unfo" then
        set appeared to true
        exit repeat
      end if
      delay 0.5
    end repeat
    if appeared is false then error "Finder did not see the Unfo disk"
    tell disk "Unfo"
      open
      delay 1
      set current view of container window to icon view
      set toolbar visible of container window to false
      set statusbar visible of container window to false
      set the bounds of container window to {80, 60, 80 + winW, 60 + winH + titleH}
      set viewOptions to the icon view options of container window
      set arrangement of viewOptions to not arranged
      set icon size of viewOptions to iconPt
      set text size of viewOptions to 13
      set background picture of viewOptions to file "Unfo.app:Contents:Resources:dmg-background.tiff"
      delay 1
      set position of item "Unfo.app" of container window to {appX, appY}
      set position of item "Applications" of container window to {appsX, appsY}
      update without registering applications
      delay 1
      close
    end tell
  end tell
  end timeout
end run
EOF

cp "$STAGE/VolumeIcon.icns" "$MOUNT/.VolumeIcon.icns"
if command -v SetFile >/dev/null 2>&1; then
  SetFile -a C "$MOUNT"
  SetFile -a V "$MOUNT/.VolumeIcon.icns"
else
  xattr -wx com.apple.FinderInfo \
    "0000000000000000040000000000000000000000000000000000000000000000" \
    "$MOUNT"
  xattr -wx com.apple.FinderInfo \
    "0000000000000000400000000000000000000000000000000000000000000000" \
    "$MOUNT/.VolumeIcon.icns"
fi
chflags hidden "$MOUNT/.VolumeIcon.icns"
rm -rf "$MOUNT/.fseventsd" "$MOUNT/.Trashes"

# Finder layout can touch the bundle, so the signature is applied after it.
sign_app "$MOUNT/Unfo.app"
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  app_zip="$STAGE/Unfo.zip"
  ditto -c -k --keepParent "$MOUNT/Unfo.app" "$app_zip"
  notarize_file "$app_zip"
  xcrun stapler staple "$MOUNT/Unfo.app"
  rm -f "$app_zip"
fi

sync
hdiutil detach "$MOUNT" >/dev/null

mkdir -p "$(dirname "$OUT")"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -ov -o "$OUT" >/dev/null
dmg="$OUT"
if [[ ! -f "$dmg" && -f "${OUT}.dmg" ]]; then
  dmg="${OUT}.dmg"
fi
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$dmg"
  notarize_file "$dmg"
  xcrun stapler staple "$dmg"
fi
echo "wrote $dmg"
