#!/bin/zsh
# Make a release: the signed app, packed for GitHub. Usage: scripts/release.sh <version> [--publish]
#
# Without --publish it only builds and checks what goes in one, in build/release: the packed app, and
# latest.json, which tells install.sh and installed copies which version it is and what its checksum has to be.
#
# Every release is signed with one key, "Ditto Release", made here the first time. macOS remembers
# permissions by that key, and installed copies only accept an update that has it. Keep a backup: without
# it, everybody has to install Ditto again and give the permissions again.
set -euo pipefail
cd "${0:A:h}/.."
fail() { echo "✗ $1" >&2; exit 1 }
VERSION=${1:-}; [[ $VERSION =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || fail "Usage: scripts/release.sh <version, like 0.2.0> [--publish]"
PUBLISH=${2:-}
NAME="Ditto Release"
KEYCHAIN=(${DITTO_KEYCHAIN:+$DITTO_KEYCHAIN})  # another keychain, for trying this out

if [[ $PUBLISH == --publish ]]; then
  [[ -z $(git status --porcelain) ]] || fail "Commit your changes first."
  grep -q "^## $VERSION" CHANGELOG.md || fail "CHANGELOG.md says nothing about $VERSION."
  gh auth status >/dev/null 2>&1 || fail "Sign in to GitHub first: gh auth login"
  git fetch -q origin main --tags
  [[ $(git rev-parse HEAD) == $(git rev-parse origin/main) ]] || fail "Push main first, so the release is what's on GitHub."
  [[ -z $(git tag -l "v$VERSION") ]] || fail "There's a $VERSION already."
fi

if ! security find-certificate -c "$NAME" $KEYCHAIN >/dev/null 2>&1; then
  echo "There's no \"$NAME\" key on this Mac. Making one is only for a first release: with a new key,"
  echo "copies that people already have can't update."
  read -q "?Make it? y/n " || fail "Left alone."; echo
  scripts/release-key.sh "$NAME"
fi
IDENTITY=$(security find-certificate -c "$NAME" -Z $KEYCHAIN | sed -n 's/^SHA-1 hash: //p' | head -1)

swift test 2>&1 | grep -E "Test run|✘" || fail "The tests didn't run."
swift test >/dev/null 2>&1 || fail "The tests failed."
DITTO_SIGN_IDENTITY=$IDENTITY DITTO_VERSION=$VERSION scripts/bundle.sh release

APP=build/Ditto.app
! grep -rqa "$HOME" "$APP" || fail "The app has this Mac's user name in it: $(grep -rla "$HOME" "$APP" | head -3)"
codesign --verify --strict --deep "$APP" || fail "The signature is broken."

OUT=build/release
rm -rf "$OUT"; mkdir -p "$OUT"
COPYFILE_DISABLE=1 tar -czf "$OUT/Ditto.tgz" -C build Ditto.app
SUM=$(shasum -a 256 "$OUT/Ditto.tgz" | cut -d' ' -f1)
echo "{\"version\": \"$VERSION\", \"sha256\": \"$SUM\"}" > "$OUT/latest.json"

# What comes back out has to be the same app.
CHECK=$(mktemp -d); tar -xzf "$OUT/Ditto.tgz" -C "$CHECK"
codesign --verify --strict --deep "$CHECK/Ditto.app" || fail "Packing changed something in the app."
rm -rf "$CHECK"
echo "✓ $OUT/Ditto.tgz ($(du -h "$OUT/Ditto.tgz" | cut -f1 | tr -d ' '))"

if [[ $PUBLISH == --publish ]]; then
  NEWS=$(awk "/^## $VERSION/{on=1;next} /^## /{on=0} on" CHANGELOG.md)
  # gh shows it to people only once both files are there.
  gh release create "v$VERSION" "$OUT/Ditto.tgz" "$OUT/latest.json" --target "$(git rev-parse HEAD)" --latest --title "Ditto $VERSION" --notes "$NEWS

To install it, paste this in Terminal. macOS blocks the file below if you download it in a browser.

\`\`\`sh
curl -fsSL https://raw.githubusercontent.com/dejesusbg/ditto/main/install.sh | sh
\`\`\`"
  git fetch -q origin --tags
  # It's on GitHub now. Left here, this copy shows up in Spotlight as a second Ditto.
  rm -rf "$APP"
fi
