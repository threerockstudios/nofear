#!/bin/sh
# NoFear — © 2026 Three Rocks Studios. All rights reserved.
# Creates a polished macOS DMG with a Retina (@1x+@2x TIFF) Studio Graphite Minimal
# Finder background, 580x348 compact window, 112px icons (NoFear -> Applications),
# hidden Finder chrome, and a custom .VolumeIcon.icns.
#
# Usage:
#   ./scripts/create-dmg.sh <path/to/NoFear.app> <path/to/output.dmg> [VolumeName]
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "Usage: $0 <path/to/NoFear.app> <path/to/output.dmg> [VolumeName]" >&2
  exit 1
fi

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
SRC_APP="$1"
OUT_DMG="$2"
VOL_NAME="${3:-NoFear}"
APP_NAME="$(basename "${SRC_APP}")"

if [ ! -d "${SRC_APP}" ]; then
  echo "create-dmg: source app not found at ${SRC_APP}" >&2
  exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nofear-dmg.XXXXXX")"
RW_DMG="${WORK_DIR}/rw.dmg"
STAGE_DIR="${WORK_DIR}/stage"
BG_DIR="${WORK_DIR}/bg"
DEV_NODE=""

cleanup() {
  if [ -n "${DEV_NODE}" ]; then
    hdiutil detach "${DEV_NODE}" -quiet 2>/dev/null || hdiutil detach -force "${DEV_NODE}" -quiet 2>/dev/null || true
  fi
  rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

# Detach any existing mounted volume with the same name to avoid mountpoint collisions
if [ -d "/Volumes/${VOL_NAME}" ]; then
  hdiutil detach "/Volumes/${VOL_NAME}" -quiet 2>/dev/null || hdiutil detach -force "/Volumes/${VOL_NAME}" -quiet 2>/dev/null || true
fi

echo "    Generating Retina DMG background (580x348 @1x + @2x TIFF)..."
swift "${SCRIPT_DIR}/generate-dmg-bg.swift" "${BG_DIR}"
tiffutil -cathidpicheck "${BG_DIR}/bg@1x.png" "${BG_DIR}/bg@2x.png" -out "${BG_DIR}/background.tiff" >/dev/null

mkdir -p "${STAGE_DIR}/.background"
ditto "${SRC_APP}" "${STAGE_DIR}/${APP_NAME}"
ln -s /Applications "${STAGE_DIR}/Applications"
cp "${BG_DIR}/background.tiff" "${STAGE_DIR}/.background/background.tiff"

# Calculate generous RW image size (app + 24 MB headroom for HFS+ metadata and .DS_Store)
STAGE_KB="$(du -sk "${STAGE_DIR}" | awk '{print $1}')"
DMG_MB="$(( (STAGE_KB / 1024) + 24 ))"

rm -f "${OUT_DMG}"
hdiutil create \
  -srcfolder "${STAGE_DIR}" \
  -volname "${VOL_NAME}" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size "${DMG_MB}m" \
  "${RW_DMG}" >/dev/null

ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "${RW_DMG}")"
DEV_NODE="$(printf '%s\n' "${ATTACH_OUT}" | awk '/^\/dev\// {print $1; exit}')"
MOUNT_DIR="$(printf '%s\n' "${ATTACH_OUT}" | sed -n 's/^.*	\(\/Volumes\/.*\)$/\1/p' | head -n 1)"

if [ -z "${DEV_NODE}" ] || [ -z "${MOUNT_DIR}" ] || [ ! -d "${MOUNT_DIR}" ]; then
  echo "create-dmg: failed to mount RW DMG (${ATTACH_OUT})" >&2
  exit 1
fi

# Hide helper background folder cleanly
SetFile -a V "${MOUNT_DIR}/.background"

echo "    Applying Finder DMG window geometry & icon layout..."
osascript <<EOF
tell application "Finder"
  tell disk "${VOL_NAME}"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 140, 780, 516}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "${APP_NAME}" of container window to {165, 160}
    set position of item "Applications" of container window to {415, 160}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF

# Ensure Finder flushed the full .DS_Store cleanly, then preserve it across setIcon
sync
for _ in 1 2 3 4 5; do
  if [ -f "${MOUNT_DIR}/.DS_Store" ] && [ "$(stat -f '%z' "${MOUNT_DIR}/.DS_Store")" -ge 8192 ]; then
    break
  fi
  sleep 0.4
done
cp "${MOUNT_DIR}/.DS_Store" "${WORK_DIR}/DS_Store.bak"

# Apply custom volume icon (.VolumeIcon.icns + HFS+ 'C' bit), then restore the full .DS_Store
APP_ICNS="${SRC_APP}/Contents/Resources/AppIcon.icns"
if [ -f "${APP_ICNS}" ]; then
  swift - "${APP_ICNS}" "${MOUNT_DIR}" <<'SWIFT'
import AppKit
import Foundation
let iconPath = CommandLine.arguments[1]
let mountPath = CommandLine.arguments[2]
if let img = NSImage(contentsOfFile: iconPath) {
    _ = NSWorkspace.shared.setIcon(img, forFile: mountPath, options: [])
}
SWIFT
fi
cp "${WORK_DIR}/DS_Store.bak" "${MOUNT_DIR}/.DS_Store"

# Strip macOS indexing clutter before sealing
rm -rf "${MOUNT_DIR}/.fseventsd" "${MOUNT_DIR}/.Trashes" 2>/dev/null || true
chmod -Rf go-w "${MOUNT_DIR}" 2>/dev/null || true
sync

hdiutil detach "${DEV_NODE}" -quiet || hdiutil detach -force "${DEV_NODE}" -quiet
DEV_NODE=""

hdiutil convert "${RW_DMG}" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -o "${OUT_DMG}" >/dev/null
