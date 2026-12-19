#!/bin/sh
# NoFear — © 2026 Three Rocks Studios. All rights reserved.
# Downloads and SHA-256 verifies Sparkle 2 into build/sparkle/ (gitignored).
set -euo pipefail

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)"

SPARKLE_VERSION="2.11.0"
SPARKLE_SHA256="34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e"
SPARKLE_URL="https://github.com/sparkle-project/Sparkle/releases/download/${SPARKLE_VERSION}/Sparkle-${SPARKLE_VERSION}.tar.xz"
SPARKLE_DIR="${REPO_ROOT}/build/sparkle"
TARBALL="${REPO_ROOT}/build/Sparkle-${SPARKLE_VERSION}.tar.xz"
VERSION_STAMP="${SPARKLE_DIR}/.sparkle-version"

if [ -d "${SPARKLE_DIR}/Sparkle.framework" ] && [ -x "${SPARKLE_DIR}/bin/sign_update" ] && [ -f "${VERSION_STAMP}" ] && [ "$(cat "${VERSION_STAMP}")" = "${SPARKLE_VERSION}" ]; then
  echo "ensure-sparkle: Sparkle ${SPARKLE_VERSION} ready (${SPARKLE_DIR})"
  exit 0
fi

mkdir -p "${REPO_ROOT}/build"

if [ ! -f "${TARBALL}" ] || [ "$(shasum -a 256 "${TARBALL}" | awk '{print $1}')" != "${SPARKLE_SHA256}" ]; then
  echo "==> Downloading Sparkle ${SPARKLE_VERSION}..."
  rm -f "${TARBALL}"
  curl -fsSL -o "${TARBALL}" "${SPARKLE_URL}"
fi

ACTUAL_SHA="$(shasum -a 256 "${TARBALL}" | awk '{print $1}')"
if [ "${ACTUAL_SHA}" != "${SPARKLE_SHA256}" ]; then
  echo "ensure-sparkle: SHA-256 mismatch! expected ${SPARKLE_SHA256}, got ${ACTUAL_SHA}" >&2
  rm -f "${TARBALL}"
  exit 1
fi

echo "==> Extracting Sparkle ${SPARKLE_VERSION} to ${SPARKLE_DIR}..."
rm -rf "${SPARKLE_DIR}"
mkdir -p "${SPARKLE_DIR}"
tar -xJf "${TARBALL}" -C "${SPARKLE_DIR}"
printf '%s\n' "${SPARKLE_VERSION}" > "${VERSION_STAMP}"

echo "ensure-sparkle: Sparkle ${SPARKLE_VERSION} verified and ready (${SPARKLE_DIR})"
