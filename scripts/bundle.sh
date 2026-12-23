#!/bin/zsh
# Builds Perch and wraps it in .build/Perch.app (no Xcode needed: Command Line Tools suffice).
# (The Swift package and its modules keep their original name, Notchy.)
#   scripts/bundle.sh            release build
#   scripts/bundle.sh debug      debug build
#   scripts/bundle.sh --open     build, then quit any running copy and launch the new one
set -e
cd "${0:A:h}/.."

CONFIG=release
OPEN=0
for arg in "$@"; do
  case $arg in
    debug) CONFIG=debug ;;
    --open) OPEN=1 ;;
    *) echo "unknown argument: $arg" >&2; exit 64 ;;
  esac
done

swift build -c $CONFIG --product Notchy
BIN="$(swift build -c $CONFIG --show-bin-path)/Notchy"

APP=.build/Perch.app
rm -rf $APP .build/Notchy.app
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp "$BIN" $APP/Contents/MacOS/Perch
cp Resources/AppIcon.icns $APP/Contents/Resources/AppIcon.icns

cat > $APP/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Perch</string>
  <key>CFBundleDisplayName</key><string>Perch</string>
  <!-- Kept from when the app was called NOTCHY, so settings, drafts and history carry over. -->
  <key>CFBundleIdentifier</key><string>dev.notchy.Notchy</string>
  <key>CFBundleExecutable</key><string>Perch</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.2.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Perch listens only while its mic button or a call is on, to turn what you say into your message.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Perch turns what you say into text on this Mac.</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Files under ~/Desktop pick up extended attributes (e.g. from iCloud sync) that codesign rejects,
# sometimes again between clearing and signing; clear and retry a few times.
for attempt in 1 2 3 4 5; do
  xattr -cr $APP
  codesign --force --sign - $APP 2>/dev/null && break
  (( attempt == 5 )) && { echo "codesign failed" >&2; exit 1; }
  sleep 0.3
done
echo "Built $APP ($CONFIG)"

if (( OPEN )); then
  pkill -x Perch 2>/dev/null || true
  pkill -x Notchy 2>/dev/null || true
  # `open` on an app that is still quitting brings that one forward and starts nothing.
  for _ in {1..50}; do pgrep -x Perch >/dev/null || break; sleep 0.1; done
  open $APP
fi
