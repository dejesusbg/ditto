#!/bin/sh
# Puts Ditto in Applications and opens it:
#   curl -fsSL https://raw.githubusercontent.com/dejesusbg/ditto/main/install.sh | sh
# DITTO_APPS=<folder> installs somewhere else. DITTO_OPEN=no doesn't open it.
set -eu

main() {
  fail() { echo "✗ $1" >&2; exit 1; }
  releases=${DITTO_RELEASES:-https://github.com/dejesusbg/ditto/releases}
  id=dev.ditto.voice

  [ "$(uname -s)" = Darwin ] || fail "Ditto is a Mac app."
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || fail "Ditto needs a Mac with an Apple chip."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || fail "Ditto needs macOS 26 or later. This Mac has $(sw_vers -productVersion)."

  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT

  echo "Downloading Ditto…"
  curl -fsSL "$releases/latest/download/latest.json" -o "$work/latest.json" || fail "Couldn't get Ditto from GitHub. Is this Mac online?"
  version=$(plutil -extract version raw -o - "$work/latest.json" 2>/dev/null) || fail "GitHub's answer can't be read. Try again."
  curl -fsSL "$releases/download/v$version/Ditto.tgz" -o "$work/ditto.tgz" || fail "The download failed. Try again."
  [ "$(shasum -a 256 "$work/ditto.tgz" | cut -d' ' -f1)" = "$(plutil -extract sha256 raw -o - "$work/latest.json")" ] || fail "The download is damaged. Try again."
  tar -xzf "$work/ditto.tgz" -C "$work" Ditto.app
  new=$work/Ditto.app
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
