#!/bin/bash
# Re-signs an iPhone/iPad/Watch, Apple TV or Apple Vision Pro app that Xcode
# exported for App Store Connect, with designated requirements that name the
# team instead of the certificate.
#
# Why: same cause as Tools/resign_mac.sh. The export names the certificate by
# its accented common name, "Apple Distribution: Jérémy Pichette (…)", and App
# Store Connect rejects the upload (90035 "Code failed to satisfy specified
# code requirement(s)"). The team identifier is plain ASCII and holds the same.
#
# Every bundle inside (widgets, the Watch app, frameworks) is re-signed too,
# innermost first, each with its own identifier and entitlements. The
# provisioning profiles the export embedded are kept.
#
# Usage: Tools/resign_ipa.sh path/to/exported/OptiHoraire.ipa [out.ipa]
# Needs an "Apple Distribution" certificate of the team in a keychain on the
# search list (the login keychain on a Mac).
set -euo pipefail

TEAM=HG6KM3FS2W
IPA_IN=${1:?Chemin du .ipa exporté}
OUT_DIR=$(cd "$(dirname "$IPA_IN")" && pwd)/resigned
IPA_OUT=${2:-$OUT_DIR/$(basename "$IPA_IN")}
[[ $IPA_OUT = /* ]] || IPA_OUT=$PWD/$IPA_OUT
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

requirement() { # $1: bundle identifier
  echo "=designated => anchor apple generic and identifier \"$1\" and certificate leaf[subject.OU] = \"$TEAM\" and certificate 1[field.1.2.840.113635.100.6.2.1] /* exists */"
}

APP_ID=$(security find-identity -v -p codesigning | grep "Apple Distribution" | grep "($TEAM)" | head -1 | awk '{print $2}')
[[ -n $APP_ID ]] || { echo "Aucun certificat « Apple Distribution » de l’équipe $TEAM dans le trousseau."; exit 1; }
echo "Signature : $APP_ID"

ditto -x -k "$IPA_IN" "$WORK/ipa"
[[ -d $WORK/ipa/Payload ]] || { echo "Pas de dossier Payload dans $IPA_IN."; exit 1; }

# Innermost bundles first: a bundle's signature seals the ones inside it.
BUNDLES=()
while IFS= read -r line; do BUNDLES+=("${line#* }"); done < <(
  find "$WORK/ipa/Payload" \( -name "*.app" -o -name "*.appex" -o -name "*.framework" \) -type d \
    | awk -F/ '{print NF" "$0}' | sort -rn
)
[[ ${#BUNDLES[@]} -gt 0 ]] || { echo "Aucune app dans Payload/."; exit 1; }

for bundle in "${BUNDLES[@]}"; do
  plist="$bundle/Info.plist"
  [[ -f $plist ]] || continue
  id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$plist")
  args=(--force --sign "$APP_ID" --requirements "$(requirement "$id")" --timestamp=none)
  rm -f "$WORK/entitlements.plist"
  if [[ $bundle != *.framework ]]; then
    codesign -d --entitlements - --xml "$bundle" > "$WORK/entitlements.plist" 2>/dev/null || true
    if [[ -s $WORK/entitlements.plist ]]; then
      args+=(--entitlements "$WORK/entitlements.plist" --generate-entitlement-der)
    fi
  fi
  codesign "${args[@]}" "$bundle"
  echo "  re-signé : ${bundle#"$WORK/ipa/"} ($id)"
done

APP=$(find "$WORK/ipa/Payload" -maxdepth 1 -name "*.app" -type d | head -1)
echo "== Vérification =="
codesign -d -r- "$APP" 2>&1 | grep designated
codesign --verify --strict --deep -vv "$APP"

mkdir -p "$(dirname "$IPA_OUT")"
rm -f "$IPA_OUT"
(cd "$WORK/ipa" && zip -qry "$IPA_OUT" .)
echo
echo "Prêt : $IPA_OUT"
echo "Envoyez-le avec l’app Transporter (glisser-déposer, puis Livrer)."
