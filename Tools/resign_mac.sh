#!/bin/bash
# Re-signs the Mac app that Xcode exported for App Store Connect, with a
# designated requirement that names the team instead of the certificate.
#
# Why: Xcode's export writes a requirement naming the certificate by its
# common name, "Apple Distribution: Jérémy Pichette (HG6KM3FS2W)". With the
# accented name, App Store Connect finds the app does not satisfy it
# (ITMS-90238). The team identifier is plain ASCII and holds the same.
#
# Usage: Tools/resign_mac.sh path/to/exported/OptiHoraire.pkg
# Needs, in the login keychain, an "Apple Distribution" certificate and a
# "Mac Installer Distribution" (3rd Party Mac Developer Installer) one.
set -euo pipefail

TEAM=HG6KM3FS2W
BUNDLE=ca.jeremypichette.optihoraire
PKG_IN=${1:?Chemin du .pkg exporté par Xcode}
OUT_DIR=$(dirname "$PKG_IN")/resigned
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

REQ="=designated => anchor apple generic and identifier \"$BUNDLE\" and certificate leaf[subject.OU] = \"$TEAM\" and certificate 1[field.1.2.840.113635.100.6.2.1] /* exists */"

identity() { # $1: certificate kind, $2: security policy
  security find-identity -v -p "$2" | grep "$1" | grep "($TEAM)" | head -1 | awk '{print $2}'
}
installer_name() {
  security find-identity -v -p basic | grep -E "(Mac Installer Distribution|3rd Party Mac Developer Installer).*\($TEAM\)" \
    | head -1 | sed -E 's/^[^"]*"(.*)"$/\1/'
}

APP_ID=$(identity "Apple Distribution" codesigning)
INSTALLER=$(installer_name)
[[ -n $APP_ID ]] || { echo "Aucun certificat « Apple Distribution » de l’équipe $TEAM dans le trousseau."; exit 1; }
[[ -n $INSTALLER ]] || { echo "Aucun certificat « Mac Installer Distribution » de l’équipe $TEAM dans le trousseau."; exit 1; }
echo "Signature de l’app : $APP_ID"
echo "Signature du paquet : $INSTALLER"

pkgutil --expand-full "$PKG_IN" "$WORK/pkg"
APP=$(find "$WORK/pkg" -name "OptiHoraire.app" -type d -prune | head -1)
[[ -n $APP ]] || { echo "OptiHoraire.app introuvable dans le paquet."; exit 1; }

codesign -d --entitlements - --xml "$APP" > "$WORK/entitlements.plist" 2>/dev/null

echo "== Avant : vérification de la signature d’Xcode =="
codesign --verify --strict -vv "$APP" 2>&1 || true

codesign --force --sign "$APP_ID" \
  --entitlements "$WORK/entitlements.plist" \
  --options runtime \
  --requirements "$REQ" \
  --generate-entitlement-der \
  --timestamp=none \
  "$APP"

echo "== Après =="
codesign -d -r- "$APP" 2>&1 | grep designated
codesign --verify --strict --deep -vv "$APP"

mkdir -p "$OUT_DIR"
PKG_OUT="$OUT_DIR/OptiHoraire.pkg"
productbuild --component "$APP" /Applications --sign "$INSTALLER" "$PKG_OUT"
pkgutil --check-signature "$PKG_OUT" | head -3
echo
echo "Prêt : $PKG_OUT"
echo "Envoyez-le avec l’app Transporter (glisser-déposer, puis Livrer)."
