#!/bin/sh
# Installs Perch from the latest release, without the browser download.
#
#   curl -fsSL https://raw.githubusercontent.com/NSTKrishna/perch./main/scripts/install.sh | sh
#
# Perch is not notarized by Apple yet, so a copy downloaded in a browser is stopped by
# macOS on first launch. A file fetched by curl is not marked as a browser download, so
# the copy this script installs opens normally. Read the script before you run it.
#
#   PERCH_DMG_URL       where to fetch the disk image (default: the latest GitHub release)
#   PERCH_INSTALL_DIR   where Perch.app goes (default: /Applications, else ~/Applications)
#   PERCH_NO_OPEN=1     install only, do not launch
set -eu

URL=${PERCH_DMG_URL:-https://github.com/NSTKrishna/perch./releases/latest/download/Perch.dmg}
MIN_MACOS=26

fail() { echo "perch: $1" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || fail "Perch runs on macOS only."
[ "$(uname -m)" = arm64 ] || fail "Perch needs a Mac with Apple silicon."
MAJOR=$(sw_vers -productVersion | cut -d. -f1)
[ "$MAJOR" -ge "$MIN_MACOS" ] || fail "Perch needs macOS $MIN_MACOS or later. This Mac has $(sw_vers -productVersion)."

if [ -n "${PERCH_INSTALL_DIR:-}" ]; then
  DEST=$PERCH_INSTALL_DIR
elif [ -w /Applications ]; then
  DEST=/Applications
else
  DEST=$HOME/Applications
fi
mkdir -p "$DEST"

WORK=$(mktemp -d)
MOUNT=$WORK/volume
cleanup() {
  [ -d "$MOUNT" ] && hdiutil detach "$MOUNT" -quiet 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

echo "Downloading Perch..."
curl -fL --progress-bar -o "$WORK/Perch.dmg" "$URL" || fail "The download failed: $URL"

hdiutil attach "$WORK/Perch.dmg" -nobrowse -readonly -quiet -mountpoint "$MOUNT" \
  || fail "The downloaded disk image would not open."
[ -d "$MOUNT/Perch.app" ] || fail "The disk image has no Perch.app in it."

# Copy beside the destination first, so a failed copy never leaves half an app in place.
rm -rf "$DEST/.Perch.app.new"
ditto "$MOUNT/Perch.app" "$DEST/.Perch.app.new"
rm -rf "$DEST/Perch.app"
mv "$DEST/.Perch.app.new" "$DEST/Perch.app"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$DEST/Perch.app/Contents/Info.plist" 2>/dev/null || echo "")
echo "Installed Perch $VERSION in $DEST."

if [ "${PERCH_NO_OPEN:-}" = 1 ]; then
  exit 0
fi
if pgrep -xq Perch; then
  echo "Perch is already running. Quit it and open it again to use this copy."
else
  open "$DEST/Perch.app"
  echo "Perch is open. Rest the pointer on the notch."
fi
