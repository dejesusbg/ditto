#!/bin/zsh
# Make a release: the signed app, packed for npm. Usage: scripts/release.sh <version> [--publish]
#
# Without --publish it only builds and checks build/npm/ditto-voice-<version>.tgz.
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
  npm whoami >/dev/null 2>&1 || fail "Sign in to npm first: npm login"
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

rm -rf build/npm; mkdir -p build/npm/package
cp npm/install.sh LICENSE README.md build/npm/package/
/usr/bin/ditto "$APP" build/npm/package/Ditto.app
sed "s/\"version\": \"0.0.0\"/\"version\": \"$VERSION\"/" npm/package.json > build/npm/package/package.json
(cd build/npm && npm pack ./package --silent >/dev/null)
TGZ=build/npm/ditto-voice-$VERSION.tgz

# npm leaves some files out. What comes back out has to be the same app.
CHECK=$(mktemp -d); tar -xzf "$TGZ" -C "$CHECK"
codesign --verify --strict --deep "$CHECK/package/Ditto.app" || fail "npm changed something in the app."
rm -rf "$CHECK"
echo "✓ $TGZ ($(du -h "$TGZ" | cut -f1 | tr -d ' '))"

if [[ $PUBLISH == --publish ]]; then
  npm publish "$TGZ" --access public
  git tag "v$VERSION" && git push origin "v$VERSION"
  gh release create "v$VERSION" "$TGZ" --title "Ditto $VERSION" --notes "$(awk "/^## $VERSION/{on=1;next} /^## /{on=0} on" CHANGELOG.md)"
fi
