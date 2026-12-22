#!/bin/bash
# Checks a signed .ipa file before it is published. Stops with an error if one point is wrong.
#   verify-ipa.sh <Tern.ipa> <info.json>
# Needs BUNDLE_ID, VERSION, BUILD and RUNNER_TEMP; APPLE_TEAM_ID and DEVICE_UDIDS are checked if they are not empty.
set -euo pipefail

ipa=$1
info=$2
scripts=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "$RUNNER_TEMP/verify.XXXXXX")
trap 'rm -rf "$work"' EXIT

unzip -q "$ipa" -d "$work/ipa"
apps=("$work/ipa/Payload/"*.app)
[[ ${#apps[@]} -eq 1 && -d "${apps[0]}" ]] || { echo "::error::The file must contain exactly one app."; exit 1; }
app=${apps[0]}
program="$app/$(plutil -extract CFBundleExecutable raw -o - "$app/Info.plist")"

# The requirement means: the certificate chain ends at Apple's root. A self-made certificate fails here.
codesign --verify --deep --strict --verbose=2 -R='anchor apple generic' "$app"

cp "$app/Info.plist" "$work/Info.plist"
security cms -D -i "$app/embedded.mobileprovision" -o "$work/profile.plist"
codesign -d --entitlements - --xml "$app" > "$work/entitlements.plist" 2>/dev/null
codesign -d --extract-certificates="$work/certificate" "$app" 2>/dev/null
mv "$work/certificate0" "$work/certificate.der"
lipo -archs "$program" > "$work/archs.txt"
xcrun vtool -show-build "$program" | awk '$1 == "platform" { print $2 }' > "$work/platform.txt"

python3 "$scripts/signing.py" check "$work"
mv "$work/info.json" "$info"
