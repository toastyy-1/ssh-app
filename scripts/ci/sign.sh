#!/bin/bash
# Signs an archive that was built without signing, and makes an .ipa file.
#
#   sign.sh certificate <Tern.xcarchive> <Tern.ipa>    SIGNING_CERT_P12_BASE64, SIGNING_CERT_PASSWORD,
#                                                      PROVISIONING_PROFILE_BASE64
#   sign.sh api-key     <Tern.xcarchive> <Tern.ipa>    ASC_KEY_P8, ASC_KEY_ID, ASC_ISSUER_ID, APPLE_TEAM_ID, DEVICE_UDIDS
#
# Both also need BUNDLE_ID and RUNNER_TEMP. This script runs no code from the archive.
# Secrets go only into $RUNNER_TEMP/signing, which it deletes at the end. The workflow deletes it again.
set -euo pipefail

mode=$1
archive=$2
ipa=$3
scripts=$(cd "$(dirname "$0")" && pwd)
work="$RUNNER_TEMP/signing"
keychain="$work/signing.keychain-db"
app="$archive/Products/Applications/Tern.app"

fail() {
  echo "::error::$1"
  exit 1
}

clean_up() {
  security delete-keychain "$keychain" 2>/dev/null || true
  rm -rf "$work"
}

# The account can have another identifier for the app than the project (repository variable BUNDLE_ID).
set_bundle_id() {
  plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$app/Info.plist"
  plutil -replace ApplicationProperties.CFBundleIdentifier -string "$BUNDLE_ID" "$archive/Info.plist"
}

decode_secret() { # <name of the variable> <file>
  (umask 077 && printf '%s' "${!1}" | tr -d '[:space:]' | base64 --decode > "$2") || fail "$1 is not base64."
}

import_p12() {
  security import "$1" -k "$keychain" -f pkcs12 -P "$SIGNING_CERT_PASSWORD" -T /usr/bin/codesign > /dev/null 2>&1
}

import_certificate() {
  local password
  password=$(openssl rand -hex 32)
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings -lut 3600 "$keychain"
  security unlock-keychain -p "$password" "$keychain"

  decode_secret SIGNING_CERT_P12_BASE64 "$work/certificate.p12"
  if ! import_p12 "$work/certificate.p12"; then
    # macOS cannot read some .p12 files that OpenSSL 3 made. Write the file again with the system's own openssl.
    # The private key goes through a pipe and is never on the disk without encryption.
    (
      umask 077
      export SIGNING_CERT_PASSWORD
      /usr/bin/openssl pkcs12 -in "$work/certificate.p12" -passin env:SIGNING_CERT_PASSWORD -nokeys \
        -out "$work/certificates.pem" 2>/dev/null
      /usr/bin/openssl pkcs12 -in "$work/certificate.p12" -passin env:SIGNING_CERT_PASSWORD -nocerts -nodes 2>/dev/null \
        | /usr/bin/openssl pkcs12 -export -in "$work/certificates.pem" -inkey /dev/stdin \
          -passout env:SIGNING_CERT_PASSWORD -out "$work/converted.p12" 2>/dev/null
    ) || fail "The certificate does not open. SIGNING_CERT_PASSWORD is wrong, or the file is not a .p12 file."
    import_p12 "$work/converted.p12" || fail "macOS cannot import the .p12 file."
  fi
  # Without this, codesign waits for a dialog that nobody can answer.
  security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" > /dev/null

  # codesign looks for the private key only in the keychains of the search list.
  local others=()
  while IFS= read -r line; do others+=("$line"); done \
    < <(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')
  security list-keychains -d user -s "$keychain" ${others[@]+"${others[@]}"}
}

# Finds the certificate in the keychain that the profile permits.
find_identity() { # <profile.plist>
  local available hash
  available=$(security find-identity -v -p codesigning "$keychain")
  while IFS= read -r hash; do
    if grep -q "$hash" <<< "$available"; then
      echo "$hash"
      return
    fi
  done < <(python3 "$scripts/signing.py" certificates "$1")
}

# From the inside to the outside: the signature of the app covers the signatures of its parts.
sign_app() { # <entitlements.plist> <arguments of codesign that select the identity>
  local entitlements=$1 item
  shift
  while IFS= read -r -d '' item; do
    codesign --force --timestamp=none "$@" "$item"
  done < <(find "$app" -mindepth 1 -depth \( -name '*.framework' -o -name '*.dylib' \) -print0)
  codesign --force --timestamp=none "$@" --generate-entitlement-der --entitlements "$entitlements" "$app"
}

sign_with_certificate() {
  local profile="$work/profile.plist" entitlements="$work/entitlements.plist" identity
  decode_secret PROVISIONING_PROFILE_BASE64 "$work/embedded.mobileprovision"
  security cms -D -i "$work/embedded.mobileprovision" -o "$profile" 2>/dev/null \
    || fail "PROVISIONING_PROFILE_BASE64 is not a .mobileprovision file."
  python3 "$scripts/signing.py" entitlements "$profile" "$BUNDLE_ID" "$entitlements"

  import_certificate
  identity=$(find_identity "$profile")
  [[ -n "$identity" ]] || fail "The .p12 file has no valid certificate with private key that the provisioning profile \
permits. The certificate is expired or revoked, or the profile was made for another certificate."

  # An extension needs its own profile. Tern has none, so one in the archive is an error.
  [[ ! -d "$app/PlugIns" && ! -d "$app/Extensions" && ! -d "$app/Watch" ]] || fail "The app contains an extension."

  cp "$work/embedded.mobileprovision" "$app/embedded.mobileprovision"
  chmod 644 "$app/embedded.mobileprovision" # decode_secret made the source private
  sign_app "$entitlements" --sign "$identity" --keychain "$keychain"

  mkdir -p "$work/ipa/Payload"
  ditto "$app" "$work/ipa/Payload/Tern.app"
  (cd "$work/ipa" && zip -qry "$work/Tern.ipa" Payload)
  mv "$work/Tern.ipa" "$ipa"
}

# Apple keeps the distribution certificate and its private key ("cloud-managed certificate"), so this pipeline has no
# signing key that could leak, and it does not use up the small number of certificates that a team can have.
sign_with_api_key() {
  local key="$work/AuthKey.p8" options="$work/options.plist" entitlements="$work/entitlements.plist"
  python3 "$scripts/asc.py" key-file "$key"
  python3 "$scripts/asc.py" prepare "$key"

  # A build without signing has no entitlements. This local signature gives the export the identifiers of the app.
  python3 "$scripts/signing.py" export-files "$APPLE_TEAM_ID" "$BUNDLE_ID" "$entitlements" "$options"
  sign_app "$entitlements" --sign -

  if ! xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" -exportOptionsPlist "$options" \
    -allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" \
    -authenticationKeyIssuerID "$ASC_ISSUER_ID" > "$work/export.log" 2>&1; then
    # Only the error lines, without anything that looks like a device identifier.
    grep -iE 'error:' "$work/export.log" | sort -u | head -20 \
      | sed -E -e 's/[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}/<device>/g' -e 's/[0-9A-Fa-f]{40}/<device>/g' || true
    if grep -q "Cloud signing permission error" "$work/export.log"; then
      fail "This API key cannot use Apple's cloud signing. It must be a team key with the role Admin. The role of a key \
cannot change, so make a new key, or use a certificate (Mode B). See docs/RELEASE.md."
    fi
    fail "Xcode could not sign the app. The lines above say why. See docs/RELEASE.md."
  fi
  mv "$work/export/"*.ipa "$ipa"
}

[[ "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || fail "BUNDLE_ID is not a bundle identifier."
[[ -d "$app" ]] || fail "The archive does not contain Tern.app."
trap clean_up EXIT
clean_up
mkdir -m 700 "$work"
set_bundle_id
case "$mode" in
  certificate) sign_with_certificate ;;
  api-key) sign_with_api_key ;;
  *) fail "Unknown mode $mode" ;;
esac
echo "Signed."
