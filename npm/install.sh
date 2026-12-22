#!/bin/sh
# Puts Ditto in Applications and opens it. Two ways to run it, for the same result:
#   npx ditto-voice
#   curl -fsSL https://raw.githubusercontent.com/dejesusbg/ditto/main/npm/install.sh | sh
# DITTO_APPS=<folder> installs somewhere else. DITTO_OPEN=no doesn't open it.
set -eu

main() {
  fail() { echo "✗ $1" >&2; exit 1; }
  registry=${DITTO_REGISTRY:-https://registry.npmjs.org}
  id=dev.ditto.voice

  [ "$(uname -s)" = Darwin ] || fail "Ditto is a Mac app."
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || fail "Ditto needs a Mac with an Apple chip."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || fail "Ditto needs macOS 26 or later. This Mac has $(sw_vers -productVersion)."

  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT

  # npx brings the app along. Without it, get the same package from npm and check it.
  new=
  case "$0" in
    */*) here=$(dirname "$(readlink -f "$0")"); if [ -d "$here/Ditto.app" ]; then new=$here/Ditto.app; fi ;;
  esac
  if [ -z "$new" ]; then
    echo "Downloading Ditto…"
    curl -fsSL "$registry/ditto-voice/latest" -o "$work/latest.json" || fail "Couldn't reach npm. Is this Mac online?"
    curl -fsSL "$(plutil -extract dist.tarball raw -o - "$work/latest.json")" -o "$work/ditto.tgz" || fail "The download failed."
    sum="sha512-$(openssl dgst -sha512 -binary "$work/ditto.tgz" | openssl base64 -A)"
    [ "$sum" = "$(plutil -extract dist.integrity raw -o - "$work/latest.json")" ] || fail "The download is damaged. Try again."
    tar -xzf "$work/ditto.tgz" -C "$work" package/Ditto.app
    new=$work/package/Ditto.app
  fi
  codesign --verify --strict --deep "$new" 2>/dev/null || fail "The app is damaged. Try again."

  apps=${DITTO_APPS:-/Applications}
  if [ ! -w "$apps" ]; then apps=$HOME/Applications; mkdir -p "$apps"; fi
  app=$apps/Ditto.app
  # There's another Mac app with this name. It stays where it is.
  if [ -e "$app" ] && [ "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist" 2>/dev/null)" != "$id" ]; then app="$apps/Ditto Voice.app"; fi

  pkill -f "^$app/Contents/MacOS/Ditto" 2>/dev/null || true
  # Copied beside the old one first, so a full disk doesn't leave the Mac without either.
  rm -rf "$app.new"
  /usr/bin/ditto "$new" "$app.new"
  rm -rf "$app"
  mv "$app.new" "$app"

  echo "✓ Ditto $(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist") is in $apps"
  if [ "${DITTO_OPEN:-yes}" = yes ]; then
    open "$app"
    echo "  Look at the bottom of your screen."
  fi
}

# Everything is in a function, so a download that stops halfway runs nothing.
main
