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

Dépendances : PyJWT, cryptography, requests.
Référence : https://developer.apple.com/documentation/appstoreconnectapi
"""

from __future__ import annotations

import argparse
import difflib
import os
import sys
import time
from dataclasses import dataclass, field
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

    def request(self, method: str, path: str, *, params: dict | None = None, body: dict | None = None) -> dict:
        # Garde-fou : ce script ne touche jamais aux soumissions à la revue.
        lowered = path.lower()
        if "submission" in lowered or "reviewsubmission" in lowered:
            raise RuntimeError(f"Requête refusée par le garde-fou (soumission) : {method} {path}")
        if method != "GET" and not self.apply:
            raise RuntimeError("Écriture demandée en mode dry-run")
        url = path if path.startswith("https://") else f"{API}{path}"
        for attempt in range(4):
            response = self._session.request(
                method,
                url,
                params=params,
                json=body,
                headers={"Authorization": f"Bearer {self._bearer()}"},
                timeout=60,
            )
            if response.status_code == 429 or response.status_code >= 500:
                time.sleep(2 ** attempt * 2)
                continue
            break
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

    def get_all(self, path: str, params: dict | None = None) -> list[dict]:
        items: list[dict] = []
        page = self.request("GET", path, params={**(params or {}), "limit": 200})
        while True:
            items.extend(page.get("data", []))
            next_url = page.get("links", {}).get("next")
            if not next_url:
                return items
            page = self.request("GET", next_url)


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


def pick_app_info(app_infos: list[dict]) -> dict | None:
    def state(info: dict) -> str:
        attributes = info.get("attributes", {})
        return attributes.get("state") or attributes.get("appStoreState") or ""

    editable = [info for info in app_infos if state(info) not in FROZEN_APP_INFO_STATES]
    return editable[0] if editable else None


def run(args: argparse.Namespace, locales: list[Locale], copyright_text: str | None) -> int:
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

    # 1. Informations de l’app (nom, sous-titre, confidentialité) : communes à toutes les plateformes.
    app_info = pick_app_info(client.get_all(f"/v1/apps/{args.app_id}/appInfos"))
    if app_info is None:
        summary.skipped.append("appInfos : aucune fiche modifiable (déjà en revue ou publiée)")
    else:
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

        sync_localizations(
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

    print()
    for note in summary.skipped:
        print(f"Note : {note}")
    if args.apply:
        print(f"{summary.written} écriture(s) effectuée(s). Rien n’a été soumis à la revue.")
    else:
        print(f"Dry-run : {summary.planned} écriture(s) prévue(s), aucune effectuée. "
              "Relancez avec --apply pour les appliquer.")
    return 0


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
        return run(args, locales, copyright_text)
    except RuntimeError as error:
        print(f"Erreur : {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
