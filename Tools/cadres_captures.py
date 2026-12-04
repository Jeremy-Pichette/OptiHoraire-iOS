#!/usr/bin/env python3
"""Met les captures iPhone dans un cadre d’iPhone, avec un titre au-dessus.

Usage : cadres_captures.py DOSSIER_CAPTURES

Lit DOSSIER/<langue>/<appareil>/*.png (déjà aux tailles d’App Store Connect)
et écrit DOSSIER/<langue>/<appareil> (cadre)/*.png, à la même taille.

Le cadre est dessiné ici (coins arrondis, Dynamic Island, contour) : les
cadres officiels d’Apple ne peuvent pas être redistribués dans un dépôt
public.
"""

import pathlib
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

APPAREILS = ("iPhone 6,9 po", "iPhone 6,3 po")

# Titre de chaque écran, par langue. La clé est le nom du fichier sans
# extension (voir Apps/UITests/ScreenshotTests.swift).
TITRES = {
    "fr-CA": {
        "01-accueil": "Générez des horaires ou gérez votre semaine",
        "02-horaire-semaine": "Toute la semaine d’un coup d’œil",
        "03-agenda-chevauchement": "Les chevauchements signalés d’avance",
        "04-cours": "Cours, groupes et locaux au même endroit",
        "05-generation-en-cours": "Des centaines d’horaires comparés",
        "06-generation-terminee": "Le meilleur horaire, généré pour vous",
        "06-generation": "Le meilleur horaire, généré pour vous",
    },
    "en-US": {
        "01-accueil": "Build timetables or run your own week",
        "02-horaire-semaine": "Your whole week at a glance",
        "03-agenda-chevauchement": "Overlaps flagged before they happen",
        "04-cours": "Courses, sections and rooms in one place",
        "05-generation-en-cours": "Hundreds of schedules compared",
        "06-generation-terminee": "The best schedule, built for you",
        "06-generation": "The best schedule, built for you",
    },
}

FOND_HAUT = (246, 243, 236)
FOND_BAS = (230, 225, 214)
ENCRE = (17, 17, 17)
METAL = (62, 62, 66)
METAL_CLAIR = (120, 120, 126)
BORDURE = (8, 8, 8)
SURECHANTILLON = 3


def police(taille: int) -> ImageFont.FreeTypeFont:
    candidates = [
        *sorted(pathlib.Path("/usr/share/fonts").rglob("Inter*Bold.*")),
        *sorted(pathlib.Path("/usr/share/fonts").rglob("Inter*.ttf")),
        *sorted(pathlib.Path("/usr/share/fonts").rglob("DejaVuSans-Bold.ttf")),
    ]
    for chemin in candidates:
        try:
            return ImageFont.truetype(str(chemin), taille)
        except OSError:
            continue
    return ImageFont.load_default(taille)


def masque_arrondi(taille: tuple[int, int], rayon: float) -> Image.Image:
    """Masque d’un rectangle arrondi, lissé par suréchantillonnage."""
    w, h = taille
    grand = Image.new("L", (w * SURECHANTILLON, h * SURECHANTILLON), 0)
    ImageDraw.Draw(grand).rounded_rectangle(
        (0, 0, grand.width - 1, grand.height - 1), radius=rayon * SURECHANTILLON, fill=255
    )
    return grand.resize(taille, Image.LANCZOS)


def lignes(texte: str, fonte: ImageFont.FreeTypeFont, largeur: float) -> list[str]:
    mots, resultat, courante = texte.split(), [], ""
    for mot in mots:
        essai = f"{courante} {mot}".strip()
        if fonte.getlength(essai) <= largeur or not courante:
            courante = essai
        else:
            resultat.append(courante)
            courante = mot
    if courante:
        resultat.append(courante)
    return resultat


def fond(W: int, H: int) -> Image.Image:
    degrade = Image.new("RGB", (1, H))
    for y in range(H):
        t = y / max(H - 1, 1)
        degrade.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(FOND_HAUT, FOND_BAS)))
    return degrade.resize((W, H))


def encadrer(capture: Image.Image, titre: str | None) -> Image.Image:
    W, H = capture.size
    image = fond(W, H).convert("RGBA")
    dessin = ImageDraw.Draw(image)

    # Titre.
    haut = round(H * 0.055)
    if titre:
        fonte = police(round(W * 0.074))
        interligne = round(fonte.size * 1.18)
        for i, ligne in enumerate(lignes(titre, fonte, W * 0.84)):
            x = (W - fonte.getlength(ligne)) / 2
            dessin.text((x, haut + i * interligne), ligne, font=fonte, fill=ENCRE)
            dernier = haut + i * interligne + interligne
        haut = dernier + round(H * 0.03)

    # Téléphone : écran au format de la capture, bordure noire, contour métal.
    disponible = H - haut - round(H * 0.035)
    bordure_rel, metal_rel = 0.027, 0.013  # en fraction de la largeur d’écran
    k = 2 * (bordure_rel + metal_rel)
    ecran_h = disponible / (1 + k * W / H)
    ecran_w = ecran_h * W / H
    if ecran_w * (1 + k) > W * 0.86:
        ecran_w = W * 0.86 / (1 + k)
        ecran_h = ecran_w * H / W
    ecran_w, ecran_h = round(ecran_w), round(ecran_h)
    bordure = round(ecran_w * bordure_rel)
    metal = round(ecran_w * metal_rel)
    rayon_ecran = ecran_w * 0.128
    corps_w = ecran_w + 2 * (bordure + metal)
    corps_h = ecran_h + 2 * (bordure + metal)
    x0 = (W - corps_w) // 2
    y0 = haut

    # Ombre portée.
    ombre = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    masque_corps = masque_arrondi((corps_w, corps_h), rayon_ecran + bordure + metal)
    ombre.paste((0, 0, 0, 70), (x0, y0 + round(H * 0.012)), masque_corps)
    image = Image.alpha_composite(image, ombre.filter(ImageFilter.GaussianBlur(W * 0.03)))
    dessin = ImageDraw.Draw(image)

    # Boutons latéraux (derrière le corps).
    saillie = max(3, round(ecran_w * 0.008))
    epaisseur = saillie * 3
    def bouton(cote: str, debut: float, longueur: float) -> None:
        y = y0 + corps_h * debut
        x = x0 - saillie if cote == "gauche" else x0 + corps_w - epaisseur + saillie
        dessin.rounded_rectangle((x, y, x + epaisseur, y + corps_h * longueur), radius=saillie, fill=METAL)
    bouton("gauche", 0.17, 0.045)  # bouton Action
    bouton("gauche", 0.245, 0.075)  # volume +
    bouton("gauche", 0.335, 0.075)  # volume −
    bouton("droite", 0.27, 0.11)  # côté
    bouton("droite", 0.58, 0.07)  # Commande de l’appareil photo

    # Contour métal avec un léger reflet, puis bordure noire.
    image.paste(METAL_CLAIR, (x0, y0), masque_corps)
    interieur = masque_arrondi((corps_w - 4, corps_h - 4), rayon_ecran + bordure + metal - 2)
    image.paste(METAL, (x0 + 2, y0 + 2), interieur)
    masque_bordure = masque_arrondi((ecran_w + 2 * bordure, ecran_h + 2 * bordure), rayon_ecran + bordure)
    image.paste(BORDURE, (x0 + metal, y0 + metal), masque_bordure)

    # Écran.
    ecran = capture.convert("RGB").resize((ecran_w, ecran_h), Image.LANCZOS)
    ex, ey = x0 + metal + bordure, y0 + metal + bordure
    image.paste(ecran, (ex, ey), masque_arrondi((ecran_w, ecran_h), rayon_ecran))

    # Dynamic Island.
    ile_w, ile_h = round(ecran_w * 0.29), round(ecran_w * 0.085)
    ile = masque_arrondi((ile_w, ile_h), ile_h / 2)
    image.paste((0, 0, 0), (ex + (ecran_w - ile_w) // 2, ey + round(ecran_w * 0.026)), ile)

    return image.convert("RGB")


def main() -> int:
    racine = pathlib.Path(sys.argv[1])
    total = 0
    for langue, titres in TITRES.items():
        for appareil in APPAREILS:
            source = racine / langue / appareil
            cible = racine / langue / f"{appareil} (cadre)"
            for png in sorted(source.glob("*.png")):
                titre = titres.get(png.stem)
                if titre is None:
                    print(f"::warning::Pas de titre pour {langue}/{png.stem}")
                cible.mkdir(parents=True, exist_ok=True)
                encadrer(Image.open(png), titre).save(cible / png.name)
                total += 1
                print(f"{cible / png.name}")
    print(f"{total} capture(s) encadrée(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
