#!/usr/bin/env bash
#
# Builds dist/iNotch.app from the SwiftPM products.
#
# Usage: Scripts/bundle.sh [version]
#        VERSION=0.2.0 Scripts/bundle.sh
#
# A bundle is needed for three things that a bare `swift run` binary cannot do:
# calendar access (EventKit only prompts when Info.plist carries the usage
# description), the notch:// URL scheme, and a stable identity for the
# permission prompts. The bundle id com.notchapp.Notch is a placeholder, set in
# Resources/Info.plist.
#
# The app is ad hoc signed (`codesign --sign -`). On macOS 26 a completely
# unsigned app is refused everywhere, while an ad hoc signed one can be allowed
# from System Settings > Privacy & Security (research note 10).

set -euo pipefail

VERSION="${1:-${VERSION:-0.1.0}}"

# Resolve the repository root from this script's own location, so the script
# works from any current directory.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

APP="$ROOT/dist/iNotch.app"
LEGACY_APP="$ROOT/dist/Notch.app"
CONTENTS="$APP/Contents"
TEMPLATE="$ROOT/Resources/Info.plist"

if [[ ! -f "$TEMPLATE" ]]; then
    echo "error: $TEMPLATE is missing" >&2
    exit 1
fi

echo "==> Building release binaries"
swift build -c release --product NotchApp
swift build -c release --product notch

BIN_DIR="$(swift build -c release --show-bin-path)"
if [[ ! -x "$BIN_DIR/NotchApp" || ! -x "$BIN_DIR/notch" ]]; then
    echo "error: expected $BIN_DIR/NotchApp and $BIN_DIR/notch after the build" >&2
    exit 1
fi

echo "==> Assembling $APP"
rm -rf "$APP" "$LEGACY_APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Helpers" "$CONTENTS/Resources"

# Third party notices. SwiftTerm (MIT) is linked into the app, and the MIT
# licence asks that its copyright notice ship with every copy.
mkdir -p "$CONTENTS/Resources/ThirdPartyLicenses"
cp "$ROOT/.build/checkouts/SwiftTerm/LICENSE" "$CONTENTS/Resources/ThirdPartyLicenses/SwiftTerm.txt"

# The app icon, made from the design by Scripts/make-icon.sh.
cp "$ROOT/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"

cp "$BIN_DIR/NotchApp" "$CONTENTS/MacOS/NotchApp"
cp "$BIN_DIR/notch" "$CONTENTS/Helpers/notch"
chmod +x "$CONTENTS/MacOS/NotchApp" "$CONTENTS/Helpers/notch"

# Fill in the version. sed reads the template and writes the real plist.
sed "s/__VERSION__/$VERSION/g" "$TEMPLATE" > "$CONTENTS/Info.plist"
printf 'APPL????' > "$CONTENTS/PkgInfo"

echo "==> Checking Info.plist"
plutil -lint "$CONTENTS/Info.plist"

echo "==> Signing (ad hoc)"
# The helper first, then the whole bundle. --deep also covers Contents/Helpers,
# but signing the helper on its own keeps the order explicit.
codesign --force --sign - "$CONTENTS/Helpers/notch"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

cat <<EOF

Built $APP (version $VERSION)

Run it:
    open "$APP"

Put the CLI on your PATH (pick the folder that is already on it):
    ln -sf "$APP/Contents/Helpers/notch" /opt/homebrew/bin/notch
    ln -sf "$APP/Contents/Helpers/notch" /usr/local/bin/notch

Note: the app is ad hoc signed, so every rebuild gets a new identity and macOS
forgets the permissions you granted (Calendars, Automation). Grant them again
in System Settings > Privacy & Security after rebuilding.
EOF
