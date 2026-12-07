#!/bin/bash
# Builds Reel Plozz as one universal app (Apple silicon + Intel) and installs it in /Applications.
#   bash Tools/build.sh            build and install
#   bash Tools/build.sh --zip      also make dist/Reel-Plozz.zip for a GitHub release
# Needs Xcode, and Xcode signed in to the Apple ID of team 9U953J4FPN (its "Apple Development" certificate).
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$HOME/Developer/ReelPlozzMac"

[[ -f "$WORK/vendor/ffmpeg/universal/lib/libavcodec.a" ]] || bash Tools/build-ffmpeg.sh

XCODEGEN="$(command -v xcodegen || true)"
if [[ -z "$XCODEGEN" ]]; then
    XCODEGEN="$WORK/bin/xcodegen/bin/xcodegen"
    if [[ ! -x "$XCODEGEN" ]]; then
        T="$(mktemp -d)"
        curl -L --fail -sS -o "$T/xcodegen.zip" https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip
        mkdir -p "$WORK/bin" && ditto -x -k "$T/xcodegen.zip" "$WORK/bin/"
    fi
fi
"$XCODEGEN" generate --quiet

xcodebuild -project ReelPlozz.xcodeproj -scheme ReelPlozz -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$WORK/dd" build | grep -E "error:|BUILD" || true
APP="$WORK/dd/Build/Products/Release/Reel Plozz.app"
lipo -info "$APP/Contents/MacOS/Reel Plozz"

osascript -e 'quit app "Reel Plozz"' 2>/dev/null || true
rm -rf "/Applications/Reel Plozz.app"
ditto "$APP" "/Applications/Reel Plozz.app"
echo "Installed /Applications/Reel Plozz.app"

if [[ "${1:-}" == "--zip" ]]; then
    mkdir -p dist && rm -f dist/Reel-Plozz.zip
    ditto -c -k --keepParent "$APP" dist/Reel-Plozz.zip
    echo "Made dist/Reel-Plozz.zip"
fi
