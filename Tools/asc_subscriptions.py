#!/usr/bin/env python3
"""Crée ou met à jour les abonnements d’OptiHoraire dans App Store Connect.

Source : AppStore/README.md (section 8) et AppStore/promotions/abonnements/.
Idempotent : chaque élément est lu avant d’être créé ou modifié.

  - groupe d’abonnements « OptiHoraire » (subscriptionGroups) et ses
    localisations (fr-CA, fr-FR, en-US : nom affiché « OptiHoraire » ; nom
    de l’app affiché = nom de l’app, donc pas de customAppName)
  - les quatre abonnements : nom de référence, durée, niveau (Pro = 1,
    Plus = 2), Partage familial (Plus seulement : irréversible, jamais sur
    Pro), note pour la revue, localisations (nom affiché, description)
  - disponibilité de chaque abonnement dans tous les territoires, si aucune
    n’est configurée
  - prix : point de prix canadien le plus proche du prix de référence, puis
    égalisation d’Apple pour les autres territoires ; un prix n’est écrit que
    là où il n’en existe aucun (--force-prices pour remplacer un prix
    différent : les abonnés existants seraient touchés)
  - offre de lancement : essai gratuit de 2 semaines, nouveaux abonnés, dans
    tous les territoires où l’abonnement est offert, si absente

Ne crée ni codes d’offre, ni offres de reconquête (réglages encore
approximatifs dans AppStore/promotions) : ils sont listés à la fin, avec la
capture de revue et les autres étapes manuelles. Ne soumet jamais rien à la
revue et refuse toute ressource de soumission.

Modes :
  python3 Tools/asc_subscriptions.py --check   vérifie les fichiers, sans réseau
  python3 Tools/asc_subscriptions.py           dry-run : lit l’API, affiche le plan
  python3 Tools/asc_subscriptions.py --apply   écrit

Authentification : ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY (voir
asc_metadata.py). Dépendances : PyJWT, cryptography, requests.
Référence : https://developer.apple.com/documentation/appstoreconnectapi
"""

from __future__ import annotations

import argparse
import os
import sys
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from asc_metadata import (  # noqa: E402
    DEFAULT_APP_ID,
    DEFAULT_BUNDLE_ID,
    PLACEHOLDER,
    ROOT,
    TEXT_MARKERS,
    Client,
    Summary,
    finish,
    load_private_key,
    read_field,
    related_id,
    step,
    sync_localizations,
)

TEXTS = ROOT / "AppStore" / "promotions" / "abonnements"
GROUP_REFERENCE_NAME = "OptiHoraire"
GROUP_DISPLAY_NAME = "OptiHoraire"
BASE_TERRITORY = "CAN"
PREFIX = "ca.jeremypichette.optihoraire."
# fr-FR reprend les textes fr-CA (README, section 8 : « fr-CA, fr-FR »).
LOCALE_SOURCES = {"fr-CA": "fr-CA", "fr-FR": "fr-CA", "en-US": "en-US"}
# Limites App Store Connect : nom affiché 2 à 30, description 45, note de revue 4000.
DISPLAY_NAME_LIMITS = (2, 30)
DESCRIPTION_LIMIT = 45
REVIEW_NOTE_LIMIT = 4000

# Notes de revue en anglais : l’équipe de revue d’Apple lit l’anglais.
REVIEW_NOTE_PLUS = (
    "Unlocks importing device calendars, several imported calendars, adding the generated "
    "schedule to the agenda, assignments and exams with their reminders, the Live Activity "
    "on iPhone, and planning with up to 40 courses. 14-day free trial. Testable in sandbox. "
    "Subscription screen: Settings › Subscription › “Explore Plus and Pro” "
    "(French: Réglages › Abonnement › “Découvrir Plus et Pro”)."
)
REVIEW_NOTE_PRO = (
    "Everything in Plus, plus unlimited planning and schedule scenarios (compare scenarios, "
    "lock sessions). 14-day free trial. Testable in sandbox. Subscription screen: Settings › "
    "Subscription › “Explore Plus and Pro” (French: Réglages › Abonnement › "
    "“Découvrir Plus et Pro”)."
)
# Offre de lancement (README, section 8) : SubscriptionOfferDuration / SubscriptionOfferMode.
INTRO_OFFER = {"offerMode": "FREE_TRIAL", "duration": "TWO_WEEKS", "numberOfPeriods": 1}
# États dans lesquels la durée d’un abonnement peut encore changer.
PERIOD_EDITABLE_STATES = {"MISSING_METADATA", "READY_TO_SUBMIT", "DEVELOPER_ACTION_NEEDED", "REJECTED"}


@dataclass(frozen=True)
class Product:
    key: str            # dossier dans AppStore/promotions/abonnements
    name: str           # nom de référence (interne)
    period: str         # SubscriptionPeriod
    level: int          # groupLevel : 1 = le plus complet
    family: bool        # Partage familial
    price_cad: float    # prix de référence au Canada
    review_note: str

    @property
    def product_id(self) -> str:
        return PREFIX + self.key


# Ordre de création : Pro d’abord, pour que les niveaux attribués d’office
# suivent déjà le README.
PRODUCTS = [
    Product("pro.monthly", "Pro mensuel", "ONE_MONTH", 1, False, 6.99, REVIEW_NOTE_PRO),
    Product("pro.yearly", "Pro annuel", "ONE_YEAR", 1, False, 49.99, REVIEW_NOTE_PRO),
    Product("plus.monthly", "Plus mensuel", "ONE_MONTH", 2, True, 1.99, REVIEW_NOTE_PLUS),
    Product("plus.yearly", "Plus annuel", "ONE_YEAR", 2, True, 12.99, REVIEW_NOTE_PLUS),
]


# --------------------------------------------------------------------------
# Fichiers


def load_texts(folder: Path = TEXTS) -> tuple[dict[str, dict[str, dict[str, str]]], list[str]]:
    """{clé produit: {langue: {name, description}}}, erreurs."""
    texts: dict[str, dict[str, dict[str, str]]] = {}
    errors: list[str] = []
    for product in PRODUCTS:
        texts[product.key] = {}
        for locale, source in LOCALE_SOURCES.items():
            base = folder / product.key / source
            name_file, description_file = base / "display_name.txt", base / "description.txt"
            if not name_file.is_file() or not description_file.is_file():
                errors.append(f"{product.key}/{source} : display_name.txt ou description.txt absent")
                continue
            name, description = read_field(name_file), read_field(description_file)
            low, high = DISPLAY_NAME_LIMITS
            if not low <= len(name) <= high:
                errors.append(f"{product.key}/{source}/display_name.txt : {len(name)} caractères (de {low} à {high})")
            if not 1 <= len(description) <= DESCRIPTION_LIMIT:
                errors.append(f"{product.key}/{source}/description.txt : {len(description)} caractères "
                              f"(maximum {DESCRIPTION_LIMIT})")
            for marker in TEXT_MARKERS:
                if marker in name or marker in description:
                    errors.append(f"{product.key}/{source} : marqueur {marker} à remplacer")
            texts[product.key][locale] = {"name": name, "description": description}
    for product in PRODUCTS:
        if len(product.review_note) > REVIEW_NOTE_LIMIT:
            errors.append(f"{product.key} : note de revue trop longue")
    return texts, errors


# --------------------------------------------------------------------------
# Fonctions pures (testables sans réseau)


def closest_price_point(points: list[dict], target: float) -> dict | None:
    """Le point de prix dont customerPrice est le plus proche de `target` (le moins cher à égalité)."""
    best, best_key = None, None
    for point in points:
        try:
            price = float(point.get("attributes", {}).get("customerPrice"))
        except (TypeError, ValueError):
            continue
        key = (abs(price - target), price)
        if best_key is None or key < best_key:
            best, best_key = point, key
    return best


def plan_subscription_attributes(remote: dict | None, product: Product) -> tuple[dict, list[str]]:
    """(attributs à écrire, avertissements). remote=None : création."""
    wanted = {
        "name": product.name,
        "subscriptionPeriod": product.period,
        "groupLevel": product.level,
        "reviewNote": product.review_note,
    }
    if product.family:
        wanted["familySharable"] = True
    if remote is None:
        return {"productId": product.product_id, **wanted, "familySharable": product.family}, []
    warnings: list[str] = []
    delta = {k: v for k, v in wanted.items() if remote.get(k) != v}
    if "subscriptionPeriod" in delta and remote.get("state") not in PERIOD_EDITABLE_STATES:
        warnings.append(f"{product.key} : durée {remote.get('subscriptionPeriod')} ≠ {product.period}, "
                        f"non modifiable dans l’état {remote.get('state')}")
        delta.pop("subscriptionPeriod")
    if remote.get("familySharable") and not product.family:
        # Irréversible : on ne peut que le signaler.
        warnings.append(f"{product.key} : Partage familial activé dans App Store Connect alors que le README "
                        "le veut désactivé (irréversible)")
    return delta, warnings


def active_price_points(prices: list[dict], today: str | None = None) -> dict[str, set[str]]:
    """territoire → points de prix en vigueur (le plus récent déjà commencé) ou prévus."""
    today = today or date.today().isoformat()
    by_territory: dict[str, list[tuple[str, str]]] = {}
    for price in prices:
        territory, point = related_id(price, "territory"), related_id(price, "subscriptionPricePoint")
        if territory and point:
            start = price.get("attributes", {}).get("startDate") or ""
            by_territory.setdefault(territory, []).append((start, point))
    result: dict[str, set[str]] = {}
    for territory, entries in by_territory.items():
        started = [e for e in entries if e[0] <= today]
        points = {point for start, point in entries if start > today}
        if started:
            points.add(max(started)[1])
        result[territory] = points
    return result


def plan_prices(
    territories: list[str],
    wanted_points: dict[str, str],
    existing: dict[str, set[str]],
    force: bool,
) -> tuple[dict[str, str], list[str], list[str]]:
    """Prix à créer par territoire.

    wanted_points : territoire → id du point de prix voulu ;
    existing : territoire → ids des points de prix déjà en place (en vigueur ou prévus).
    Renvoie (territoire → point à écrire, territoires différents laissés tels quels,
    territoires sans point égalisé).
    """
    create: dict[str, str] = {}
    kept: list[str] = []
    missing: list[str] = []
    for territory in territories:
        point = wanted_points.get(territory)
        if point is None:
            missing.append(territory)
            continue
        current = existing.get(territory, set())
        if not current:
            create[territory] = point
        elif point not in current:
            if force:
                create[territory] = point
            else:
                kept.append(territory)
    return create, kept, missing


def plan_intro_offers(territories: list[str], offers: list[dict]) -> tuple[list[str], list[str]]:
    """(territoires où créer l’essai gratuit, avertissements).

    On ne complète que si aucune offre n’existe ou si toutes les offres en
    place sont déjà l’essai voulu (reprise d’une exécution interrompue).
    """
    covered: set[str] = set()
    different: list[str] = []
    for offer in offers:
        attributes = offer.get("attributes", {})
        territory = related_id(offer, "territory")
        if territory:
            covered.add(territory)
        if any(attributes.get(k) != v for k, v in INTRO_OFFER.items()):
            different.append(territory or offer.get("id", "?"))
    if different:
        return [], [f"offres de lancement différentes déjà en place ({', '.join(sorted(different)[:8])}…) : "
                    "laissées telles quelles"]
    return [t for t in territories if t not in covered], []


# --------------------------------------------------------------------------
# API


@dataclass
class Context:
    client: Client
    app_id: str
    summary: Summary
    texts: dict
    force_prices: bool
    territories: list[str] = field(default_factory=list)


def all_territories(ctx: Context) -> list[str]:
    if not ctx.territories:
        ctx.territories = sorted(t["id"] for t in ctx.client.get_all("/v1/territories"))
    return ctx.territories


def ensure_group(ctx: Context) -> str | None:
    client, summary = ctx.client, ctx.summary
    groups = client.get_all(f"/v1/apps/{ctx.app_id}/subscriptionGroups")
    group = next((g for g in groups if g["attributes"].get("referenceName") == GROUP_REFERENCE_NAME), None)
    print(f"Groupe d’abonnements « {GROUP_REFERENCE_NAME} »")
    if group is None:
        others = [g["attributes"].get("referenceName") for g in groups]
        print("  absent → création" + (f" (autres groupes : {', '.join(others)})" if others else ""))
        summary.planned += 1
        if not client.apply:
            print(f"  localisations {', '.join(LOCALE_SOURCES)} : « {GROUP_DISPLAY_NAME} » (après la création)")
            return None
        group = client.request("POST", "/v1/subscriptionGroups", body={"data": {
            "type": "subscriptionGroups", "attributes": {"referenceName": GROUP_REFERENCE_NAME},
            "relationships": {"app": {"data": {"type": "apps", "id": ctx.app_id}}}}})["data"]
        summary.written += 1
    else:
        print(f"  existe (id {group['id']})")
    step(summary, "localisations du groupe", sync_localizations, client,
         label="Localisations du groupe",
         list_path=f"/v1/subscriptionGroups/{group['id']}/subscriptionGroupLocalizations",
         resource_type="subscriptionGroupLocalizations",
         parent_relationship="subscriptionGroup", parent_type="subscriptionGroups", parent_id=group["id"],
         wanted_by_locale={locale: {"name": GROUP_DISPLAY_NAME} for locale in LOCALE_SOURCES},
         summary=summary)
    return group["id"]


def find_subscriptions(ctx: Context, group_id: str | None) -> dict[str, dict]:
    """productId → abonnement, dans tous les groupes de l’app (pour repérer un produit mal rangé)."""
    found: dict[str, dict] = {}
    for group in ctx.client.get_all(f"/v1/apps/{ctx.app_id}/subscriptionGroups"):
        for item in ctx.client.get_all(f"/v1/subscriptionGroups/{group['id']}/subscriptions"):
            item["_group"] = group["id"]
            found[item["attributes"].get("productId")] = item
    for product_id, item in found.items():
        if product_id.startswith(PREFIX) and group_id and item["_group"] != group_id:
            ctx.summary.skipped.append(f"{product_id} est dans un autre groupe ({item['_group']}) : non déplacé")
    return found


def sync_subscription(ctx: Context, product: Product, remote: dict | None, group_id: str | None) -> str | None:
    client, summary = ctx.client, ctx.summary
    print(f"\n{product.name} — {product.product_id}")
    attributes = remote["attributes"] if remote else None
    if attributes:
        print(f"  état {attributes.get('state')}, niveau {attributes.get('groupLevel')}, "
              f"Partage familial {attributes.get('familySharable')}")
    delta, warnings = plan_subscription_attributes(attributes, product)
    for warning in warnings:
        print(f"  Avertissement : {warning}")
        summary.skipped.append(warning)
    if remote is None:
        print("  absent → création")
    for key, value in delta.items():
        print(f"      {key} : {(attributes or {}).get(key)!r}  →  {value!r}")
    if delta.get("familySharable") is True and attributes is not None:
        print("      (le Partage familial ne pourra plus être désactivé)")
    subscription_id = remote["id"] if remote else None
    if delta:
        summary.planned += 1
        if client.apply:
            if remote is None:
                if group_id is None:
                    raise RuntimeError("groupe introuvable")
                created = client.request("POST", "/v1/subscriptions", body={"data": {
                    "type": "subscriptions", "attributes": delta,
                    "relationships": {"group": {"data": {"type": "subscriptionGroups", "id": group_id}}}}})
                subscription_id = created["data"]["id"]
            else:
                client.request("PATCH", f"/v1/subscriptions/{subscription_id}", body={"data": {
                    "type": "subscriptions", "id": subscription_id, "attributes": delta}})
            summary.written += 1
    if subscription_id is None:
        print("  (localisations, disponibilité, prix et offre calculés après la création, avec --apply)")
        return None

    step(summary, f"{product.key} localisations", sync_localizations, client,
         label="Localisations",
         list_path=f"/v1/subscriptions/{subscription_id}/subscriptionLocalizations",
         resource_type="subscriptionLocalizations",
         parent_relationship="subscription", parent_type="subscriptions", parent_id=subscription_id,
         wanted_by_locale=ctx.texts[product.key], summary=summary)
    territories = step(summary, f"{product.key} disponibilité", sync_availability, ctx, product, subscription_id)
    if territories is None:
        territories = all_territories(ctx)
    step(summary, f"{product.key} prix", sync_prices, ctx, product, subscription_id, territories)
    step(summary, f"{product.key} offre de lancement", sync_intro_offer, ctx, product, subscription_id, territories)
    step(summary, f"{product.key} capture de revue", check_review_screenshot, ctx, product, subscription_id)
    return subscription_id


def sync_availability(ctx: Context, product: Product, subscription_id: str) -> list[str]:
    client, summary = ctx.client, ctx.summary
    availability = client.get_one(f"/v1/subscriptions/{subscription_id}/subscriptionAvailability")
    if availability is not None:
        territories = sorted(t["id"] for t in client.get_all(
            f"/v1/subscriptionAvailabilities/{availability['id']}/availableTerritories"))
        print(f"  Disponibilité : {len(territories)} territoire(s) (laissée telle quelle)")
        return territories
    territories = all_territories(ctx)
    print(f"  Disponibilité : aucune → tous les territoires ({len(territories)}), nouveaux compris")
    summary.planned += 1
    if client.apply:
        client.request("POST", "/v1/subscriptionAvailabilities", body={"data": {
            "type": "subscriptionAvailabilities",
            "attributes": {"availableInNewTerritories": True},
            "relationships": {
                "subscription": {"data": {"type": "subscriptions", "id": subscription_id}},
                "availableTerritories": {"data": [{"type": "territories", "id": t} for t in territories]},
            }}})
        summary.written += 1
    return territories


def sync_prices(ctx: Context, product: Product, subscription_id: str, territories: list[str]) -> None:
    client, summary = ctx.client, ctx.summary
    base_points = client.get_all(f"/v1/subscriptions/{subscription_id}/pricePoints",
                                 params={"filter[territory]": BASE_TERRITORY})
    base = closest_price_point(base_points, product.price_cad)
    if base is None:
        raise RuntimeError("aucun point de prix pour CAN")
    base_price = base["attributes"]["customerPrice"]
    print(f"  Prix : référence {product.price_cad:.2f} CAD → point CAN {base_price}")
    if abs(float(base_price) - product.price_cad) > 0.005:
        summary.skipped.append(f"{product.key} : {product.price_cad:.2f} CAD n’existe pas, point le plus "
                               f"proche {base_price} CAD")
    wanted = {BASE_TERRITORY: base["id"]}
    for point in client.get_all(f"/v1/subscriptionPricePoints/{base['id']}/equalizations",
                                params={"include": "territory"}):
        territory = related_id(point, "territory")
        if territory:
            wanted.setdefault(territory, point["id"])
    prices = client.get_all(f"/v1/subscriptions/{subscription_id}/prices",
                            params={"include": "territory,subscriptionPricePoint"})
    existing = active_price_points(prices)
    create, kept, missing = plan_prices(territories, wanted, existing, ctx.force_prices)
    print(f"    {len(existing)} territoire(s) déjà tarifé(s), {len(create)} prix à créer"
          + (f", {len(kept)} différent(s) laissé(s) (--force-prices pour remplacer)" if kept else "")
          + (f", {len(missing)} sans point égalisé : {', '.join(missing[:10])}" if missing else ""))
    if kept:
        summary.skipped.append(f"{product.key} : prix différents laissés dans {len(kept)} territoire(s) "
                               f"({', '.join(sorted(kept)[:10])}…)")
    if not create:
        return
    summary.planned += 1
    if not client.apply:
        return
    # Le territoire de base d’abord.
    for territory in sorted(create, key=lambda t: (t != BASE_TERRITORY, t)):
        client.request("POST", "/v1/subscriptionPrices", body={"data": {
            "type": "subscriptionPrices",
            "attributes": {"startDate": None, "preserveCurrentPrice": False},
            "relationships": {
                "subscription": {"data": {"type": "subscriptions", "id": subscription_id}},
                "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": create[territory]}},
                "territory": {"data": {"type": "territories", "id": territory}},
            }}})
    summary.written += 1


def sync_intro_offer(ctx: Context, product: Product, subscription_id: str, territories: list[str]) -> None:
    client, summary = ctx.client, ctx.summary
    offers = client.get_all(f"/v1/subscriptions/{subscription_id}/introductoryOffers",
                            params={"include": "territory"})
    create, warnings = plan_intro_offers(territories, offers)
    for warning in warnings:
        print(f"  Avertissement : {warning}")
        summary.skipped.append(f"{product.key} : {warning}")
    print(f"  Offre de lancement (essai gratuit, 2 semaines) : {len(offers)} en place, {len(create)} à créer")
    if not create:
        return
    summary.planned += 1
    if not client.apply:
        return
    for territory in create:
        client.request("POST", "/v1/subscriptionIntroductoryOffers", body={"data": {
            "type": "subscriptionIntroductoryOffers",
            "attributes": {**INTRO_OFFER, "startDate": None, "endDate": None},
            "relationships": {
                "subscription": {"data": {"type": "subscriptions", "id": subscription_id}},
                "territory": {"data": {"type": "territories", "id": territory}},
            }}})
    summary.written += 1


def check_review_screenshot(ctx: Context, product: Product, subscription_id: str) -> None:
    screenshot = ctx.client.get_one(f"/v1/subscriptions/{subscription_id}/appStoreReviewScreenshot")
    print(f"  Capture pour la revue : {'présente' if screenshot else 'absente'}")
    if screenshot is None:
        ctx.summary.todo(
            "Captures pour la revue des abonnements",
            "App Store Connect › Apps › OptiHoraire › Monétisation › Abonnements › OptiHoraire › "
            "[abonnement] › Informations pour la revue › Capture d’écran",
            "Capture de l’écran d’abonnement (Réglages › Abonnement › « Découvrir Plus et Pro »), "
            "taille iPhone ou iPad, pour chacun des abonnements sans capture.")


def add_todos(summary: Summary) -> None:
    summary.todo(
        "Codes d’offre (campagnes de la rentrée et des enseignants)",
        "Monétisation › Abonnements › OptiHoraire › [Plus annuel | Pro mensuel] › Codes d’offre › Créer",
        "Réglages dans AppStore/promotions/codes/*/offre.txt (prix « environ », renouvellement à "
        "décider) : à créer à la main au moment de la campagne, une fois l’app en vente.")
    summary.todo(
        "Offres de reconquête (win-back)",
        "Monétisation › Abonnements › OptiHoraire › [abonnement] › Offres de reconquête",
        "AppStore/promotions/reconquete/pro.txt et plus.txt ; possibles seulement une fois les "
        "abonnements approuvés ; programmer fin juillet et fin novembre.")
    summary.todo(
        "Prix : vérifier",
        "Monétisation › Abonnements › OptiHoraire › [abonnement] › Prix de l’abonnement",
        "Canada : 1,99 / 12,99 / 6,99 / 49,99 $ CA ; les autres pays suivent l’égalisation d’Apple.")
    summary.todo(
        "Lier les abonnements à la version 1.0",
        "Apps › OptiHoraire › iOS › 1.0 › Achats intégrés et abonnements › Sélectionner",
        "Cocher les quatre abonnements avant d’envoyer la version à la revue (étape manuelle).")
    summary.todo(
        "Accord des apps payantes",
        "App Store Connect › Entreprise (Business) › Accords",
        "Accord « Apps payantes » actif, banque et fiscalité remplies : sinon les abonnements restent "
        "invendables.")
    summary.todo(
        "Achats intégrés mis en avant (facultatif)",
        "Monétisation › Promotions sur l’App Store",
        "Image 1024 × 1024 par abonnement (README, section 9.4) ; ordre : Plus annuel, Pro annuel, "
        "Plus mensuel, Pro mensuel.")


def run(args: argparse.Namespace, texts: dict) -> int:
    missing = [name for name in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY") if not os.environ.get(name)]
    if missing:
        print(f"Variables d’environnement manquantes : {', '.join(missing)}", file=sys.stderr)
        return 2
    client = Client(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"],
                    load_private_key(os.environ["ASC_PRIVATE_KEY"]), apply=args.apply)
    summary = Summary()
    app = client.request("GET", f"/v1/apps/{args.app_id}")["data"]
    bundle_id = app["attributes"].get("bundleId")
    print(f"App {args.app_id} : {app['attributes'].get('name')} ({bundle_id})")
    if bundle_id != args.bundle_id:
        print(f"Identifiant de paquet inattendu : {bundle_id} (attendu {args.bundle_id}). Arrêt.", file=sys.stderr)
        return 1
    ctx = Context(client, args.app_id, summary, texts, args.force_prices)
    group_id = step(summary, "groupe", ensure_group, ctx)
    found = step(summary, "lecture des abonnements", find_subscriptions, ctx, group_id) or {}
    for product in PRODUCTS:
        if args.only and product.key not in args.only:
            continue
        remote = found.get(product.product_id)
        if remote is not None and group_id and remote["_group"] != group_id:
            print(f"\n{product.product_id} : dans un autre groupe, ignoré")
            continue
        step(summary, product.key, sync_subscription, ctx, product, remote, group_id)
    add_todos(summary)
    return finish(args, summary)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--apply", action="store_true", help="écrire dans App Store Connect (sinon dry-run)")
    parser.add_argument("--check", action="store_true", help="vérifier les fichiers seulement, sans réseau")
    parser.add_argument("--force-prices", action="store_true",
                        help="remplacer aussi les prix existants différents (touche les abonnés en place)")
    parser.add_argument("--only", default="", help="limiter à ces produits, ex. plus.monthly,pro.yearly")
    parser.add_argument("--app-id", default=os.environ.get("ASC_APP_ID", DEFAULT_APP_ID))
    parser.add_argument("--bundle-id", default=os.environ.get("BUNDLE_ID", DEFAULT_BUNDLE_ID))
    args = parser.parse_args()
    if args.apply and args.check:
        parser.error("--apply et --check s’excluent")
    args.only = {k.strip() for k in args.only.split(",") if k.strip()}
    unknown = args.only - {p.key for p in PRODUCTS}
    if unknown:
        parser.error(f"produit inconnu : {', '.join(sorted(unknown))}")

    texts, errors = load_texts()
    print("Abonnements (README, section 8)")
    for product in PRODUCTS:
        print(f"  {product.product_id:<45} {product.period:<9} niveau {product.level}  "
              f"{product.price_cad:>6.2f} CAD  Partage familial {'oui' if product.family else 'non'}")
        for locale, values in texts.get(product.key, {}).items():
            print(f"    [{locale}] {values['name']} ({len(values['name'])}) — "
                  f"{values['description']} ({len(values['description'])})")
    if any(PLACEHOLDER in p.review_note for p in PRODUCTS):
        errors.append("note de revue : marqueur à remplacer")
    for error in errors:
        print(f"Erreur : {error}", file=sys.stderr)
    if errors:
        return 1
    if args.check:
        print("Fichiers conformes.")
        return 0
    try:
        return run(args, texts)
    except RuntimeError as error:
        print(f"Erreur : {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
