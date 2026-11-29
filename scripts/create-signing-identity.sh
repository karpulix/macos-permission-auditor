#!/usr/bin/env bash
# Creates the self-signed code-signing identity used for release builds and imports it into
# the login keychain. Run once per release machine. It is used only for this project's releases.
# In Keychain Access both the certificate and its private key are named
# "Permissions Auditor Release Signing (self-signed)", OU = github.com/karpulix/macos-permission-auditor.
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

NAME="${PA_SIGN_IDENTITY:-Permissions Auditor Release Signing (self-signed)}"
PROJECT_URL="github.com/karpulix/macos-permission-auditor"
KEYCHAIN="${PA_SIGN_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
DAYS=7300 # 20 years — the certificate must outlive every release signed with it

if security find-identity -p codesigning "$KEYCHAIN" | grep -qF "\"$NAME\""; then
  echo "Identity \"$NAME\" already exists in $KEYCHAIN:"
  security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\""
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -f "$WORK"/key.pem "$WORK"/cert.pem "$WORK"/cs.cnf "$WORK"/identity.p12; rmdir "$WORK"' EXIT

cat > "$WORK/cs.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
OU = $PROJECT_URL
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF

/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days "$DAYS" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cs.cnf" 2>/dev/null

# Import key + certificate as one PKCS#12 bundle so the private key gets the same name in the
# keychain (a bare PEM key would show up as an unnamed key). The bundle's password only protects
# this temporary file. -T lets codesign use the key without a confirmation dialog.
P12_PASS="$(/usr/bin/openssl rand -hex 16)"
export P12_PASS
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
  -out "$WORK/identity.p12" -passout env:P12_PASS
security import "$WORK/identity.p12" -k "$KEYCHAIN" -f pkcs12 -P "$P12_PASS" -T /usr/bin/codesign >/dev/null

# `security import` names every key "Imported Private Key"; give it the certificate's name so it
# can't be mistaken for junk in Keychain Access. Cosmetic — the identity works without it.
if ! swift -suppress-warnings "$(dirname "$0")/label-signing-key.swift" "$KEYCHAIN" "$NAME"; then
  echo "warning: couldn't rename the private key; it is listed as \"Imported Private Key\"" >&2
fi

echo
echo "Created code-signing identity:"
security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\""
cat <<MSG

"CSSMERR_TP_NOT_TRUSTED" is expected for a self-signed certificate; codesign still uses it.
The first signing may show a keychain prompt — choose "Always Allow".

Now back up the identity: Keychain Access → My Certificates → "$NAME"
→ Export… → .p12 with a strong password → store in your password manager.
MSG
