#!/usr/bin/env python3
"""Met à jour la fiche App Store d’OptiHoraire à partir de AppStore/metadata.

Lit un dossier par langue (fr-CA, en-US, fr-FR…) contenant un fichier texte
par champ, vérifie les limites d’App Store Connect, puis compare avec ce qui
est en ligne dans App Store Connect :

  - appInfoLocalizations (communes à toutes les plateformes) :
      name, subtitle, privacyPolicyUrl, privacyPolicyText (Apple TV)
  - appStoreVersionLocalizations de la version demandée, pour chaque
    plateforme (IOS — qui inclut l’app Apple Watch —, MAC_OS, TV_OS,
    VISION_OS) : description, keywords, promotionalText, supportUrl,
    marketingUrl, whatsNew
  - copyright de chaque appStoreVersion (AppStore/metadata/copyright.txt)
  - catégories principale et secondaire de l’appInfo (Éducation, Productivité)
  - déclaration de classification par âge (ageRatingDeclarations) : seuls les
    attributs présents dans la réponse GET sont envoyés ; les autres sont
    signalés
  - droits sur le contenu (contentRightsDeclaration) et URL d’accessibilité
    de l’app
  - informations pour la revue (appStoreReviewDetails) de chaque version :
    contact, courriel, téléphone (variable REVIEW_CONTACT_PHONE, jamais
    écrit dans le dépôt ni affiché), sans compte de démonstration, notes
    (AppStore/metadata/review_notes.txt)
  - prix de l’app (gratuite, territoire de base CAN) si aucun calendrier de
    prix n’existe ou s’il n’est pas gratuit ; disponibilité dans tous les
    territoires si aucune n’est configurée

Il vérifie aussi (lecture seule) le build et les captures de chaque version,
puis affiche « À faire dans App Store Connect » : ce que l’API publique ne
permet pas (Confidentialité de l’app, accords, captures…).

Par défaut, le script n’écrit RIEN : il affiche les différences (dry-run).
Avec --apply, il envoie les PATCH/POST nécessaires. Il ne crée jamais de
version, n’envoie jamais l’app à la revue et refuse toute requête vers une
ressource de soumission.

Modes :
  python3 Tools/asc_metadata.py --check     vérifie les fichiers, sans réseau
  python3 Tools/asc_metadata.py             dry-run : lit l’API, affiche le diff
  python3 Tools/asc_metadata.py --apply     écrit les changements

Authentification (clé d’API App Store Connect, rôle Admin ou App Manager) :
  ASC_KEY_ID        identifiant de la clé
  ASC_ISSUER_ID     identifiant de l’émetteur
  ASC_PRIVATE_KEY   contenu du fichier .p8 (ou chemin vers ce fichier)
Facultatif :
  REVIEW_CONTACT_PHONE  téléphone du contact de revue, format international
                        (+1 418 555 0100) ; absent : celui d’App Store
                        Connect est gardé

Dépendances : PyJWT, cryptography, requests.
Référence : https://developer.apple.com/documentation/appstoreconnectapi
"""

from __future__ import annotations

import argparse
import difflib
import os
import sys
import time
import re
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path

API = "https://api.appstoreconnect.apple.com"
DEFAULT_APP_ID = "6842629455"
DEFAULT_BUNDLE_ID = "ca.jeremypichette.optihoraire"
DEFAULT_VERSION = "1.0"
PLATFORMS = ["IOS", "MAC_OS", "TV_OS", "VISION_OS"]
ROOT = Path(__file__).resolve().parent.parent
DEFAULT_METADATA = ROOT / "AppStore" / "metadata"
DEFAULT_PROMOTIONS = ROOT / "AppStore" / "promotions"

# Fichier -> attribut de l’API.
APP_INFO_FIELDS = {
    "name.txt": "name",
    "subtitle.txt": "subtitle",
    "privacy_url.txt": "privacyPolicyUrl",
    "privacy_policy_text.txt": "privacyPolicyText",
}
VERSION_FIELDS = {
    "description.txt": "description",
    "keywords.txt": "keywords",
    "promotional_text.txt": "promotionalText",
    "support_url.txt": "supportUrl",
    "marketing_url.txt": "marketingUrl",
    "release_notes.txt": "whatsNew",
}
URL_FIELDS = {"privacyPolicyUrl", "supportUrl", "marketingUrl"}
REQUIRED_FIELDS = {"name", "description", "keywords", "supportUrl", "privacyPolicyUrl"}

# Limites publiées par Apple (App Store Connect Help, « App information » et
# « Platform version information »).
CHAR_LIMITS = {
    "name": 30,
    "subtitle": 30,
    "promotionalText": 170,
    "description": 4000,
    "whatsNew": 4000,
}
KEYWORDS_BYTE_LIMIT = 100

# États dans lesquels les métadonnées d’une version se modifient encore.
EDITABLE_VERSION_STATES = {
    "PREPARE_FOR_SUBMISSION",
    "DEVELOPER_REJECTED",
    "REJECTED",
    "METADATA_REJECTED",
    "INVALID_BINARY",
    "WAITING_FOR_EXPORT_COMPLIANCE",
}
# Fiches d’app (appInfos) déjà publiées ou figées.
FROZEN_APP_INFO_STATES = {
    "READY_FOR_DISTRIBUTION",
    "ACCEPTED",
    "IN_REVIEW",
    "WAITING_FOR_REVIEW",
    "PENDING_RELEASE",
    "REPLACED_WITH_NEW_INFO",
    "READY_FOR_SALE",
    "REPLACED_WITH_NEW_VERSION",
}

PLACEHOLDER = "REMPLACER"
# Marqueurs de texte encore à rédiger (ex. formule gratuite / abonnement).
TEXT_MARKERS = ("REMPLACER", "À DÉFINIR", "TO DEFINE")

# --- Fiche complète (AppStore/README.md, sections 1, 3, 6 et 10) ----------

# Identifiants des appCategories (GET /v1/appCategories).
APP_CATEGORIES = {"primaryCategory": "EDUCATION", "secondaryCategory": "PRODUCTIVITY"}
CONTENT_RIGHTS = "DOES_NOT_USE_THIRD_PARTY_CONTENT"
ACCESSIBILITY_URL_FILE = "accessibility_url.txt"
REVIEW_NOTES_FILE = "review_notes.txt"
REVIEW_NOTES_BYTE_LIMIT = 4000
BASE_TERRITORY = "CAN"

# Classification par âge : questionnaire 2025 et suivants, tout à « Non » /
# « Aucun » (README, section 3). Résultat attendu : 4+.
_AGE_NO = (
    "advertising", "ageAssurance", "datingAndRelationships", "gambling",
    "healthOrWellnessTopics", "lootBox", "messagingAndChat", "parentalControls",
    "sharedLocation", "socialMedia", "unrestrictedWebAccess", "userGeneratedContent",
)
_AGE_NONE = (
    "alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated",
    "gunsOrOtherWeapons", "horrorOrFearThemes", "matureOrSuggestiveThemes",
    "medicalOrTreatmentInformation", "profanityOrCrudeHumor",
    "sexualContentGraphicAndNudity", "sexualContentOrNudity",
    "violenceCartoonOrFantasy", "violenceRealistic",
    "violenceRealisticProlongedGraphicOrSadistic",
)
AGE_RATING: dict[str, object] = {
    **{name: False for name in _AGE_NO},
    **{name: "NONE" for name in _AGE_NONE},
    "kidsAgeBand": None,              # ni « Conçu pour les enfants »…
    "ageRatingOverrideV2": "NONE",    # …ni classement supérieur
    "koreaAgeRatingOverride": "NONE",
}
# Attributs connus, laissés tels quels : dépendants d’une autre réponse
# (socialMediaAgeRestricted), obsolètes (ageRatingOverride) ou facultatifs.
AGE_RATING_LEFT_ALONE = {
    "ageRatingOverride", "socialMediaAgeRestricted",
    "developerAgeRatingInfoUrl", "gracRatingClassificationNumber",
}

# Contact de revue (le téléphone vient de REVIEW_CONTACT_PHONE).
REVIEW_CONTACT = {
    "contactFirstName": "Jérémy",
    "contactLastName": "Pichette",
    "contactEmail": "jj.p1114@icloud.com",
    "demoAccountRequired": False,
}
PHONE_PATTERN = re.compile(r"^\+[0-9][0-9 ().-]{6,}$")


# --------------------------------------------------------------------------
# Lecture et vérification des fichiers


@dataclass
class Locale:
    code: str
    app_info: dict[str, str] = field(default_factory=dict)
    version: dict[str, str] = field(default_factory=dict)


def read_field(path: Path) -> str:
    # Une fin de ligne finale est ignorée ; les sauts de ligne internes sont gardés.
    return path.read_text(encoding="utf-8").replace("\r\n", "\n").strip()


def load_metadata(folder: Path, only: list[str] | None) -> tuple[list[Locale], str | None]:
    if not folder.is_dir():
        sys.exit(f"Dossier introuvable : {folder}")
    locales = []
    for entry in sorted(folder.iterdir()):
        if not entry.is_dir() or (only and entry.name not in only):
            continue
        locale = Locale(entry.name)
        for filename, attribute in APP_INFO_FIELDS.items():
            if (entry / filename).is_file():
                locale.app_info[attribute] = read_field(entry / filename)
        for filename, attribute in VERSION_FIELDS.items():
            if (entry / filename).is_file():
                locale.version[attribute] = read_field(entry / filename)
        locales.append(locale)
    copyright_file = folder / "copyright.txt"
    copyright_text = read_field(copyright_file) if copyright_file.is_file() else None
    return locales, copyright_text


def check(locales: list[Locale], copyright_text: str | None) -> tuple[list[str], list[str]]:
    """Renvoie (erreurs, avertissements)."""
    errors: list[str] = []
    warnings: list[str] = []
    for locale in locales:
        values = {**locale.app_info, **locale.version}
        tag = f"[{locale.code}]"
        for attribute in sorted(REQUIRED_FIELDS - values.keys()):
            errors.append(f"{tag} champ obligatoire absent : {attribute}")
        for attribute, limit in CHAR_LIMITS.items():
            text = values.get(attribute)
            if text is not None and len(text) > limit:
                errors.append(f"{tag} {attribute} : {len(text)} caractères (maximum {limit})")
        name = values.get("name", "")
        if name and len(name) < 2:
            errors.append(f"{tag} name : au moins 2 caractères")
        keywords = values.get("keywords")
        if keywords is not None:
            size = len(keywords.encode("utf-8"))
            if size > KEYWORDS_BYTE_LIMIT:
                errors.append(f"{tag} keywords : {size} octets (maximum {KEYWORDS_BYTE_LIMIT})")
            words = [w.strip() for w in keywords.split(",")]
            if any(w != w.strip() or not w for w in keywords.split(",")):
                warnings.append(f"{tag} keywords : espaces ou entrées vides autour des virgules (octets perdus)")
            for word in words:
                if len(word) <= 2:
                    errors.append(f"{tag} keywords : « {word} » doit compter plus de deux caractères")
                if name and word.lower() == name.lower():
                    warnings.append(f"{tag} keywords : inutile de répéter le nom de l’app")
            duplicates = {w for w in words if words.count(w) > 1}
            if duplicates:
                warnings.append(f"{tag} keywords : doublons {sorted(duplicates)}")
        for attribute in URL_FIELDS:
            url = values.get(attribute)
            if url is None:
                continue
            if not url.startswith("https://"):
                errors.append(f"{tag} {attribute} : l’adresse doit commencer par https://")
            if PLACEHOLDER in url:
                warnings.append(f"{tag} {attribute} : adresse provisoire à remplacer ({url})")
        for attribute, text in values.items():
            if attribute in URL_FIELDS:
                continue
            for marker in TEXT_MARKERS:
                if marker in text:
                    warnings.append(f"{tag} {attribute} : contient le marqueur {marker} (à remplacer)")
    if copyright_text is not None and copyright_text.startswith("©"):
        warnings.append("copyright : App Store Connect ajoute lui-même le symbole ©")
    return errors, warnings



# Textes de AppStore/promotions (vérifiés par --check seulement ; non envoyés
# par l’API). Limites : événements intégrés (nom 30, courte 50, longue 120,
# nom de référence 64), texte promotionnel 170, abonnements (nom affiché 2 à
# 30, description 45).
PROMOTION_LIMITS = {
    "event_name.txt": (2, 30),
    "short_description.txt": (1, 50),
    "long_description.txt": (1, 120),
    "reference_name.txt": (1, 64),
    "display_name.txt": (2, 30),
    "description.txt": (1, 45),
}


def check_promotions(folder: Path) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    warnings: list[str] = []
    if not folder.is_dir():
        return errors, warnings
    for path in sorted(folder.rglob("*.txt")):
        relative = path.relative_to(folder)
        text = read_field(path)
        if relative.parts[0] == "texte-promotionnel":
            low, high = 1, CHAR_LIMITS["promotionalText"]
        elif path.name in PROMOTION_LIMITS and relative.parts[0] in ("evenements", "abonnements"):
            low, high = PROMOTION_LIMITS[path.name]
        else:
            continue  # messages de distribution et fiches de configuration : pas de limite
        print(f"  {str(relative):<58} {len(text):>4} / {high}")
        if not low <= len(text) <= high:
            errors.append(f"promotions/{relative} : {len(text)} caractères (de {low} à {high})")
        if relative.parts[0] == "evenements" and "$" in text:
            errors.append(f"promotions/{relative} : pas de prix dans un événement (refus de la revue)")
    return errors, warnings


def load_extras(folder: Path, locales: list[Locale]) -> tuple[dict[str, str | None], list[str], list[str]]:
    """Notes de revue, URL d’accessibilité et URL de confidentialité de la langue principale."""
    errors: list[str] = []
    warnings: list[str] = []
    extras: dict[str, str | None] = {"review_notes": None, "accessibility_url": None, "privacy_url": None}
    notes_file = folder / REVIEW_NOTES_FILE
    if notes_file.is_file():
        notes = read_field(notes_file)
        size = len(notes.encode("utf-8"))
        print(f"[revue] notes {size:>5} / {REVIEW_NOTES_BYTE_LIMIT} octets")
        if size > REVIEW_NOTES_BYTE_LIMIT:
            errors.append(f"{REVIEW_NOTES_FILE} : {size} octets (maximum {REVIEW_NOTES_BYTE_LIMIT})")
        for marker in TEXT_MARKERS:
            if marker in notes:
                warnings.append(f"{REVIEW_NOTES_FILE} : contient le marqueur {marker} (à remplacer)")
        extras["review_notes"] = notes
    else:
        warnings.append(f"{REVIEW_NOTES_FILE} absent : les notes pour la revue ne sont pas envoyées")
    url_file = folder / ACCESSIBILITY_URL_FILE
    if url_file.is_file():
        url = read_field(url_file)
        if not url.startswith("https://"):
            errors.append(f"{ACCESSIBILITY_URL_FILE} : l’adresse doit commencer par https://")
        if PLACEHOLDER in url:
            warnings.append(f"{ACCESSIBILITY_URL_FILE} : adresse provisoire à remplacer ({url})")
        extras["accessibility_url"] = url
    primary = next((l for l in locales if l.code == "fr-CA"), locales[0] if locales else None)
    if primary is not None:
        extras["privacy_url"] = primary.app_info.get("privacyPolicyUrl")
    return extras, errors, warnings


def print_lengths(locales: list[Locale]) -> None:
    for locale in locales:
        values = {**locale.app_info, **locale.version}
        print(f"[{locale.code}]")
        for attribute in ("name", "subtitle", "promotionalText", "description", "whatsNew"):
            if attribute in values:
                print(f"  {attribute:<16} {len(values[attribute]):>5} / {CHAR_LIMITS[attribute]} caractères")
        if "keywords" in values:
            size = len(values["keywords"].encode("utf-8"))
            print(f"  {'keywords':<16} {size:>5} / {KEYWORDS_BYTE_LIMIT} octets")


# --------------------------------------------------------------------------
# API App Store Connect


class Client:
    def __init__(self, key_id: str, issuer_id: str, private_key: str, apply: bool):
        import requests  # importé ici pour que --check fonctionne sans dépendances

        self._key_id = key_id
        self._issuer_id = issuer_id
        self._private_key = private_key
        self._token: str | None = None
        self._token_expiry = 0.0
        self._session = requests.Session()
        self.apply = apply

    def _bearer(self) -> str:
        import jwt

        now = time.time()
        if self._token is None or now > self._token_expiry - 60:
            # Durée de vie maximale acceptée par Apple : 20 minutes.
            expiry = int(now) + 15 * 60
            self._token = jwt.encode(
                {"iss": self._issuer_id, "iat": int(now), "exp": expiry, "aud": "appstoreconnect-v1"},
                self._private_key,
                algorithm="ES256",
                headers={"kid": self._key_id, "typ": "JWT"},
            )
            self._token_expiry = expiry
        return self._token

    def request(
        self,
        method: str,
        path: str,
        *,
        params: dict | None = None,
        body: dict | None = None,
        allow_404: bool = False,
    ) -> dict | None:
        """Envoie une requête. Avec allow_404, une ressource absente rend None."""
        # Garde-fou : ce script ne touche jamais aux soumissions à la revue.
        lowered = path.lower()
        if "submission" in lowered or "reviewsubmission" in lowered:
            raise RuntimeError(f"Requête refusée par le garde-fou (soumission) : {method} {path}")
        if method != "GET" and not self.apply:
            raise RuntimeError("Écriture demandée en mode dry-run")
        url = path if path.startswith("https://") else f"{API}{path}"
        attempts = 6
        for attempt in range(attempts):
            response = self._session.request(
                method,
                url,
                params=params,
                json=body,
                headers={"Authorization": f"Bearer {self._bearer()}"},
                timeout=60,
            )
            if (response.status_code == 429 or response.status_code >= 500) and attempt < attempts - 1:
                # Quota horaire de l’API : attendre ce que demande Apple, sinon reculer.
                retry_after = response.headers.get("Retry-After", "")
                time.sleep(int(retry_after) if retry_after.isdigit() else min(2 ** attempt * 3, 60))
                continue
            break
        if response.status_code == 404 and allow_404:
            return None
        if response.status_code >= 400:
            details = response.text
            try:
                details = "; ".join(
                    f"{e.get('title')}: {e.get('detail')}" for e in response.json().get("errors", [])
                )
            except ValueError:
                pass
            raise RuntimeError(f"{method} {path} → HTTP {response.status_code} : {details}")
        return response.json() if response.content else {}

    def get_all(self, path: str, params: dict | None = None, included: list[dict] | None = None) -> list[dict]:
        """Toutes les pages d’une liste ; `included` reçoit les ressources incluses."""
        items: list[dict] = []
        page = self.request("GET", path, params={**(params or {}), "limit": 200})
        while True:
            items.extend(page.get("data", []))
            if included is not None:
                included.extend(page.get("included", []))
            next_url = page.get("links", {}).get("next")
            if not next_url:
                return items
            page = self.request("GET", next_url)

    def get_one(self, path: str, params: dict | None = None) -> dict | None:
        """Une ressource liée (ex. /appStoreReviewDetail) ; None si elle n’existe pas."""
        page = self.request("GET", path, params=params, allow_404=True)
        return (page or {}).get("data") or None


def load_private_key(value: str) -> str:
    if "BEGIN PRIVATE KEY" not in value and Path(value).is_file():
        value = Path(value).read_text(encoding="utf-8")
    # Les secrets collés sur une seule ligne arrivent parfois avec des « \n » littéraux.
    return value.replace("\\n", "\n").strip() + "\n"


# --------------------------------------------------------------------------
# Comparaison et écriture


def shorten(text: str | None, width: int = 70) -> str:
    if text is None:
        return "∅"
    flat = text.replace("\n", " ⏎ ")
    return flat if len(flat) <= width else flat[: width - 1] + "…"


def describe_change(attribute: str, old: str | None, new: str) -> None:
    if old is not None and ("\n" in old or "\n" in new or len(new) > 120):
        print(f"      {attribute} :")
        diff = difflib.unified_diff(
            old.splitlines(), new.splitlines(), "App Store Connect", "AppStore/metadata", lineterm="", n=1
        )
        for line in diff:
            print(f"        {line}")
    else:
        print(f"      {attribute} : {shorten(old)}  →  {shorten(new)}")


def changes(remote: dict, wanted: dict[str, str]) -> dict[str, str]:
    return {k: v for k, v in wanted.items() if (remote.get(k) or "") != v}


@dataclass
class Summary:
    planned: int = 0
    written: int = 0
    skipped: list[str] = field(default_factory=list)
    failed: list[str] = field(default_factory=list)
    # « À faire dans App Store Connect » : (titre, chemin, réponse à donner).
    manual: list[tuple[str, str, str]] = field(default_factory=list)

    def todo(self, title: str, where: str, what: str) -> None:
        if (title, where, what) not in self.manual:
            self.manual.append((title, where, what))


def step(summary: Summary, what: str, action, /, *args, **kwargs):
    """Exécute une étape ; une erreur d’API est notée et n’arrête pas les suivantes."""
    try:
        return action(*args, **kwargs)
    except RuntimeError as error:
        print(f"  ÉCHEC ({what}) : {error}")
        summary.failed.append(f"{what} : {error}")
        return None


def print_manual(summary: Summary) -> None:
    if not summary.manual:
        return
    print("\n" + "=" * 72)
    print("À faire dans App Store Connect (non couvert par l’API publique)")
    print("=" * 72)
    for number, (title, where, what) in enumerate(summary.manual, 1):
        print(f"{number}. {title}")
        print(f"   Où : {where}")
        for line in what.splitlines():
            print(f"   {line}")


def sync_localizations(
    client: Client,
    *,
    label: str,
    list_path: str,
    resource_type: str,
    parent_relationship: str,
    parent_type: str,
    parent_id: str,
    wanted_by_locale: dict[str, dict[str, str]],
    summary: Summary,
) -> None:
    remote_items = {item["attributes"]["locale"]: item for item in client.get_all(list_path)}
    print(f"  {label}")
    for code, wanted in wanted_by_locale.items():
        if not wanted:
            continue
        item = remote_items.get(code)
        if item is None:
            print(f"    [{code}] localisation absente → création")
            for attribute, value in wanted.items():
                describe_change(attribute, None, value)
            summary.planned += 1
            if client.apply:
                client.request(
                    "POST",
                    f"/v1/{resource_type}",
                    body={
                        "data": {
                            "type": resource_type,
                            "attributes": {"locale": code, **wanted},
                            "relationships": {parent_relationship: {"data": {"type": parent_type, "id": parent_id}}},
                        }
                    },
                )
                summary.written += 1
            continue
        delta = changes(item["attributes"], wanted)
        if not delta:
            print(f"    [{code}] à jour")
            continue
        print(f"    [{code}] {len(delta)} champ(s) à modifier")
        for attribute, value in delta.items():
            describe_change(attribute, item["attributes"].get(attribute), value)
        summary.planned += 1
        if client.apply:
            client.request(
                "PATCH",
                f"/v1/{resource_type}/{item['id']}",
                body={"data": {"type": resource_type, "id": item["id"], "attributes": delta}},
            )
            summary.written += 1
    others = sorted(set(remote_items) - set(wanted_by_locale))
    if others:
        print(f"    (localisations en ligne non gérées ici, laissées telles quelles : {', '.join(others)})")
    return remote_items


# --------------------------------------------------------------------------
# Fiche complète : catégories, classification, droits, revue, prix
#
# Les fonctions plan_* sont pures (sans réseau) : elles comparent une réponse
# de l’API avec ce qui est voulu et renvoient ce qu’il faut écrire.


def plan_age_rating(remote: dict, wanted: dict | None = None) -> tuple[dict, list[str], dict]:
    """Renvoie (attributs à modifier, voulus mais absents de l’API, inconnus du script).

    Seuls les attributs présents dans la réponse GET sont envoyés : l’API
    évolue (questionnaire 2025) et refuse un attribut qu’elle ne connaît pas.
    """
    wanted = AGE_RATING if wanted is None else wanted
    delta = {k: v for k, v in wanted.items() if k in remote and remote[k] != v}
    absent = sorted(k for k in wanted if k not in remote)
    unknown = {k: v for k, v in remote.items() if k not in wanted and k not in AGE_RATING_LEFT_ALONE}
    return delta, absent, unknown


def phone_from_env() -> tuple[str | None, str | None]:
    """(téléphone, avertissement) d’après REVIEW_CONTACT_PHONE."""
    phone = (os.environ.get("REVIEW_CONTACT_PHONE") or "").strip()
    if not phone:
        return None, ("REVIEW_CONTACT_PHONE absent : le téléphone déjà saisi dans App Store Connect "
                      "est gardé (il est obligatoire pour envoyer à la revue)")
    if not PHONE_PATTERN.match(phone):
        return None, "REVIEW_CONTACT_PHONE ignoré : format international attendu, ex. +1 418 555 0100"
    return phone, None


def plan_review_detail(remote: dict | None, notes: str | None, phone: str | None) -> dict:
    """Attributs de appStoreReviewDetails à écrire (tous si la ressource n’existe pas)."""
    wanted: dict = dict(REVIEW_CONTACT)
    if notes is not None:
        wanted["notes"] = notes
    if phone:
        wanted["contactPhone"] = phone
    if remote is None:
        return wanted
    return {k: v for k, v in wanted.items() if remote.get(k) != v}


def price_is_zero(value: str | None) -> bool:
    try:
        return value is not None and float(value) == 0
    except ValueError:
        return False


def pick_free_price_point(points: list[dict]) -> dict | None:
    return next((p for p in points if price_is_zero(p.get("attributes", {}).get("customerPrice"))), None)


def current_entries(prices: list[dict], today: str | None = None) -> list[dict]:
    """Prix en vigueur aujourd’hui (startDate/endDate absents ou encadrant la date)."""
    today = today or date.today().isoformat()
    result = []
    for price in prices:
        attributes = price.get("attributes", {})
        start, end = attributes.get("startDate"), attributes.get("endDate")
        if (start is None or start <= today) and (end is None or end > today):
            result.append(price)
    return result


def related_id(resource: dict, relationship: str) -> str | None:
    data = (resource.get("relationships", {}).get(relationship) or {}).get("data")
    return data.get("id") if isinstance(data, dict) else None


def mask_phone(phone: str | None) -> str:
    if not phone:
        return "∅"
    digits = re.sub(r"\D", "", phone)
    return f"•••{digits[-2:]}" if len(digits) >= 2 else "•••"


def sync_app_attributes(client: Client, app: dict, accessibility_url: str | None, summary: Summary) -> None:
    attributes = app["attributes"]
    wanted: dict = {}
    if "contentRightsDeclaration" in attributes:
        wanted["contentRightsDeclaration"] = CONTENT_RIGHTS
    else:
        print("  contentRightsDeclaration absent de la réponse : non modifié")
    if accessibility_url:
        if "accessibilityUrl" in attributes:
            wanted["accessibilityUrl"] = accessibility_url
        else:
            print("  accessibilityUrl absent de la réponse : non modifié")
    delta = changes(attributes, wanted)
    print("  App (droits sur le contenu, URL d’accessibilité)")
    if not delta:
        print("    à jour")
        return
    for attribute, value in delta.items():
        describe_change(attribute, attributes.get(attribute), value)
    summary.planned += 1
    if client.apply:
        client.request("PATCH", f"/v1/apps/{app['id']}",
                       body={"data": {"type": "apps", "id": app["id"], "attributes": delta}})
        summary.written += 1


def sync_categories(client: Client, app_info_id: str, summary: Summary) -> None:
    print("  Catégories")
    page = client.request("GET", f"/v1/appInfos/{app_info_id}",
                          params={"include": "primaryCategory,secondaryCategory"})
    info = page["data"]
    known = {c["id"] for c in client.get_all("/v1/appCategories", params={"exists[parent]": "false"})}
    relationships = {}
    for relationship, category in APP_CATEGORIES.items():
        current = related_id(info, relationship)
        if category not in known:
            print(f"    {relationship} : catégorie {category} inconnue de l’API, ignorée")
            summary.skipped.append(f"catégorie {category} introuvable dans /v1/appCategories")
            continue
        if current == category:
            print(f"    {relationship} : {category} (à jour)")
            continue
        describe_change(relationship, current, category)
        relationships[relationship] = {"data": {"type": "appCategories", "id": category}}
    if not relationships:
        return
    summary.planned += 1
    if client.apply:
        client.request("PATCH", f"/v1/appInfos/{app_info_id}", body={
            "data": {"type": "appInfos", "id": app_info_id, "relationships": relationships}})
        summary.written += 1


def sync_age_rating(client: Client, app_info_id: str, summary: Summary) -> None:
    print("  Classification par âge")
    declaration = client.get_one(f"/v1/appInfos/{app_info_id}/ageRatingDeclaration")
    if declaration is None:
        summary.skipped.append("ageRatingDeclaration introuvable : à remplir dans App Store Connect")
        summary.todo("Classification par âge",
                     "Apps › OptiHoraire › Informations sur l’app › Classification par âge › Modifier",
                     "Tout à « Non » / « Aucun » (AppStore/README.md, section 3) ; résultat attendu 4+.")
        return
    remote = declaration.get("attributes", {})
    delta, absent, unknown = plan_age_rating(remote)
    for name in absent:
        print(f"    {name} : absent de la réponse de l’API, ignoré")
    for name, value in unknown.items():
        print(f"    {name} = {value!r} : attribut inconnu du script, non modifié (à vérifier)")
        summary.skipped.append(f"classification par âge : attribut nouveau « {name} » ({value!r}) à vérifier")
    if not delta:
        print("    à jour")
        return
    for attribute, value in delta.items():
        print(f"      {attribute} : {remote.get(attribute)!r}  →  {value!r}")
    summary.planned += 1
    if client.apply:
        client.request("PATCH", f"/v1/ageRatingDeclarations/{declaration['id']}", body={
            "data": {"type": "ageRatingDeclarations", "id": declaration["id"], "attributes": delta}})
        summary.written += 1


def sync_review_detail(client: Client, version_id: str, notes: str | None, summary: Summary) -> None:
    print("  Informations pour la revue")
    remote_item = client.get_one(f"/v1/appStoreVersions/{version_id}/appStoreReviewDetail")
    remote = remote_item.get("attributes", {}) if remote_item else None
    phone, warning = phone_from_env()
    if warning:
        print(f"    Avertissement : {warning}")
    wanted = plan_review_detail(remote, notes, phone)
    if not phone and not (remote or {}).get("contactPhone"):
        summary.todo("Téléphone du contact de revue",
                     "Secret GitHub REVIEW_CONTACT_PHONE (Settings › Secrets and variables › Actions), "
                     "ou App Store Connect › [plateforme] 1.0 › Informations pour la revue de l’app",
                     "Numéro au format international (+1 …), puis relancer le flux.")
    if not wanted:
        print("    à jour")
        return
    print("    " + ("création" if remote is None else f"{len(wanted)} champ(s) à modifier"))
    for attribute, value in wanted.items():
        if attribute == "contactPhone":
            # Jamais affiché : les journaux d’Actions d’un dépôt public sont publics.
            print(f"      contactPhone : {mask_phone((remote or {}).get('contactPhone'))}  →  {mask_phone(value)}")
        elif isinstance(value, bool):
            print(f"      {attribute} : {(remote or {}).get(attribute)!r}  →  {value!r}")
        else:
            describe_change(attribute, (remote or {}).get(attribute), value)
    summary.planned += 1
    if not client.apply:
        return
    if remote_item is None:
        client.request("POST", "/v1/appStoreReviewDetails", body={"data": {
            "type": "appStoreReviewDetails", "attributes": wanted,
            "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}}}})
    else:
        client.request("PATCH", f"/v1/appStoreReviewDetails/{remote_item['id']}", body={"data": {
            "type": "appStoreReviewDetails", "id": remote_item["id"], "attributes": wanted}})
    summary.written += 1


def inspect_version(client: Client, platform: str, version_id: str, localizations: dict,
                    primary_locale: str, summary: Summary) -> None:
    """Lecture seule : build attaché et captures de la langue principale."""
    build = client.get_one(f"/v1/appStoreVersions/{version_id}/build")
    if build is None:
        print("  Build : aucun")
        summary.todo(f"Build de {platform} 1.0",
                     f"App Store Connect › Apps › OptiHoraire › {platform} › 1.0 › Build › Ajouter un build",
                     "Choisir le build téléversé (ex. 36) pour cette plateforme.")
    else:
        print(f"  Build : {build.get('attributes', {}).get('version')}")
    localization = localizations.get(primary_locale)
    if localization is None:
        return
    sets = client.get_all(f"/v1/appStoreVersionLocalizations/{localization['id']}/appScreenshotSets",
                          params={"include": "appScreenshots"})
    counts = {s.get("attributes", {}).get("screenshotDisplayType"):
              len(((s.get("relationships", {}).get("appScreenshots") or {}).get("data")) or [])
              for s in sets}
    filled = {k: v for k, v in counts.items() if v}
    print(f"  Captures ({primary_locale}) : " + (", ".join(f"{k} ×{v}" for k, v in filled.items()) or "aucune"))
    if not filled:
        summary.todo(f"Captures d’écran {platform}",
                     f"App Store Connect › Apps › OptiHoraire › {platform} › 1.0 › Aperçus et captures d’écran "
                     f"({primary_locale})",
                     "Glisser les images de l’artifact « captures-app-store » du flux « Captures App Store », "
                     "dossier de la langue (fr-CA/… ou en-US/…, puis un dossier par appareil) "
                     "(tailles : AppStore/README.md, section 2).")


def sync_app_price(client: Client, app_id: str, summary: Summary) -> None:
    print("  Prix de l’app")
    schedule = client.get_one(f"/v1/apps/{app_id}/appPriceSchedule")
    if schedule is not None:
        included: list[dict] = []
        prices = client.get_all(f"/v1/appPriceSchedules/{schedule['id']}/manualPrices",
                                params={"include": "appPricePoint,territory"}, included=included)
        points = {i["id"]: i for i in included if i.get("type") == "appPricePoints"}
        current = current_entries(prices)
        amounts = [points.get(related_id(p, "appPricePoint") or "", {}).get("attributes", {}).get("customerPrice")
                   for p in current]
        if current and all(price_is_zero(a) for a in amounts):
            print("    gratuite (à jour)")
            return
        print(f"    calendrier existant, prix en vigueur : {amounts or 'aucun'} → gratuit")
    else:
        print("    aucun calendrier de prix → gratuit, territoire de base CAN")
    points = client.get_all(f"/v1/apps/{app_id}/appPricePoints", params={"filter[territory]": BASE_TERRITORY})
    free = pick_free_price_point(points)
    if free is None:
        raise RuntimeError("point de prix 0 introuvable pour CAN")
    summary.planned += 1
    if not client.apply:
        return
    client.request("POST", "/v1/appPriceSchedules", body={
        "data": {
            "type": "appPriceSchedules",
            "relationships": {
                "app": {"data": {"type": "apps", "id": app_id}},
                "baseTerritory": {"data": {"type": "territories", "id": BASE_TERRITORY}},
                "manualPrices": {"data": [{"type": "appPrices", "id": "${price0}"}]},
            },
        },
        "included": [{
            "type": "appPrices", "id": "${price0}",
            "attributes": {"startDate": None},
            "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": free["id"]}}},
        }],
    })
    summary.written += 1


def sync_app_availability(client: Client, app_id: str, summary: Summary) -> None:
    print("  Disponibilité de l’app")
    availability = client.get_one(f"/v1/apps/{app_id}/appAvailabilityV2")
    if availability is not None:
        territories = client.get_all(f"/v2/appAvailabilities/{availability['id']}/territoryAvailabilities")
        available = [t for t in territories if t.get("attributes", {}).get("available")]
        print(f"    déjà configurée : {len(available)} territoire(s) sur {len(territories)} (laissée telle quelle)")
        return
    territories = [t["id"] for t in client.get_all("/v1/territories")]
    print(f"    aucune → tous les territoires ({len(territories)}), nouveaux territoires compris")
    summary.planned += 1
    if not client.apply:
        return
    client.request("POST", "/v2/appAvailabilities", body={
        "data": {
            "type": "appAvailabilities",
            "attributes": {"availableInNewTerritories": True},
            "relationships": {
                "app": {"data": {"type": "apps", "id": app_id}},
                "territoryAvailabilities": {"data": [
                    {"type": "territoryAvailabilities", "id": f"${{{code}}}"} for code in territories]},
            },
        },
        "included": [{
            "type": "territoryAvailabilities", "id": f"${{{code}}}",
            "attributes": {"available": True},
            "relationships": {"territory": {"data": {"type": "territories", "id": code}}},
        } for code in territories],
    })
    summary.written += 1


def add_standing_todos(summary: Summary, privacy_url: str | None) -> None:
    """Ce que l’API publique ne couvre pas (README, sections 4, 5, 7 et 8)."""
    summary.todo(
        "Confidentialité de l’app (étiquette « App Privacy »)",
        "App Store Connect › Apps › OptiHoraire › Confidentialité de l’app (barre latérale)",
        f"URL de la politique : {privacy_url or 'privacy_url.txt'}\n"
        "« Collectez-vous des données à partir de cette app ? » → « Non, nous ne collectons pas de "
        "données à partir de cette app. »\nEnregistrer, puis Publier : l’étiquette affiche "
        "« Aucune donnée collectée » (docs/confidentialite.html : aucune collecte).")
    summary.todo(
        "Accord des apps payantes, banque et fiscalité",
        "App Store Connect › Entreprise (Business) › Accords",
        "Accepter l’accord « Apps payantes », puis remplir les informations bancaires et fiscales : "
        "sans cela, les abonnements ne peuvent pas être vendus.")
    summary.todo(
        "Statut de commerçant (DSA, Union européenne)",
        "App Store Connect › Entreprise › Accords › Conformité (ou Apps › OptiHoraire › Conformité de l’app)",
        "Avec un abonnement payant, déclarer le statut de commerçant (adresse, téléphone, courriel "
        "vérifiés) ; sinon, l’app n’est pas vendue dans l’UE (README, section 7).")
    summary.todo(
        "Classification par âge : vérifier le résultat",
        "App Store Connect › Apps › OptiHoraire › Informations sur l’app › Classification par âge",
        "Le résultat calculé doit être 4+ partout ; répondre aux éventuelles nouvelles questions "
        "signalées plus haut.")
    summary.todo(
        "Accessibilité (facultatif, après la sortie)",
        "App Store Connect › Apps › OptiHoraire › Accessibilité de l’app",
        "Déclarations par appareil selon AppStore/README.md, section 5 (seul « Interface sombre » "
        "est déjà vérifié) ; publiables une fois une version en ligne.")
    summary.todo(
        "Lier les abonnements et envoyer à la revue",
        "App Store Connect › Apps › OptiHoraire › iOS › 1.0 › Achats intégrés et abonnements › Sélectionner",
        "Cocher les quatre abonnements, puis « Ajouter pour la revue » / « Soumettre » vous-même : "
        "ces scripts ne soumettent jamais rien.")


def pick_app_info(app_infos: list[dict]) -> dict | None:
    def state(info: dict) -> str:
        attributes = info.get("attributes", {})
        return attributes.get("state") or attributes.get("appStoreState") or ""

    editable = [info for info in app_infos if state(info) not in FROZEN_APP_INFO_STATES]
    return editable[0] if editable else None


def run(args: argparse.Namespace, locales: list[Locale], copyright_text: str | None,
        extras: dict[str, str | None] | None = None) -> int:
    extras = extras or {}
    missing = [name for name in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY") if not os.environ.get(name)]
    if missing:
        print(f"Variables d’environnement manquantes : {', '.join(missing)}", file=sys.stderr)
        return 2
    client = Client(
        os.environ["ASC_KEY_ID"],
        os.environ["ASC_ISSUER_ID"],
        load_private_key(os.environ["ASC_PRIVATE_KEY"]),
        apply=args.apply,
    )
    summary = Summary()

    app = client.request("GET", f"/v1/apps/{args.app_id}")["data"]
    bundle_id = app["attributes"].get("bundleId")
    print(f"App {args.app_id} : {app['attributes'].get('name')} ({bundle_id}), "
          f"langue principale {app['attributes'].get('primaryLocale')}")
    if bundle_id != args.bundle_id:
        print(f"Identifiant de paquet inattendu : {bundle_id} (attendu {args.bundle_id}). Arrêt.", file=sys.stderr)
        return 1

    primary_locale = app["attributes"].get("primaryLocale") or "fr-CA"

    # 0. App : droits sur le contenu, URL d’accessibilité.
    step(summary, "app", sync_app_attributes, client, app, extras.get("accessibility_url"), summary)

    # 1. Informations de l’app (nom, sous-titre, confidentialité) : communes à toutes les plateformes.
    app_info = pick_app_info(client.get_all(f"/v1/apps/{args.app_id}/appInfos"))
    if app_info is None:
        summary.skipped.append("appInfos : aucune fiche modifiable (déjà en revue ou publiée)")
    else:
        step(summary, "catégories", sync_categories, client, app_info["id"], summary)
        step(summary, "classification par âge", sync_age_rating, client, app_info["id"], summary)
        sync_localizations(
            client,
            label=f"Informations de l’app (appInfo {app_info['id']})",
            list_path=f"/v1/appInfos/{app_info['id']}/appInfoLocalizations",
            resource_type="appInfoLocalizations",
            parent_relationship="appInfo",
            parent_type="appInfos",
            parent_id=app_info["id"],
            wanted_by_locale={l.code: l.app_info for l in locales},
            summary=summary,
        )

    # 2. Version de chaque plateforme.
    for platform in args.platforms:
        versions = client.get_all(
            f"/v1/apps/{args.app_id}/appStoreVersions", params={"filter[platform]": platform}
        )
        version = next((v for v in versions if v["attributes"].get("versionString") == args.version), None)
        if version is None:
            summary.skipped.append(f"{platform} : aucune version {args.version} (créez-la dans App Store Connect)")
            continue
        attributes = version["attributes"]
        state = attributes.get("appVersionState") or attributes.get("appStoreState")
        first_release = len(versions) == 1
        print(f"\n{platform} {args.version} (appStoreVersion {version['id']}, état {state})")
        editable = state in EDITABLE_VERSION_STATES

        wanted_by_locale: dict[str, dict[str, str]] = {}
        for locale in locales:
            wanted = dict(locale.version)
            if first_release:
                # « Nouveautés » n’existe pas pour la première version d’une plateforme.
                wanted.pop("whatsNew", None)
            if not editable:
                # Seul le texte promotionnel se modifie hors d’un état modifiable.
                wanted = {k: v for k, v in wanted.items() if k == "promotionalText"}
            wanted_by_locale[locale.code] = wanted
        if not editable:
            summary.skipped.append(f"{platform} : état {state}, seul le texte promotionnel est comparé")

        if editable and copyright_text is not None and attributes.get("copyright") != copyright_text:
            print("  Version")
            describe_change("copyright", attributes.get("copyright"), copyright_text)
            summary.planned += 1
            if client.apply:
                client.request(
                    "PATCH",
                    f"/v1/appStoreVersions/{version['id']}",
                    body={"data": {"type": "appStoreVersions", "id": version["id"],
                                   "attributes": {"copyright": copyright_text}}},
                )
                summary.written += 1

        remote_localizations = sync_localizations(
            client,
            label="Localisations de la version",
            list_path=f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations",
            resource_type="appStoreVersionLocalizations",
            parent_relationship="appStoreVersion",
            parent_type="appStoreVersions",
            parent_id=version["id"],
            wanted_by_locale=wanted_by_locale,
            summary=summary,
        )
        if editable:
            step(summary, f"{platform} revue", sync_review_detail, client, version["id"],
                 extras.get("review_notes"), summary)
        step(summary, f"{platform} build et captures", inspect_version, client, platform, version["id"],
             remote_localizations, primary_locale, summary)

    # 3. Prix et disponibilité (communs à toutes les plateformes).
    print("\nPrix et disponibilité")
    step(summary, "prix de l’app", sync_app_price, client, args.app_id, summary)
    step(summary, "disponibilité", sync_app_availability, client, args.app_id, summary)

    add_standing_todos(summary, extras.get("privacy_url"))
    return finish(args, summary)


def finish(args: argparse.Namespace, summary: Summary) -> int:
    print_manual(summary)
    print()
    for note in summary.skipped:
        print(f"Note : {note}")
    for failure in summary.failed:
        print(f"Échec : {failure}")
    if args.apply:
        print(f"{summary.written} écriture(s) effectuée(s). Rien n’a été soumis à la revue.")
    else:
        print(f"Dry-run : {summary.planned} écriture(s) prévue(s), aucune effectuée. "
              "Relancez avec --apply pour les appliquer.")
    return 1 if summary.failed else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--apply", action="store_true", help="écrire dans App Store Connect (sinon dry-run)")
    parser.add_argument("--check", action="store_true", help="vérifier les fichiers seulement, sans réseau")
    parser.add_argument("--metadata", type=Path, default=DEFAULT_METADATA, help="dossier des métadonnées")
    parser.add_argument("--app-id", default=os.environ.get("ASC_APP_ID", DEFAULT_APP_ID))
    parser.add_argument("--bundle-id", default=os.environ.get("BUNDLE_ID", DEFAULT_BUNDLE_ID))
    parser.add_argument("--version", default=DEFAULT_VERSION, help="versionString visée (défaut 1.0)")
    parser.add_argument("--platforms", default=",".join(PLATFORMS),
                        help="plateformes séparées par des virgules (IOS inclut Apple Watch)")
    parser.add_argument("--locales", default="", help="limiter à ces langues, ex. fr-CA,en-US")
    parser.add_argument("--allow-placeholders", action="store_true",
                        help="permettre --apply malgré les marqueurs REMPLACER / À DÉFINIR")
    args = parser.parse_args()
    args.platforms = [p.strip().upper() for p in args.platforms.split(",") if p.strip()]
    unknown = set(args.platforms) - set(PLATFORMS)
    if unknown:
        parser.error(f"plateforme inconnue : {', '.join(sorted(unknown))}")
    if args.apply and args.check:
        parser.error("--apply et --check s’excluent")

    only = [code.strip() for code in args.locales.split(",") if code.strip()] or None
    locales, copyright_text = load_metadata(args.metadata, only)
    if not locales:
        print("Aucune langue trouvée.", file=sys.stderr)
        return 1
    errors, warnings = check(locales, copyright_text)
    extras, extra_errors, extra_warnings = load_extras(args.metadata, locales)
    errors += extra_errors
    warnings += extra_warnings
    print_lengths(locales)
    if args.check:
        print("[promotions]")
        promo_errors, promo_warnings = check_promotions(DEFAULT_PROMOTIONS)
        errors += promo_errors
        warnings += promo_warnings
    for warning in warnings:
        print(f"Avertissement : {warning}")
    for error in errors:
        print(f"Erreur : {error}", file=sys.stderr)
    if errors:
        return 1
    if args.check:
        print("Fichiers conformes aux limites.")
        return 0
    if args.apply and any("à remplacer" in w for w in warnings) and not args.allow_placeholders:
        print("Des marqueurs provisoires (REMPLACER, À DÉFINIR, TO DEFINE) restent : "
              "remplacez-les avant --apply.", file=sys.stderr)
        return 1
    try:
        return run(args, locales, copyright_text, extras)
    except RuntimeError as error:
        print(f"Erreur : {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
