#!/bin/sh
# NoFear — © 2026 Three Rocks Studios. All rights reserved.
# Generates all 10 macOS AppIcon.appiconset PNGs from scripts/AppIcon-1024.png
# using high-quality Pillow Lanczos downsampling (with sips fallback).
set -euo pipefail

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)"
SRC="${SCRIPT_DIR}/AppIcon-1024.png"
DEST_DIR="${REPO_ROOT}/NoFear/Assets.xcassets/AppIcon.appiconset"

if [ ! -f "${SRC}" ]; then
  echo "generate-appicon.sh: missing master icon at ${SRC}" >&2
  exit 1
fi

mkdir -p "${DEST_DIR}"

if python3 -c "from PIL import Image" >/dev/null 2>&1; then
  echo "==> Generating 10 macOS AppIcon PNGs with Pillow Lanczos..."
  python3 - "${SRC}" "${DEST_DIR}" <<'PY'
import os
import sys
from PIL import Image

src_path, dest_dir = sys.argv[1], sys.argv[2]

SLOTS = [
    ("mac-icon-16@1x.png", 16),
    ("mac-icon-16@2x.png", 32),
    ("mac-icon-32@1x.png", 32),
    ("mac-icon-32@2x.png", 64),
    ("mac-icon-128@1x.png", 128),
    ("mac-icon-128@2x.png", 256),
    ("mac-icon-256@1x.png", 256),
    ("mac-icon-256@2x.png", 512),
    ("mac-icon-512@1x.png", 512),
    ("mac-icon-512@2x.png", 1024),
]

with Image.open(src_path) as master:
    rgba = master.convert("RGBA")
    if rgba.size != (1024, 1024):
        rgba = rgba.resize((1024, 1024), Image.Resampling.LANCZOS)

    for filename, px in SLOTS:
        out_path = os.path.join(dest_dir, filename)
        if px == 1024:
            img = rgba
        else:
            img = rgba.resize((px, px), Image.Resampling.LANCZOS)
        img.save(out_path, format="PNG", optimize=True)
        print(f"    {filename} ({px}x{px})")
PY
else
  echo "==> Pillow unavailable; falling back to sips..."
  for pair in \
    "mac-icon-16@1x.png:16" \
    "mac-icon-16@2x.png:32" \
    "mac-icon-32@1x.png:32" \
    "mac-icon-32@2x.png:64" \
    "mac-icon-128@1x.png:128" \
    "mac-icon-128@2x.png:256" \
    "mac-icon-256@1x.png:256" \
    "mac-icon-256@2x.png:512" \
    "mac-icon-512@1x.png:512" \
    "mac-icon-512@2x.png:1024"
  do
    name="${pair%%:*}"
    px="${pair##*:}"
    sips -z "${px}" "${px}" "${SRC}" --out "${DEST_DIR}/${name}" >/dev/null
    echo "    ${name} (${px}x${px})"
  done
fi

echo "==> AppIcon.appiconset updated in ${DEST_DIR}."
