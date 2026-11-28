#!/usr/bin/env bash
# Creates the self-signed code-signing identity used for release builds and imports it into
# the login keychain. Run once per release machine.
#
# Why a stable identity matters: macOS ties the Full Disk Access grant to the app's
# designated requirement. For a self-signed app that is "bundle id + certificate hash", so
# every release must be signed with the SAME certificate — otherwise users would have to
# re-grant Full Disk Access after each `brew upgrade`.
#
# Keep the private key safe and backed up (Keychain Access → right-click the identity →
# Export → .p12 with a strong password, store it in your password manager). Anyone holding
# this key can sign a binary that inherits the Full Disk Access users granted to the app.
set -euo pipefail

NAME="${PA_SIGN_IDENTITY:-Permissions Auditor (self-signed)}"
KEYCHAIN="${PA_SIGN_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
DAYS=7300 # 20 years — the certificate must outlive every release signed with it

if security find-identity -p codesigning "$KEYCHAIN" | grep -qF "\"$NAME\""; then
  echo "Identity \"$NAME\" already exists in $KEYCHAIN:"
  security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\""
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -f "$WORK"/key.pem "$WORK"/cert.pem "$WORK"/cs.cnf; rmdir "$WORK"' EXIT

cat > "$WORK/cs.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF

/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days "$DAYS" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cs.cnf" 2>/dev/null

# -T lets codesign use the key without a confirmation dialog.
security import "$WORK/key.pem" -k "$KEYCHAIN" -t priv -T /usr/bin/codesign
security import "$WORK/cert.pem" -k "$KEYCHAIN"

echo
echo "Created code-signing identity:"
security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\""
cat <<MSG

"CSSMERR_TP_NOT_TRUSTED" is expected for a self-signed certificate; codesign still uses it.
The first signing may show a keychain prompt — choose "Always Allow".

Now back up the identity: Keychain Access → My Certificates → "$NAME"
→ Export… → .p12 with a strong password → store in your password manager.
MSG
