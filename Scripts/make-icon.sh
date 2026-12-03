#!/usr/bin/env bash
# Builds the app icon from a 1024 x 1024 design.
#
#   Scripts/make-icon.sh path/to/design.png
#
# Writes Resources/AppIcon.png (the clean 1024 px icon on transparency) and
# Resources/AppIcon.icns (every size macOS asks for). Scripts/bundle.sh copies
# the .icns into the app. Commit both files after running this.
set -euo pipefail

if [[ $# -ne 1 || ! -f "$1" ]]; then
    echo "usage: Scripts/make-icon.sh <design.png>" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "==> Cutting the icon out of its background"
swift "$ROOT/Scripts/make-icon.swift" "$1" "$ROOT/Resources/AppIcon.png"

# iconutil wants a folder named *.iconset with these exact file names.
# https://developer.apple.com/library/archive/documentation/GraphicsAnimation/Conceptual/HighResolutionOSX/Optimizing/Optimizing.html
echo "==> Making every size"
SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ROOT/Resources/AppIcon.png" --out "$SET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$ROOT/Resources/AppIcon.png" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done

iconutil -c icns "$SET" -o "$ROOT/Resources/AppIcon.icns"
echo "==> Wrote Resources/AppIcon.png and Resources/AppIcon.icns"
