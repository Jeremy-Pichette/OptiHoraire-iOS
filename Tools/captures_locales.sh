#!/bin/bash
# Captures d’écran App Store, sur ton Mac, dans les deux langues.
#
# Fait la même chose que .github/workflows/screenshots.yml, sans attendre
# les machines de GitHub, et permet de plier l’iPhone Duo à la main.
#
# Usage (depuis la racine du dépôt) :
#   Tools/captures_locales.sh                  tout
#   Tools/captures_locales.sh mac iphone-duo   seulement ces appareils
#
# Appareils : iphone-69 iphone-63 ipad-13 vision-pro apple-tv apple-watch
#             mac iphone-duo   (apple-tv et apple-watch réutilisent les
#             données d’exemple produites par iphone-69, fait au besoin)
#
# Variables facultatives :
#   LANGUES="fr-CA en-US"   langues à capturer
#   HORLOGE=0               garder la date du jour (par défaut, l’horloge du
#                           Mac est réglée au mercredi 9 décembre 2026, 10 h,
#                           heure de l’Est, puis remise à l’heure à la fin)
#   XCODE27=/Applications/Xcode-beta.app   Xcode qui a le simulateur iPhone Duo
#
# Résultat : « Captures App Store/<langue>/<appareil>/ » à la racine du dépôt,
# aux tailles exigées par App Store Connect, plus « Mac (mise en page) ».
#
# Besoin : Xcode 26.6 (xcode-select), Homebrew ; Xcode 27.1 pour l’iPhone Duo.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
RACINE=$PWD
TRAVAIL="$RACINE/build/captures-locales"
BRUT="$TRAVAIL/brut"
SORTIE="$RACINE/Captures App Store"
BUNDLE_ID=${BUNDLE_ID:-ca.jeremypichette.optihoraire}
LANGUES=${LANGUES:-"fr-CA en-US"}
HORLOGE=${HORLOGE:-1}
DATE_UTC="120915002026.00"   # MMDDhhmmCCYY.ss : 9 décembre 2026, 15 h UTC = 10 h à Montréal

if [ $# -gt 0 ]; then DEMANDE=" $* "; else DEMANDE=" iphone-69 iphone-63 ipad-13 vision-pro apple-tv apple-watch mac iphone-duo "; fi
voulu() { [[ $DEMANDE == *" $1 "* ]]; }

etape() { printf '\n\033[1;34m== %s\033[0m\n' "$*"; }
note() { printf '\033[33m%s\033[0m\n' "$*" >&2; }
langue_test() { [[ $1 == fr* ]] && echo fr || echo en; }
region_test() { [[ $1 == fr* ]] && echo CA || echo US; }
locale_app() { [[ $1 == fr* ]] && echo fr_CA || echo en_US; }
beautify() { if command -v xcbeautify >/dev/null; then xcbeautify --quiet; else cat; fi; }

# ---------------------------------------------------------------- préparation
etape "Préparation"
command -v brew >/dev/null || { echo "Homebrew est requis : https://brew.sh"; exit 1; }
for outil in xcodegen xcbeautify jq; do
  command -v $outil >/dev/null || brew install $outil
done
xcodebuild -version | head -1
mkdir -p "$TRAVAIL" "$BRUT"
if [ ! -x "$TRAVAIL/venv/bin/python" ]; then
  python3 -m venv "$TRAVAIL/venv" && "$TRAVAIL/venv/bin/pip" install --quiet pillow
fi
xcodegen generate --quiet
# Prix de l’écran d’abonnement (07-abonnement) : XcodeGen ne sait pas mettre
# un fichier StoreKit dans l’action Test d’un schéma.
schema=OptiHoraire.xcodeproj/xcshareddata/xcschemes/OptiHoraireCaptures.xcscheme
grep -q StoreKitConfigurationFileReference "$schema" || perl -0pi -e \
  's#(      </CommandLineArguments>\n   </TestAction>)#      </CommandLineArguments>\n      <StoreKitConfigurationFileReference\n         identifier = "../../Resources/OptiHoraire.storekit">\n      </StoreKitConfigurationFileReference>\n   </TestAction>#' "$schema"

# Horloge : réglée une seule fois, avant de démarrer les simulateurs,
# et remise à l’heure à la fin, même en cas d’interruption (Ctrl-C).
remettre_horloge() {
  if [ "$HORLOGE" = 1 ]; then
    sudo sntp -sS time.apple.com >/dev/null 2>&1 || true
    sudo systemsetup -setusingnetworktime on >/dev/null 2>&1 || true
    echo "Horloge remise à l’heure : $(date)"
  fi
}
if [ "$HORLOGE" = 1 ]; then
  note "L’horloge du Mac va être réglée au 9 décembre 2026, 10 h (heure de l’Est), le temps des captures."
  note "Ton mot de passe est demandé une fois. (HORLOGE=0 pour garder la date du jour.)"
  sudo -v || exit 1
  # Garde l’autorisation sudo active pendant tout le script.
  ( while true; do sudo -n true; sleep 50; done ) 2>/dev/null &
  SUDO_GARDE=$!
  trap 'remettre_horloge; kill $SUDO_GARDE 2>/dev/null' EXIT
  xcrun simctl shutdown all >/dev/null 2>&1 || true
  sudo systemsetup -setusingnetworktime off >/dev/null 2>&1 || true
  sudo date -u "$DATE_UTC" >/dev/null
  echo "Horloge : $(TZ=America/Toronto date)"
fi

# Simulateur : le plus récent de ce nom sur la plateforme, créé au besoin.
simulateur() { # $1 : nom, $2 : plateforme (iOS, xrOS, tvOS, watchOS)
  local udid
  udid=$(xcrun simctl list devices available -j | jq -r --arg n "$1" --arg r "SimRuntime.$2-" \
    '[.devices | to_entries | sort_by(.key)[] | select(.key | contains($r)) | .value[] | select(.name == $n)] | last | .udid // empty')
  [ -n "$udid" ] || udid=$(xcrun simctl create "$1" "$1")
  echo "$udid"
}

demarrer() { # $1 : UDID
  xcrun simctl boot "$1" 2>/dev/null || true
  xcrun simctl bootstatus "$1" -b >/dev/null
  xcrun simctl ui "$1" appearance light 2>/dev/null || true
  xcrun simctl status_bar "$1" override --time "10:00" \
    --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 \
    --batteryState charged --batteryLevel 100 2>/dev/null || true
}

# --------------------------------------------- iPhone, iPad, Apple Vision Pro
captures_simulateur() { # $1 : dossier, $2 : nom du simulateur, $3 : plateforme, $4 : langue
  local dossier=$1 nom=$2 plateforme=$3 langue=$4
  etape "$dossier ($langue)"
  local udid; udid=$(simulateur "$nom" "$plateforme")
  [ -n "$udid" ] || { note "Simulateur « $nom » introuvable : ignoré."; return; }
  local dest="$BRUT/$langue/$dossier"
  rm -rf "$dest"; mkdir -p "$dest"
  xcodebuild build-for-testing -project OptiHoraire.xcodeproj -scheme OptiHoraireCaptures \
    -destination "id=$udid" -derivedDataPath "$TRAVAIL/DerivedData" \
    OPTI_BUNDLE_ID="$BUNDLE_ID" CODE_SIGNING_ALLOWED=NO | beautify
  demarrer "$udid"
  local veilleur=""
  if [ "$plateforme" = xrOS ]; then
    # Sur Apple Vision Pro, le test dépose <nom>.demande ; on répond par
    # <nom>.png pris avec simctl (XCUIScreen y rend 1 × 1 pixel).
    ( while true; do
        for demande in "$dest"/*.demande; do
          [ -e "$demande" ] || continue
          local n; n=$(basename "$demande" .demande)
          xcrun simctl io "$udid" screenshot --type=png "$dest/.$n.png" >/dev/null 2>&1 && mv "$dest/.$n.png" "$dest/$n.png"
          rm -f "$demande"
        done
        sleep 0.5
      done ) &
    veilleur=$!
  fi
  rm -rf "$TRAVAIL/resultat.xcresult"
  TEST_RUNNER_CAPTURES_DIR="$dest" \
  xcodebuild test-without-building -project OptiHoraire.xcodeproj -scheme OptiHoraireCaptures \
    -destination "id=$udid" -derivedDataPath "$TRAVAIL/DerivedData" \
    -resultBundlePath "$TRAVAIL/resultat.xcresult" \
    -testLanguage "$(langue_test "$langue")" -testRegion "$(region_test "$langue")" \
    OPTI_BUNDLE_ID="$BUNDLE_ID" CODE_SIGNING_ALLOWED=NO | beautify \
    || note "Certains tests ont échoué ; les captures obtenues sont gardées."
  [ -z "$veilleur" ] || kill "$veilleur" 2>/dev/null
  rm -f "$dest"/*.demande
  ls "$dest"/*.png >/dev/null 2>&1 || "$TRAVAIL/venv/bin/python" -I Tools/assembler_captures.py pieces-jointes "$TRAVAIL/resultat.xcresult" "$dest"
  # La bibliothèque d’exemple laissée par le dernier test sert à l’Apple TV et à l’Apple Watch.
  if [ "$dossier" = "iPhone 6,9 po" ]; then
    local fichier; fichier=$(find "$HOME/Library/Developer/CoreSimulator/Devices/$udid" -name bibliotheque.json -print 2>/dev/null | head -1)
    [ -n "$fichier" ] && mkdir -p "$TRAVAIL/bibliotheque/$langue" && cp "$fichier" "$TRAVAIL/bibliotheque/$langue/"
  fi
  xcrun simctl shutdown "$udid" 2>/dev/null || true
  echo "$(ls "$dest"/*.png 2>/dev/null | wc -l | tr -d ' ') capture(s) dans $dest"
}

bibliotheque() { # $1 : langue — produite par l’iPhone 6,9 po si elle manque
  [ -f "$TRAVAIL/bibliotheque/$1/bibliotheque.json" ] || captures_simulateur "iPhone 6,9 po" "iPhone 17 Pro Max" iOS "$1"
}

copier_bibliotheque() { # $1 : UDID, $2 : identifiant de l’app, $3 : langue
  local data; data=$(xcrun simctl get_app_container "$1" "$2" data)
  if [ -f "$TRAVAIL/bibliotheque/$3/bibliotheque.json" ]; then
    mkdir -p "$data/Library/Application Support/OptiHoraire"
    cp "$TRAVAIL/bibliotheque/$3/bibliotheque.json" "$data/Library/Application Support/OptiHoraire/"
  else
    note "Pas de bibliothèque d’exemple : l’app sera vide."
  fi
  echo "$data"
}

# ------------------------------------------------------------------ Apple TV
captures_tv() { # $1 : langue
  local langue=$1
  bibliotheque "$langue"
  etape "Apple TV ($langue)"
  local udid; udid=$(simulateur "Apple TV 4K (3rd generation)" tvOS)
  local dest="$BRUT/$langue/Apple TV"; rm -rf "$dest"; mkdir -p "$dest"
  xcodebuild build-for-testing -project OptiHoraire.xcodeproj -scheme OptiHoraireTVCaptures \
    -destination "id=$udid" -derivedDataPath "$TRAVAIL/DerivedData" \
    OPTI_BUNDLE_ID="$BUNDLE_ID" CODE_SIGNING_ALLOWED=NO | beautify
  demarrer "$udid"
  xcrun simctl install "$udid" "$TRAVAIL/DerivedData/Build/Products/Debug-appletvsimulator/OptiHoraire.app"
  copier_bibliotheque "$udid" "$BUNDLE_ID" "$langue" >/dev/null
  TEST_RUNNER_CAPTURES_DIR="$dest" \
  xcodebuild test-without-building -project OptiHoraire.xcodeproj -scheme OptiHoraireTVCaptures \
    -destination "id=$udid" -derivedDataPath "$TRAVAIL/DerivedData" \
    -testLanguage "$(langue_test "$langue")" -testRegion "$(region_test "$langue")" \
    OPTI_BUNDLE_ID="$BUNDLE_ID" CODE_SIGNING_ALLOWED=NO | beautify \
    || note "Certains tests Apple TV ont échoué."
  xcrun simctl shutdown "$udid" 2>/dev/null || true
}

# --------------------------------------------------------------- Apple Watch
captures_watch() { # $1 : langue
  local langue=$1
  bibliotheque "$langue"
  etape "Apple Watch ($langue)"
  xcodebuild build -project OptiHoraire.xcodeproj -scheme OptiHoraire \
    -destination "generic/platform=iOS Simulator" -derivedDataPath "$TRAVAIL/DerivedData" \
    OPTI_BUNDLE_ID="$BUNDLE_ID" CODE_SIGNING_ALLOWED=NO | beautify
  local udid; udid=$(simulateur "Apple Watch Series 11 (46mm)" watchOS)
  demarrer "$udid"
  local app; app=$(find "$TRAVAIL/DerivedData/Build/Products" -maxdepth 3 -path "*watchsimulator/OptiHoraire.app" | head -1)
  xcrun simctl install "$udid" "$app"
  local watch_id="$BUNDLE_ID.watchkitapp"
  local data; data=$(copier_bibliotheque "$udid" "$watch_id" "$langue")
  mkdir -p "$data/Library/Preferences"
  /usr/libexec/PlistBuddy -c "Add :mode string les-deux" "$data/Library/Preferences/$watch_id.plist" 2>/dev/null || true
  local dest="$BRUT/$langue/Apple Watch"; rm -rf "$dest"; mkdir -p "$dest"
  xcrun simctl terminate "$udid" "$watch_id" 2>/dev/null || true
  SIMCTL_CHILD_TZ=America/Toronto xcrun simctl launch "$udid" "$watch_id" \
    -AppleLanguages "($langue)" -AppleLocale "$(locale_app "$langue")" >/dev/null
  sleep 12
  xcrun simctl io "$udid" screenshot "$dest/01-a-venir.png" >/dev/null && echo "$dest/01-a-venir.png"
  xcrun simctl shutdown "$udid" 2>/dev/null || true
}

# ----------------------------------------------------------------------- Mac
captures_mac() { # $1 : langue
  local langue=$1
  etape "Mac ($langue)"
  note "Ne touche pas à la souris ni au clavier pendant les captures Mac."
  local dest="$BRUT/$langue/Mac"; rm -rf "$dest"; mkdir -p "$dest"
  local signature=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_ENTITLEMENTS= PROVISIONING_PROFILE_SPECIFIER=)
  xcodebuild build-for-testing -project OptiHoraire.xcodeproj -scheme OptiHoraireMacCaptures \
    -destination "platform=macOS" -derivedDataPath "$TRAVAIL/DerivedData" \
    OPTI_BUNDLE_ID="$BUNDLE_ID" "${signature[@]}" | beautify
  rm -rf "$TRAVAIL/resultat.xcresult"
  TEST_RUNNER_CAPTURES_DIR="$dest" \
  xcodebuild test-without-building -project OptiHoraire.xcodeproj -scheme OptiHoraireMacCaptures \
    -destination "platform=macOS" -derivedDataPath "$TRAVAIL/DerivedData" \
    -resultBundlePath "$TRAVAIL/resultat.xcresult" \
    -testLanguage "$(langue_test "$langue")" -testRegion "$(region_test "$langue")" \
    OPTI_BUNDLE_ID="$BUNDLE_ID" "${signature[@]}" | beautify \
    || note "Certains tests Mac ont échoué."
  ls "$dest"/*.png >/dev/null 2>&1 || "$TRAVAIL/venv/bin/python" -I Tools/assembler_captures.py pieces-jointes "$TRAVAIL/resultat.xcresult" "$dest"
}

# ---------------------------------------------------------------- iPhone Duo
xcode_duo() {
  if [ -n "${XCODE27:-}" ]; then echo "$XCODE27"; return; fi
  ls -d /Applications/Xcode*27*.app /Applications/Xcode-beta.app 2>/dev/null | sort -V | tail -1
}

captures_duo() {
  local xcode; xcode=$(xcode_duo)
  if [ -z "$xcode" ]; then
    note "iPhone Duo : aucun Xcode 27 trouvé dans /Applications. Installe Xcode 27.1 (bêta) ou indique-le avec XCODE27=…"
    return
  fi
  export DEVELOPER_DIR="$xcode/Contents/Developer"
  etape "iPhone Duo — $(xcodebuild -version | head -1)"
  local type; type=$(xcrun simctl list devicetypes -j | jq -r '[.devicetypes[] | select(.name | test("Duo"; "i"))] | last | .identifier // empty')
  if [ -z "$type" ]; then note "Ce Xcode n’a pas de simulateur iPhone Duo."; unset DEVELOPER_DIR; return; fi
  local runtime; runtime=$(xcrun simctl list runtimes -j | jq -r '[.runtimes[] | select(.platform == "iOS" and .isAvailable)] | sort_by(.version) | last | .identifier // empty')
  local udid; udid=$(xcrun simctl list devices available -j | jq -r --arg t "$type" '[.devices[][] | select(.deviceTypeIdentifier == $t)] | last | .udid // empty')
  [ -n "$udid" ] || udid=$(xcrun simctl create "iPhone Duo" "$type" "$runtime" 2>/dev/null)
  if [ -z "$udid" ]; then xcodebuild -downloadPlatform iOS; udid=$(xcrun simctl create "iPhone Duo" "$type" "$(xcrun simctl list runtimes -j | jq -r '[.runtimes[] | select(.platform == "iOS" and .isAvailable)] | sort_by(.version) | last | .identifier')"); fi
  xcodebuild build-for-testing -project OptiHoraire.xcodeproj -scheme OptiHoraireCaptures \
    -destination "id=$udid" -derivedDataPath "$TRAVAIL/DerivedData-duo" \
    OPTI_BUNDLE_ID="$BUNDLE_ID" CODE_SIGNING_ALLOWED=NO | beautify
  demarrer "$udid"
  open -a "$xcode/Contents/Developer/Applications/Simulator.app" --args -CurrentDeviceUDID "$udid" 2>/dev/null || open -a Simulator
  for langue in $LANGUES; do
    rm -rf "$TRAVAIL/duo/$langue"
    for etat in "fermé" "ouvert"; do
      echo
      note "→ iPhone Duo ($langue) : mets le simulateur en position $([ "$etat" = fermé ] && echo FERMÉE || echo OUVERTE)"
      note "  (Device Hub, sous l’appareil : bouton « $([ "$etat" = fermé ] && echo Closed || echo Open) »), puis appuie sur Entrée."
      read -r < /dev/tty
      local orientations="portrait"; [ "$etat" = ouvert ] && orientations="portrait paysage"
      for orientation in $orientations; do
        local passe="$TRAVAIL/duo/$langue/$etat-$orientation"; mkdir -p "$passe"
        echo "Captures $etat, $orientation…"
        TEST_RUNNER_CAPTURES_DIR="$passe" TEST_RUNNER_ORIENTATION="$orientation" \
        xcodebuild test-without-building -project OptiHoraire.xcodeproj -scheme OptiHoraireCaptures \
          -destination "id=$udid" -derivedDataPath "$TRAVAIL/DerivedData-duo" \
          -testLanguage "$(langue_test "$langue")" -testRegion "$(region_test "$langue")" \
          OPTI_BUNDLE_ID="$BUNDLE_ID" CODE_SIGNING_ALLOWED=NO | beautify \
          || note "Certains tests ont échoué ($etat, $orientation)."
      done
    done
    rm -rf "$BRUT/$langue/iPhone Duo "*
    "$TRAVAIL/venv/bin/python" -I Tools/assembler_captures.py duo "$TRAVAIL/duo/$langue" "$BRUT/$langue"
  done
  xcrun simctl shutdown "$udid" 2>/dev/null || true
  unset DEVELOPER_DIR
}

# ------------------------------------------------------------------- ordre
for langue in $LANGUES; do
  voulu iphone-69 && captures_simulateur "iPhone 6,9 po" "iPhone 17 Pro Max" iOS "$langue"
  voulu iphone-63 && captures_simulateur "iPhone 6,3 po" "iPhone 17 Pro" iOS "$langue"
  voulu ipad-13 && captures_simulateur "iPad 13 po" "iPad Pro 13-inch (M5)" iOS "$langue"
  voulu vision-pro && captures_simulateur "Apple Vision Pro" "Apple Vision Pro" xrOS "$langue"
  voulu apple-tv && captures_tv "$langue"
  voulu apple-watch && captures_watch "$langue"
  voulu mac && captures_mac "$langue"
done
voulu iphone-duo && captures_duo

# --------------------------------------------------------------- assemblage
etape "Assemblage"
TEMP_SORTIE="$TRAVAIL/sortie"
rm -rf "$TEMP_SORTIE"
"$TRAVAIL/venv/bin/python" -I Tools/assembler_captures.py tailles "$BRUT" "$TEMP_SORTIE" | grep -v "::warning::Aucune" | sed 's/::warning::/⚠️  /'
"$TRAVAIL/venv/bin/python" -I Tools/mise_en_page_mac.py "$TEMP_SORTIE" | tail -1
# Ne remplace que les dossiers produits cette fois-ci.
mkdir -p "$SORTIE"
( cd "$TEMP_SORTIE" && find . -mindepth 2 -maxdepth 2 -type d ) | while read -r dossier; do
  rm -rf "${SORTIE:?}/${dossier:?}"; mkdir -p "$SORTIE/$dossier"; cp -R "$TEMP_SORTIE/$dossier/." "$SORTIE/$dossier/"
done
etape "Terminé"
echo "Captures : $SORTIE"
open "$SORTIE" 2>/dev/null || true
