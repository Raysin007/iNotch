#!/usr/bin/env bash
# Builds the app bundle, ZIP and drag-to-Applications DMG for a release.
#
# Usage: Scripts/release.sh <version>        for example: Scripts/release.sh 0.1.0
#
# This script never tags, pushes or uploads anything. It only prepares the
# zip and prints the commands, so nothing leaves the machine by accident.
set -euo pipefail

if [[ $# -ne 1 || -z "$1" ]]; then
  echo "usage: $(basename "$0") <version>" >&2
  echo "example: $(basename "$0") 0.1.0" >&2
  exit 2
fi

version="$1"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][a-zA-Z0-9.-]+)?$ ]]; then
  echo "release.sh: expected a version such as 0.1.0 or 0.1.0-beta.1" >&2
  exit 2
fi
root="$(cd "$(dirname "$0")/.." && pwd)"
dist="$root/dist"
zip_name="iNotch-$version.zip"
dmg_name="iNotch-$version-$(uname -m).dmg"

echo "==> Building iNotch.app $version"
"$root/Scripts/bundle.sh" "$version"

if [[ ! -d "$dist/iNotch.app" ]]; then
  echo "release.sh: expected $dist/iNotch.app after bundle.sh, found nothing" >&2
  exit 1
fi

echo "==> Zipping"
cd "$dist"
rm -f "$zip_name"
# ditto keeps resource forks and the bundle layout intact; --keepParent puts
# iNotch.app at the top of the archive, which is what the Homebrew cask expects.
ditto -c -k --keepParent iNotch.app "$zip_name"

echo "==> Creating drag-to-Applications disk image"
staging="$(mktemp -d "${TMPDIR:-/tmp}/inotch-dmg.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
# ditto preserves bundle metadata and code signatures.
ditto "$dist/iNotch.app" "$staging/iNotch.app"
ln -s /Applications "$staging/Applications"
rm -f "$dist/$dmg_name"
hdiutil create -volname "iNotch" -srcfolder "$staging" -format UDZO "$dist/$dmg_name"

dmg_sha256="$(shasum -a 256 "$dmg_name" | awk '{print $1}')"
sha256="$(shasum -a 256 "$zip_name" | awk '{print $1}')"
size="$(du -h "$zip_name" | awk '{print $1}')"

cat <<EOF

Release files
  $dist/$zip_name  ($size)
  sha256: $sha256
  $dist/$dmg_name
  sha256: $dmg_sha256

Next steps (none of these ran yet)

  1. Make sure CHANGELOG.md has a dated [$version] section.

  2. Tag and push:
       git tag v$version
       git push origin main --tags

  3. Create the GitHub release with both files:
       gh release create v$version "$dist/$zip_name" "$dist/$dmg_name" --title "iNotch $version"

  4. In the homebrew-notch tap, edit Casks/notch.rb:
       version "$version"
       sha256 "$sha256"
     then commit and push the tap.

  5. Check it installs:
       brew update && brew upgrade --cask notch   (or brew install --cask notch)
       notch ping
EOF
