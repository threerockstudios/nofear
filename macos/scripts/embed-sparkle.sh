#!/bin/sh
# NoFear — © 2026 Three Rocks Studios. All rights reserved.
# Xcode Run Script phase: embeds and signs Sparkle.framework for direct macOS builds.
set -euo pipefail

SPARKLE_SRC="${PROJECT_DIR}/build/sparkle/Sparkle.framework"
if [ ! -d "${SPARKLE_SRC}" ]; then
  echo "error: Sparkle.framework not found at ${SPARKLE_SRC}. Run ./scripts/ensure-sparkle.sh first." >&2
  exit 1
fi

FRAMEWORKS_DST="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"
SPARKLE_DST="${FRAMEWORKS_DST}/Sparkle.framework"

mkdir -p "${FRAMEWORKS_DST}"
rm -rf "${SPARKLE_DST}"
ditto "${SPARKLE_SRC}" "${SPARKLE_DST}"

SIGN_ID="${EXPANDED_CODE_SIGN_IDENTITY:-}"
if [ -n "${SIGN_ID}" ] && [ "${SIGN_ID}" != "-" ]; then
  TIMESTAMP_FLAG="--timestamp=none"
  case "${EXPANDED_CODE_SIGN_IDENTITY_NAME:-}" in
    "Developer ID"*) TIMESTAMP_FLAG="--timestamp" ;;
  esac

  sign_item() {
    if [ "${ENABLE_HARDENED_RUNTIME:-NO}" = "YES" ]; then
      codesign --force --sign "${SIGN_ID}" --options runtime "${TIMESTAMP_FLAG}" "$1"
    else
      codesign --force --sign "${SIGN_ID}" "${TIMESTAMP_FLAG}" "$1"
    fi
  }

  sign_item "${SPARKLE_DST}/Versions/B/XPCServices/Installer.xpc"
  sign_item "${SPARKLE_DST}/Versions/B/XPCServices/Downloader.xpc"
  sign_item "${SPARKLE_DST}/Versions/B/Autoupdate"
  sign_item "${SPARKLE_DST}/Versions/B/Updater.app"
  sign_item "${SPARKLE_DST}"
fi
