#!/usr/bin/env python3
"""Mise en page des captures Mac : titre et sous-titre sur fond blanc,
fenêtre de l’app en dessous, avec une ombre douce (style AppMockUp Studio).

Usage : mise_en_page_mac.py DOSSIER_CAPTURES

Lit DOSSIER/<langue>/Mac/*.png et écrit DOSSIER/<langue>/Mac (mise en page)/
en 2880 × 1800, une taille Mac acceptée par App Store Connect.
"""

import pathlib
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 2880, 1800

# Titre et sous-titre de chaque écran (nom du fichier sans extension).
TEXTES = {
    "fr-CA": {
        "01-accueil": ("Générez des horaires ou gérez votre semaine", "Un horaire d’école ou votre propre agenda"),
        "02-horaire-semaine": ("Toute la semaine d’un coup d’œil", "Cours, locaux et enseignants en une grille"),
        "03-agenda-chevauchement": ("Les chevauchements signalés d’avance", "Voyez les conflits avant qu’ils arrivent"),
        "04-cours": ("Cours, groupes et locaux au même endroit", "Tout ce qu’il faut pour générer l’horaire"),
        "05-generation-en-cours": ("Des centaines d’horaires comparés", "Le meilleur horaire selon votre priorité"),
        "06-generation-terminee": ("Le meilleur horaire, généré pour vous", "Le meilleur horaire selon votre priorité"),
        "06-generation": ("Le meilleur horaire, généré pour vous", "Le meilleur horaire selon votre priorité"),
    },
    "en-US": {
        "01-accueil": ("Build timetables or run your own week", "A school timetable or your own agenda"),
        "02-horaire-semaine": ("Your whole week at a glance", "Courses, rooms and teachers in one grid"),
        "03-agenda-chevauchement": ("Overlaps flagged before they happen", "See conflicts before they happen"),
        "04-cours": ("Courses, sections and rooms in one place", "Everything needed to build the schedule"),
        "05-generation-en-cours": ("Hundreds of schedules compared", "The best schedule for your priority"),
        "06-generation-terminee": ("The best schedule, built for you", "The best schedule for your priority"),
        "06-generation": ("The best schedule, built for you", "The best schedule for your priority"),
    },
}

TITRE = (17, 17, 17)
SOUS_TITRE = (110, 110, 115)


def police(gras: bool, taille: int) -> ImageFont.FreeTypeFont:
    # SF Pro Display sur un Mac qui l’a installée, sinon Inter, sinon DejaVu (Linux).
    recherches = [
        (pathlib.Path("/Library/Fonts"), ["SF-Pro-Display-Bold.otf"] if gras else ["SF-Pro-Display-Regular.otf"]),
        (pathlib.Path("/usr/share/fonts"),
         ["Inter*Bold.*", "Inter*SemiBold.*", "DejaVuSans-Bold.ttf"] if gras else ["Inter-Regular.*", "Inter*Regular.*", "DejaVuSans.ttf"]),
    ]
    for racine, motifs in recherches:
        if not racine.is_dir():
            continue
        for motif in motifs:
            for chemin in sorted(racine.rglob(motif)):
                try:
                    return ImageFont.truetype(str(chemin), taille)
                except OSError:
                    continue
    return ImageFont.load_default(taille)


def masque_arrondi(taille: tuple[int, int], rayon: float, ss: int = 3) -> Image.Image:
    grand = Image.new("L", (taille[0] * ss, taille[1] * ss), 0)
    ImageDraw.Draw(grand).rounded_rectangle((0, 0, grand.width - 1, grand.height - 1), radius=rayon * ss, fill=255)
    return grand.resize(taille, Image.LANCZOS)


def centrer(dessin: ImageDraw.ImageDraw, y: float, texte: str, fonte: ImageFont.FreeTypeFont, couleur) -> None:
    dessin.text(((W - fonte.getlength(texte)) / 2, y), texte, font=fonte, fill=couleur)


def mettre_en_page(capture: Image.Image, titre: str, sous_titre: str) -> Image.Image:
    image = Image.new("RGBA", (W, H), "white")
    dessin = ImageDraw.Draw(image)

    fonte_titre, fonte_sous = police(True, 118), police(False, 62)
    y = 120
    centrer(dessin, y, titre, fonte_titre, TITRE)
    y += 118 * 1.25
    centrer(dessin, y, sous_titre, fonte_sous, SOUS_TITRE)
    haut = round(y + 62 * 1.25 + 80)

    # Fenêtre : la plus grande qui tient sous le texte, en gardant ses proportions.
    fenetre = capture.convert("RGB")
    echelle = min(W * 0.84 / fenetre.width, (H - haut - 90) / fenetre.height)
    taille = (round(fenetre.width * echelle), round(fenetre.height * echelle))
    fenetre = fenetre.resize(taille, Image.LANCZOS)
    x, y = (W - taille[0]) // 2, haut
    rayon = 26
    masque = masque_arrondi(taille, rayon)

    ombre = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ombre.paste((0, 0, 0, 60), (x, y + 24), masque)
    image = Image.alpha_composite(image, ombre.filter(ImageFilter.GaussianBlur(48)))
    image.paste(fenetre, (x, y), masque)
    # Fin contour, comme une fenêtre macOS.
    contour = ImageDraw.Draw(image)
    contour.rounded_rectangle((x, y, x + taille[0] - 1, y + taille[1] - 1), radius=rayon, outline=(214, 214, 218), width=2)
    return image.convert("RGB")


def main() -> int:
    racine = pathlib.Path(sys.argv[1])
    total = 0
    for langue, textes in TEXTES.items():
        source = racine / langue / "Mac"
        cible = racine / langue / "Mac (mise en page)"
        for png in sorted(source.glob("*.png")):
            titre, sous_titre = textes.get(png.stem, ("OptiHoraire", ""))
            cible.mkdir(parents=True, exist_ok=True)
            mettre_en_page(Image.open(png), titre, sous_titre).save(cible / png.name)
            total += 1
            print(cible / png.name)
    print(f"{total} capture(s) Mac mises en page")
    return 0


if __name__ == "__main__":
    sys.exit(main())
