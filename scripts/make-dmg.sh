#!/bin/zsh
# Builds a release Notchy.app and packs it into a drag-to-install disk image.
#   scripts/make-dmg.sh                    writes ~/Desktop/NOTCHY-<version>.dmg
#   scripts/make-dmg.sh /path/to/out.dmg   writes there instead
set -e
cd "${0:A:h}/.."

scripts/bundle.sh
APP=.build/Notchy.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $APP/Contents/Info.plist)
OUT=${1:-$HOME/Desktop/NOTCHY-$VERSION.dmg}

# The image holds the app and a shortcut to /Applications, so installing is one drag.
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto $APP "$STAGE/Notchy.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$OUT"
hdiutil create -volname "NOTCHY $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$OUT" >/dev/null
echo "Created $OUT"
