#!/bin/zsh
# Make the key that signs releases, and a backup of it. See scripts/release.sh.
set -euo pipefail
NAME=${1:-Ditto Release}
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/conf" <<C
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$NAME
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
C
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 9000 -keyout "$WORK/key" -out "$WORK/cert" -config "$WORK/conf" 2>/dev/null
PASSWORD=$(/usr/bin/openssl rand -hex 16)
BACKUP=~/Desktop/"$NAME key.p12"
[[ ! -e $BACKUP ]] || { echo "✗ $BACKUP is already there" >&2; exit 1 }
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key" -in "$WORK/cert" -out "$BACKUP" -passout "pass:$PASSWORD" -name "$NAME"
chmod 600 "$BACKUP"
security import "$BACKUP" -P "$PASSWORD" -T /usr/bin/codesign >/dev/null
echo "✓ The key is in your login keychain. A backup is on your Desktop: $BACKUP"
echo "  Its password: $PASSWORD"
echo "  Put both in your password manager, then delete the file. Never put them in the repo."
