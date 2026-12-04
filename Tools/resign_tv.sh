#!/bin/bash
# Re-signs the Apple TV app that the CI exported for App Store Connect, with a
# designated requirement that names the team instead of the certificate.
#
# Why: same cause as Tools/resign_mac.sh. The export names the certificate by
# its accented common name, and App Store Connect rejects the upload
# (90035 "Code failed to satisfy specified code requirement(s)").
#
# Usage: Tools/resign_tv.sh path/to/exported/OptiHoraire.ipa
# (the .ipa inside the "OptiHoraire-OptiHoraireTV-<n>" artifact of the
# Build run). Needs an "Apple Distribution" certificate of the team in the
# login keychain.
set -euo pipefail

TEAM=HG6KM3FS2W
BUNDLE=ca.jeremypichette.optihoraire
IPA_IN=${1:?Chemin du .ipa exporté}
OUT_DIR=$(cd "$(dirname "$IPA_IN")" && pwd)/resigned
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

REQ="=designated => anchor apple generic and identifier \"$BUNDLE\" and certificate leaf[subject.OU] = \"$TEAM\" and certificate 1[field.1.2.840.113635.100.6.2.1] /* exists */"

APP_ID=$(security find-identity -v -p codesigning | grep "Apple Distribution" | grep "($TEAM)" | head -1 | awk '{print $2}')
[[ -n $APP_ID ]] || { echo "Aucun certificat « Apple Distribution » de l’équipe $TEAM dans le trousseau."; exit 1; }
echo "Signature de l’app : $APP_ID"

ditto -x -k "$IPA_IN" "$WORK/ipa"
APP=$(find "$WORK/ipa/Payload" -maxdepth 1 -name "*.app" -type d | head -1)
[[ -n $APP ]] || { echo "Aucune app dans Payload/."; exit 1; }

codesign -d --entitlements - --xml "$APP" > "$WORK/entitlements.plist" 2>/dev/null

echo "== Avant =="
codesign -d -r- "$APP" 2>&1 | grep designated || true

codesign --force --sign "$APP_ID" \
  --entitlements "$WORK/entitlements.plist" \
  --requirements "$REQ" \
  --generate-entitlement-der \
  --timestamp=none \
  "$APP"

echo "== Après =="
codesign -d -r- "$APP" 2>&1 | grep designated
codesign --verify --strict --deep -vv "$APP"

mkdir -p "$OUT_DIR"
IPA_OUT="$OUT_DIR/$(basename "$IPA_IN")"
rm -f "$IPA_OUT"
(cd "$WORK/ipa" && ditto -c -k --sequesterRsrc --keepParent Payload "$IPA_OUT") 2>/dev/null || (cd "$WORK/ipa" && zip -qry "$IPA_OUT" .)
echo
echo "Prêt : $IPA_OUT"
echo "Envoyez-le avec l’app Transporter (glisser-déposer, puis Livrer)."
