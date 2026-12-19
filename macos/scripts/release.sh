#!/bin/sh
# NoFear — © 2026 Three Rocks Studios. All rights reserved.
# Builds, signs (Developer ID Application), notarizes, staples, and EdDSA-signs
# the Direct macOS Universal Release:
#   build/release-web/{NoFear-<VERSION>.dmg, NoFear-<VERSION>.zip, NoFear-<VERSION>.sha256.txt, appcast.xml, version.json}
set -euo pipefail

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)"
PROJECT="${REPO_ROOT}/NoFear.xcodeproj"
BUILD_ROOT="${REPO_ROOT}/build"
WEB_OUT="${BUILD_ROOT}/release-web"
SPARKLE_ACCOUNT="${SPARKLE_ACCOUNT:-threerockstudios-nofear}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
RADAR_INGEST_KEY="${RADAR_INGEST_KEY:-}"
SKIP_NOTARIZE="${SKIP_NOTARIZE:-0}"

"${SCRIPT_DIR}/ensure-sparkle.sh"

VERSION="$(xcodebuild -project "${PROJECT}" -target NoFear -configuration Release -showBuildSettings 2>/dev/null | awk -F ' = ' '$1 ~ /^[[:space:]]*MARKETING_VERSION$/ { print $2; exit }')"
BUILD_NUM="$(xcodebuild -project "${PROJECT}" -target NoFear -configuration Release -showBuildSettings 2>/dev/null | awk -F ' = ' '$1 ~ /^[[:space:]]*CURRENT_PROJECT_VERSION$/ { print $2; exit }')"
MIN_MACOS="$(xcodebuild -project "${PROJECT}" -target NoFear -configuration Release -showBuildSettings 2>/dev/null | awk -F ' = ' '$1 ~ /^[[:space:]]*MACOSX_DEPLOYMENT_TARGET$/ { print $2; exit }')"

if [ -z "${VERSION}" ] || [ -z "${BUILD_NUM}" ]; then
  echo "release.sh: failed to read MARKETING_VERSION / CURRENT_PROJECT_VERSION from ${PROJECT}" >&2
  exit 1
fi

echo "==> Building NoFear v${VERSION} (build ${BUILD_NUM}, macOS ${MIN_MACOS}+)..."

ARCHIVE_PATH="${BUILD_ROOT}/NoFear-v${VERSION}.xcarchive"
rm -rf "${ARCHIVE_PATH}" "${WEB_OUT}"
mkdir -p "${WEB_OUT}/stage"

echo "==> [1/4] Archiving Universal Release (${ARCHIVE_PATH})..."
xcodebuild \
  -project "${PROJECT}" \
  -scheme "NoFear" \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  RADAR_INGEST_KEY="${RADAR_INGEST_KEY}" \
  -archivePath "${ARCHIVE_PATH}" \
  archive >/tmp/nofear-release.log 2>&1 || { tail -n 60 /tmp/nofear-release.log; exit 1; }

DIRECT_APP="${WEB_OUT}/stage/NoFear.app"
ditto "${ARCHIVE_PATH}/Products/Applications/NoFear.app" "${DIRECT_APP}"

test -d "${DIRECT_APP}/Contents/Frameworks/Sparkle.framework"
ARCHS_BUILT="$(lipo -archs "${DIRECT_APP}/Contents/MacOS/NoFear")"
case " ${ARCHS_BUILT} " in
  *" arm64 "*) ;;
  *) echo "release.sh: missing arm64 slice (${ARCHS_BUILT})" >&2; exit 1 ;;
esac
case " ${ARCHS_BUILT} " in
  *" x86_64 "*) ;;
  *) echo "release.sh: missing x86_64 slice (${ARCHS_BUILT})" >&2; exit 1 ;;
esac
echo "    Universal archive verified: ${ARCHS_BUILT}, Sparkle.framework embedded."

# Detect Developer ID Application signing identity
DEV_ID="${DEVELOPER_ID_APP:-}"
if [ -z "${DEV_ID}" ]; then
  DEV_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1 || true)"
fi

DMG_NAME="NoFear-${VERSION}.dmg"
ZIP_NAME="NoFear-${VERSION}.zip"
DMG_PATH="${WEB_OUT}/${DMG_NAME}"
ZIP_PATH="${WEB_OUT}/${ZIP_NAME}"
SIGNED_FOR_DIST="false"
NOTARIZED="false"

create_dmg() {
  local src_app="$1"
  local out_dmg="$2"
  "${SCRIPT_DIR}/create-dmg.sh" "${src_app}" "${out_dmg}" "NoFear"
}

echo "==> [2/4] Signing & notarizing Direct release..."
if [ -n "${DEV_ID}" ]; then
  echo "    Signing NoFear.app bottom-up with: ${DEV_ID}"
  SPARKLE_FW="${DIRECT_APP}/Contents/Frameworks/Sparkle.framework"

  codesign --force --sign "${DEV_ID}" --options runtime --timestamp "${SPARKLE_FW}/Versions/B/XPCServices/Installer.xpc"
  codesign --force --sign "${DEV_ID}" --options runtime --timestamp "${SPARKLE_FW}/Versions/B/XPCServices/Downloader.xpc"
  codesign --force --sign "${DEV_ID}" --options runtime --timestamp "${SPARKLE_FW}/Versions/B/Autoupdate"
  codesign --force --sign "${DEV_ID}" --options runtime --timestamp "${SPARKLE_FW}/Versions/B/Updater.app"
  codesign --force --sign "${DEV_ID}" --options runtime --timestamp "${SPARKLE_FW}"
  codesign --force --sign "${DEV_ID}" --options runtime --timestamp "${DIRECT_APP}"
  codesign --verify --deep --strict "${DIRECT_APP}"
  SIGNED_FOR_DIST="true"

  # Create initial ZIP for Apple notarization
  rm -f "${ZIP_PATH}"
  ditto -c -k --sequesterRsrc --keepParent "${DIRECT_APP}" "${ZIP_PATH}"

  if [ "${SKIP_NOTARIZE}" != "1" ] && [ -n "${NOTARY_PROFILE}" ] && xcrun notarytool history --keychain-profile "${NOTARY_PROFILE}" >/dev/null 2>&1; then
    echo "    Notarizing NoFear.app via profile '${NOTARY_PROFILE}'..."
    xcrun notarytool submit "${ZIP_PATH}" --keychain-profile "${NOTARY_PROFILE}" --wait
    xcrun stapler staple "${DIRECT_APP}"
    xcrun stapler validate "${DIRECT_APP}"

    # Rebuild ZIP from stapled .app so Sparkle auto-updates include the stapled ticket
    rm -f "${ZIP_PATH}"
    ditto -c -k --sequesterRsrc --keepParent "${DIRECT_APP}" "${ZIP_PATH}"

    echo "==> [3/4] Creating, signing, notarizing & stapling ${DMG_NAME}..."
    create_dmg "${DIRECT_APP}" "${DMG_PATH}"
    codesign --force --sign "${DEV_ID}" --timestamp "${DMG_PATH}"
    xcrun notarytool submit "${DMG_PATH}" --keychain-profile "${NOTARY_PROFILE}" --wait
    xcrun stapler staple "${DMG_PATH}"
    xcrun stapler validate "${DMG_PATH}"
    spctl --assess -vv --type open --context context:primary-signature "${DMG_PATH}"
    NOTARIZED="true"
  else
    echo "    WARNING: notarytool profile '${NOTARY_PROFILE}' not configured (or SKIP_NOTARIZE=1). Creating signed-only DMG."
    create_dmg "${DIRECT_APP}" "${DMG_PATH}"
    codesign --force --sign "${DEV_ID}" --timestamp "${DMG_PATH}"
  fi
else
  echo "    NOTE: No 'Developer ID Application' certificate in Keychain yet."
  echo "          Packaging dev-signed preview artifacts for local verification."
  codesign --verify --deep --strict "${DIRECT_APP}"
  rm -f "${ZIP_PATH}"
  ditto -c -k --sequesterRsrc --keepParent "${DIRECT_APP}" "${ZIP_PATH}"
  create_dmg "${DIRECT_APP}" "${DMG_PATH}"
fi

echo "==> [4/4] Signing Sparkle ZIP with EdDSA & generating appcast.xml + version.json..."
SIGN_UPDATE="${BUILD_ROOT}/sparkle/bin/sign_update"
ED_SIG="$("${SIGN_UPDATE}" --account "${SPARKLE_ACCOUNT}" -p "${ZIP_PATH}")"
"${SIGN_UPDATE}" --account "${SPARKLE_ACCOUNT}" --verify "${ZIP_PATH}" "${ED_SIG}" >/dev/null
ZIP_BYTES="$(stat -f '%z' "${ZIP_PATH}")"
PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
ISO_DATE="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

cat > "${WEB_OUT}/appcast.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>NoFear</title>
    <link>https://www.threerockstudios.com/nofear</link>
    <description>NoFear for macOS updates.</description>
    <language>en</language>
    <item>
      <title>NoFear ${VERSION}</title>
      <link>https://www.threerockstudios.com/nofear</link>
      <pubDate>${PUB_DATE}</pubDate>
      <sparkle:version>${BUILD_NUM}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${MIN_MACOS}</sparkle:minimumSystemVersion>
      <enclosure
        url="https://www.threerockstudios.com/nofear/download/${ZIP_NAME}"
        length="${ZIP_BYTES}"
        type="application/octet-stream"
        sparkle:edSignature="${ED_SIG}"
      />
    </item>
  </channel>
</rss>
EOF

cat > "${WEB_OUT}/version.json" <<EOF
{
  "version": "${VERSION}",
  "build": "${BUILD_NUM}",
  "minMacOS": "${MIN_MACOS}",
  "dmgFilename": "${DMG_NAME}",
  "zipFilename": "${ZIP_NAME}",
  "sha256Filename": "NoFear-${VERSION}.sha256.txt",
  "downloadUrl": "https://www.threerockstudios.com/nofear/download/macos",
  "releaseUrl": "https://www.threerockstudios.com/nofear",
  "publishedAt": "${ISO_DATE}",
  "signedForDistribution": ${SIGNED_FOR_DIST},
  "notarized": ${NOTARIZED}
}
EOF

(cd "${WEB_OUT}" && shasum -a 256 "${DMG_NAME}" "${ZIP_NAME}" > "NoFear-${VERSION}.sha256.txt")
rm -rf "${WEB_OUT}/stage"

echo ""
echo "==================================================================="
echo "NoFear v${VERSION} (build ${BUILD_NUM}) release artifacts ready:"
echo "  Universal Archive : ${ARCHIVE_PATH}"
echo "  Direct DMG        : ${DMG_PATH}"
echo "  Direct ZIP        : ${ZIP_PATH} (EdDSA verified)"
echo "  SHA-256 Checksums : ${WEB_OUT}/NoFear-${VERSION}.sha256.txt"
echo "  Sparkle Appcast   : ${WEB_OUT}/appcast.xml"
echo "  Version API JSON  : ${WEB_OUT}/version.json"
echo "  Distribution      : DeveloperID=${SIGNED_FOR_DIST}, Notarized=${NOTARIZED}"
echo "==================================================================="
