#!/bin/bash
# Sign with a stable local identity. Ad-hoc signatures pin TCC grants to a
# cdhash, so Screen Recording permission stops matching after every rebuild.
set -euo pipefail

APP="${1:-}"
if [[ -z "$APP" || ! -d "$APP" ]]; then
  echo "usage: sign-app.sh /path/to/ScreenTranslator.app" >&2
  exit 1
fi

CERT_NAME="ScreenTranslator Local"
SUPPORT="${HOME}/Library/Application Support/ScreenTranslator"
KEYCHAIN="${SUPPORT}/signing.keychain-db"
PASSWORD_FILE="${SUPPORT}/signing-keychain-password"
mkdir -p "$SUPPORT"

if [[ ! -f "$PASSWORD_FILE" ]]; then
  openssl rand -base64 24 > "$PASSWORD_FILE"
  chmod 600 "$PASSWORD_FILE"
fi
PASSWORD="$(cat "$PASSWORD_FILE")"

unlock_keychain() {
  security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
}

identity_ready() {
  [[ -f "$KEYCHAIN" ]] || return 1
  unlock_keychain
  security find-identity -v -p codesigning "$KEYCHAIN" | grep -q "$CERT_NAME"
}

if ! identity_ready; then
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  cat > "$WORK/cert.cnf" << EOF
[ req ]
distinguished_name = req_dn
x509_extensions = codesign_ext
prompt = no
[ req_dn ]
CN = ${CERT_NAME}
[ codesign_ext ]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF
  openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cert.cnf"
  # Older PKCS#12 MAC so `security import` accepts the file.
  if ! openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -out "$WORK/cert.p12" -passout "pass:${PASSWORD}" -name "$CERT_NAME" -legacy; then
    openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
      -out "$WORK/cert.p12" -passout "pass:${PASSWORD}" -name "$CERT_NAME" \
      -macalg SHA1 -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES
  fi

  DEFAULT_KEYCHAIN="$(security default-keychain | tr -d '"' | xargs)"
  rm -f "$KEYCHAIN"
  security create-keychain -p "$PASSWORD" "$KEYCHAIN"
  security set-keychain-settings "$KEYCHAIN"
  if [[ -n "$DEFAULT_KEYCHAIN" ]]; then
    security default-keychain -s "$DEFAULT_KEYCHAIN"
  fi
  security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
  security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign -A
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASSWORD" "$KEYCHAIN" >/dev/null

  EXISTING=()
  while IFS= read -r line; do
    line="${line#\"}"
    line="${line%\"}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -n "$line" ]] && EXISTING+=("$line")
  done < <(security list-keychains -d user)
  FOUND=0
  for item in "${EXISTING[@]}"; do
    [[ "$item" == "$KEYCHAIN" ]] && FOUND=1
  done
  if [[ "$FOUND" -eq 0 ]]; then
    security list-keychains -d user -s "${EXISTING[@]}" "$KEYCHAIN"
  fi
  rm -rf "$WORK"
  trap - EXIT
fi

unlock_keychain
codesign --force --sign "$CERT_NAME" --keychain "$KEYCHAIN" \
  --identifier "com.screentranslator.app" "$APP"
codesign --verify --strict --verbose=2 "$APP"
echo "Signed $APP with ${CERT_NAME}"
codesign -d -r- "$APP"
