#!/bin/zsh
# Build Ditto and assemble a signed build/Ditto.app. Usage: scripts/bundle.sh [debug|release]
#
# macOS ties the microphone and "control this app" permissions to the app's signature. With an
# "Apple Development" certificate (or $DITTO_SIGN_IDENTITY) they survive rebuilds. Without one the
# app is signed ad hoc, and macOS may ask again after each build.
set -euo pipefail
cd "${0:A:h}/.."
CONFIG=${1:-release}
APP=build/Ditto.app
IDENTITY=${DITTO_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)}
# In the finished app, this folder is called "ditto": it would have your user name in it.
FLAGS=(-Xswiftc -file-prefix-map -Xswiftc "$PWD=ditto" -Xlinker -S)
[[ $CONFIG == release ]] || FLAGS=()
swift build -c "$CONFIG" --product DittoApp $FLAGS
swift build -c "$CONFIG" --product ditto-cli $FLAGS
BIN=$(swift build -c "$CONFIG" --show-bin-path)
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/DittoApp" "$APP/Contents/MacOS/Ditto"
cp "$BIN/ditto-cli" "$APP/Contents/MacOS/ditto-cli"
cp Bundle/Info.plist "$APP/Contents/Info.plist"
if [[ -n ${DITTO_VERSION:-} ]]; then  # from scripts/release.sh
  plutil -replace CFBundleShortVersionString -string "$DITTO_VERSION" "$APP/Contents/Info.plist"
  plutil -insert DittoRelease -bool true "$APP/Contents/Info.plist"
else  # the version that's being worked on
  plutil -replace CFBundleShortVersionString -string "$(sed -n 's/^## \([0-9.]*\).*/\1/p' CHANGELOG.md | head -1)" "$APP/Contents/Info.plist"
fi

# The icon, on the macOS icon grid (824 of 1024).
mkdir -p "$APP/Contents/Resources"
cp -R tools "$APP/Contents/Resources/tools"  # the trusted list
WORK=$(mktemp -d); mkdir "$WORK/AppIcon.iconset"
sips -z 824 824 Bundle/Assets/app-icon-1024.png --out "$WORK/tile.png" >/dev/null
sips --padToHeightWidth 1024 1024 "$WORK/tile.png" --out "$WORK/tile.png" >/dev/null
for s in 16 32 128 256 512; do
  sips -z $s $s "$WORK/tile.png" --out "$WORK/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$WORK/tile.png" --out "$WORK/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$WORK"

SIGN=(codesign --force --sign "${IDENTITY:--}" --timestamp=none)
[[ -z ${DITTO_KEYCHAIN:-} ]] || SIGN+=(--keychain "$DITTO_KEYCHAIN")
$SIGN "$APP/Contents/MacOS/ditto-cli"
$SIGN "$APP"
echo "Built $APP ($CONFIG)"
