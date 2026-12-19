#!/bin/sh
# NoFear — © 2026 Three Rocks Studios. All rights reserved.
# Clean Debug (or CONFIGURATION=Release) build + Sparkle 2, codesign & bundle verification.
set -euo pipefail

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)"
PROJECT="${REPO_ROOT}/NoFear.xcodeproj"
SCHEME="NoFear"
CONFIGURATION="${CONFIGURATION:-Debug}"
DERIVED_DATA="${REPO_ROOT}/build/DerivedData"
EXPECTED_FEED="https://www.threerockstudios.com/nofear/appcast.xml"
EXPECTED_ED_KEY="yHGyAAR1N7h2UCF3qXWTU7pkhSQwFqGNQ+IEe46uA68="

if [ ! -d "${PROJECT}" ]; then
  echo "build.sh: ${PROJECT} not found" >&2
  exit 1
fi

"${SCRIPT_DIR}/ensure-sparkle.sh"

echo "==> Building ${SCHEME} (${CONFIGURATION})..."
xcodebuild \
  -project "${PROJECT}" \
  -scheme "${SCHEME}" \
  -configuration "${CONFIGURATION}" \
  -derivedDataPath "${DERIVED_DATA}" \
  clean build

APP_PATH="${DERIVED_DATA}/Build/Products/${CONFIGURATION}/NoFear.app"

if [ ! -d "${APP_PATH}" ]; then
  echo "build.sh: expected app bundle not found at ${APP_PATH}" >&2
  exit 1
fi

echo "==> Verifying code signature & Hardened Runtime..."
codesign --verify --deep --strict --verbose=2 "${APP_PATH}"
CODESIGN_INFO="$(codesign -dv "${APP_PATH}" 2>&1)"
if ! printf '%s\n' "${CODESIGN_INFO}" | grep -Eq 'flags=0x[0-9a-f]+\([^)]*runtime'; then
  echo "build.sh: Hardened Runtime flag missing on ${APP_PATH}" >&2
  exit 1
fi

echo "==> Verifying Sparkle 2 framework & Info.plist..."
if [ ! -d "${APP_PATH}/Contents/Frameworks/Sparkle.framework" ]; then
  echo "build.sh: MISSING Sparkle.framework in ${APP_PATH}/Contents/Frameworks" >&2
  exit 1
fi
OTOOL_TARGET="${APP_PATH}/Contents/MacOS/NoFear"
if [ -f "${APP_PATH}/Contents/MacOS/NoFear.debug.dylib" ]; then
  OTOOL_TARGET="${APP_PATH}/Contents/MacOS/NoFear.debug.dylib"
fi
OTOOL_OUT="$(otool -L "${OTOOL_TARGET}")"
if ! printf '%s\n' "${OTOOL_OUT}" | grep -Fq "@rpath/Sparkle.framework"; then
  echo "build.sh: NoFear binary does not link Sparkle.framework" >&2
  exit 1
fi
ACTUAL_FEED="$(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" "${APP_PATH}/Contents/Info.plist" 2>/dev/null || true)"
ACTUAL_ED_KEY="$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "${APP_PATH}/Contents/Info.plist" 2>/dev/null || true)"
ACTUAL_SCHEME="$(/usr/libexec/PlistBuddy -c "Print :CFBundleURLTypes:0:CFBundleURLSchemes:0" "${APP_PATH}/Contents/Info.plist" 2>/dev/null || true)"
if [ "${ACTUAL_FEED}" != "${EXPECTED_FEED}" ]; then
  echo "build.sh: unexpected SUFeedURL '${ACTUAL_FEED}' (expected '${EXPECTED_FEED}')" >&2
  exit 1
fi
if [ "${ACTUAL_ED_KEY}" != "${EXPECTED_ED_KEY}" ]; then
  echo "build.sh: unexpected SUPublicEDKey '${ACTUAL_ED_KEY}'" >&2
  exit 1
fi
if [ "${ACTUAL_SCHEME}" != "nofear" ]; then
  echo "build.sh: unexpected URL scheme '${ACTUAL_SCHEME}' (expected 'nofear')" >&2
  exit 1
fi

echo "==> Verifying bundled resources..."
if [ ! -f "${APP_PATH}/Contents/Resources/AppIcon.icns" ]; then
  echo "build.sh: MISSING AppIcon.icns in ${APP_PATH}/Contents/Resources" >&2
  exit 1
fi

if [ ! -f "${APP_PATH}/Contents/Resources/default.metallib" ] && [ ! -f "${APP_PATH}/Contents/Resources/NoFearShaders.metal" ]; then
  echo "build.sh: MISSING Metal shader resource (default.metallib or NoFearShaders.metal) in ${APP_PATH}/Contents/Resources" >&2
  exit 1
fi

if [ -f "${APP_PATH}/Contents/Resources/NoFearShaders.metal" ]; then
  echo "==> Verifying Metal shader compiles via runtime MTLDevice..."
  swift - "${APP_PATH}/Contents/Resources/NoFearShaders.metal" <<'SWIFT'
import Foundation
import Metal

let path = CommandLine.arguments[1]
guard let device = MTLCreateSystemDefaultDevice() else {
    fputs("No Metal device available\n", stderr)
    exit(1)
}
let source = try String(contentsOfFile: path, encoding: .utf8)
let library = try device.makeLibrary(source: source, options: nil)
print("    Compiled \(library.functionNames.count) Metal function(s) on \(device.name): \(library.functionNames.joined(separator: ", "))")
SWIFT
fi

SHADERS_DIR="${APP_PATH}/Contents/Resources/Shaders"
for shader in \
  cowsay-eyes-red.glsl \
  cowsay-eyes.glsl \
  cowsay-eyes-nofear.glsl \
  nofear-twin.glsl \
  nofear-perspective.glsl \
  nofear-perspective-right.glsl \
  nofear-cocked.glsl \
  cowsay-eyes-ascii.glsl
do
  if [ ! -f "${SHADERS_DIR}/${shader}" ]; then
    echo "build.sh: MISSING shader ${shader} in ${SHADERS_DIR}" >&2
    exit 1
  fi
done

echo "==> Verifying direct-distribution entitlements (non-sandboxed)..."
ENTITLEMENTS_XML="$(codesign -d --entitlements - --xml "${APP_PATH}" 2>/dev/null || true)"
if echo "${ENTITLEMENTS_XML}" | grep -q "com.apple.security.app-sandbox"; then
  echo "build.sh: unexpected com.apple.security.app-sandbox entitlement found in Direct build!" >&2
  exit 1
fi

echo "==> NoFear built, signed, and verified (${APP_PATH})."
