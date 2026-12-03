#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="${OMNIKIT_LOCAL_CERT_NAME:-OmniKit Local Dev}"
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"

if [[ "${1:-}" == "--check" ]]; then
  if security find-identity -v -p codesigning 2>/dev/null | grep -F "$CERT_NAME" >/dev/null 2>&1; then
    echo "FOUND: $CERT_NAME"
    exit 0
  else
    echo "MISSING: $CERT_NAME"
    exit 1
  fi
fi

if security find-identity -v -p codesigning 2>/dev/null | grep -F "$CERT_NAME" >/dev/null 2>&1; then
  echo "==> Code-signing certificate \"$CERT_NAME\" already exists in your login keychain."
  echo "    scripts/build_app.sh will use it automatically to preserve TCC permissions across rebuilds."
  exit 0
fi

if ! command -v openssl >/dev/null 2>&1; then
  echo "Error: openssl is required to generate a self-signed certificate." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d /tmp/omnikit_codesign.XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT

OPENSSL_CFG="$TMP_DIR/codesign.cnf"
KEY_PEM="$TMP_DIR/key.pem"
CERT_PEM="$TMP_DIR/cert.pem"
P12_FILE="$TMP_DIR/cert.p12"
P12_PASS="omnikit-local-dev"

cat > "$OPENSSL_CFG" << EOF
[req]
distinguished_name = req_distinguished_name
x509_extensions = codesign_ext
prompt = no

[req_distinguished_name]
CN = ${CERT_NAME}
O = OmniKit Open Source
OU = Local Development

[codesign_ext]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

echo "==> Generating 10-year self-signed Code Signing certificate \"$CERT_NAME\" (\$0 cost)..."
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$KEY_PEM" \
  -out "$CERT_PEM" \
  -days 3650 \
  -config "$OPENSSL_CFG" >/dev/null 2>&1

openssl pkcs12 -export \
  -inkey "$KEY_PEM" \
  -in "$CERT_PEM" \
  -out "$P12_FILE" \
  -name "$CERT_NAME" \
  -passout "pass:${P12_PASS}" >/dev/null 2>&1

echo "==> Importing certificate into login keychain (macOS may prompt for your login password)..."
security import "$P12_FILE" \
  -k "$KEYCHAIN" \
  -P "$P12_PASS" \
  -T /usr/bin/codesign \
  -T /usr/bin/security

echo "==> Marking certificate as trusted for code signing..."
security add-trusted-cert \
  -d -r trustRoot \
  -p codeSign \
  -k "$KEYCHAIN" \
  "$CERT_PEM"

if security find-identity -v -p codesigning 2>/dev/null | grep -F "$CERT_NAME" >/dev/null 2>&1; then
  echo "==> Success! \"$CERT_NAME\" is ready."
  echo "    Future runs of \"bash scripts/build_app.sh\" will auto-sign with it so macOS preserves Screen Recording / Accessibility permissions."
else
  echo "Warning: Certificate imported, but codesign trust may still need confirmation in Keychain Access.app." >&2
  echo "Open Keychain Access -> login -> \"$CERT_NAME\" -> Trust -> Code Signing -> Always Trust." >&2
fi
