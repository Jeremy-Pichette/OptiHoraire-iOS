#!/usr/bin/env python3
"""Outils des captures App Store, partagés par le workflow
(.github/workflows/screenshots.yml) et Tools/captures_locales.sh.

  assembler_captures.py tailles BRUT SORTIE
      Ajuste chaque BRUT/<langue>/<appareil>/*.png à la taille exigée par
      App Store Connect (sans déformer, complété en blanc, sans transparence)
      et l’écrit dans SORTIE/<langue>/<appareil>/. Les captures vides
      (minuscules ou d’une seule couleur) sont écartées.

  assembler_captures.py pieces-jointes RESULTAT.xcresult DOSSIER
      Copie dans DOSSIER les captures jointes au résultat des tests
      (01-accueil.png…), quand le test n’a pas pu les écrire lui-même.

  assembler_captures.py duo SOURCE DOSSIER_LANGUE
      Classe les captures d’iPhone Duo de SOURCE/*/*.png dans
      DOSSIER_LANGUE/<écran>/ selon leur taille exacte.

Besoin : Pillow (pour « tailles » seulement).
"""

import json
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile

SIZES = {
    "iPhone 6,9 po": (1320, 2868), "iPhone 6,3 po": (1206, 2622),
    "iPad 13 po": (2064, 2752), "Apple Vision Pro": (3840, 2160),
    "Apple TV": (3840, 2160), "Apple Watch": (416, 496), "Mac": (2880, 1800),
    "iPhone Duo extérieur": (1398, 2034), "iPhone Duo extérieur paysage": (2034, 1398),
    "iPhone Duo intérieur portrait": (2007, 2853), "iPhone Duo intérieur paysage": (2853, 2007),
}
MAC_SIZES = [(2880, 1800), (2560, 1600), (1440, 900), (1280, 800)]
DUO = {size: name for name, size in SIZES.items() if name.startswith("iPhone Duo")}


def avertir(message: str) -> None:
    print(f"::warning::{message}")


def tailles(brut: pathlib.Path, out: pathlib.Path) -> int:
    from PIL import Image

    for src in sorted(brut.glob("*/*/*.png")):
        lang, device = src.parent.parent.name, src.parent.name
        if "(" in device:
            continue  # dossier dérivé (mise en page), refait à part
        if device not in SIZES:
            avertir(f"Dossier inconnu : {lang}/{device}")
            continue
        image = Image.open(src).convert("RGBA")
        if min(image.size) < 100 or all(lo == hi for lo, hi in image.convert("RGB").getextrema()):
            avertir(f"Capture vide ignorée : {src} ({image.width}×{image.height})")
            continue
        W, H = SIZES[device]
        if device == "Mac":
            # La plus grande taille Mac acceptée que la source couvre sans
            # agrandir, sinon la plus petite (1280 × 800).
            W, H = next(((mw, mh) for mw, mh in MAC_SIZES if image.width >= mw and image.height >= mh), MAC_SIZES[-1])
        fond = Image.new("RGBA", image.size, "white")
        image = Image.alpha_composite(fond, image).convert("RGB")
        w, h = image.size
        if (w, h) != (W, H):
            s = min(W / w, H / h)
            image = image.resize((round(w * s), round(h * s)), Image.LANCZOS)
            toile = Image.new("RGB", (W, H), "white")
            toile.paste(image, ((W - image.width) // 2, (H - image.height) // 2))
            image = toile
        dest = out / lang / device / src.name
        dest.parent.mkdir(parents=True, exist_ok=True)
        image.save(dest)
        print(f"{dest} : {W}×{H} (source {w}×{h})")
    for lang in ("fr-CA", "en-US"):
        for device in SIZES:
            count = len(list((out / lang / device).glob("*.png")))
            print(f"{lang}/{device} : {count} capture(s)")
            if not count:
                avertir(f"Aucune capture pour {lang}/{device}")
    return 0


def pieces_jointes(resultat: pathlib.Path, dest: pathlib.Path) -> int:
    dest.mkdir(parents=True, exist_ok=True)
    if not resultat.is_dir():
        return 0
    with tempfile.TemporaryDirectory() as dossier:
        source = pathlib.Path(dossier)
        export = subprocess.run(
            ["xcrun", "xcresulttool", "export", "attachments", "--path", str(resultat), "--output-path", str(source)]
        )
        if export.returncode != 0 or not (source / "manifest.json").exists():
            return 0
        for test in json.loads((source / "manifest.json").read_text()):
            for item in test.get("attachments", []):
                nom = item.get("suggestedHumanReadableName", "")
                fichier = source / item.get("exportedFileName", "")
                cible = dest / (nom.split("_")[0] + ".png")
                if fichier.suffix.lower() == ".png" and nom[:2].isdigit() and not cible.exists():
                    shutil.copy(fichier, cible)
                    print(cible)
    return 0


def taille_png(chemin: pathlib.Path) -> tuple[int, int]:
    with chemin.open("rb") as f:
        f.seek(16)
        return struct.unpack(">II", f.read(8))


def duo(source: pathlib.Path, dest: pathlib.Path) -> int:
    for png in sorted(source.glob("*/*.png")):
        taille = taille_png(png)
        nom = DUO.get(taille)
        if nom is None:
            avertir(f"{png.parent.name}/{png.name} : taille {taille[0]} × {taille[1]} inattendue")
            continue
        cible = dest / nom / png.name
        if cible.exists():
            continue
        cible.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(png, cible)
        print(f"{cible} ({taille[0]} × {taille[1]})")
    return 0


def main() -> int:
    if len(sys.argv) != 4 or sys.argv[1] not in ("tailles", "pieces-jointes", "duo"):
        print(__doc__)
        return 2
    commande, a, b = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
    return {"tailles": tailles, "pieces-jointes": pieces_jointes, "duo": duo}[commande](a, b)


if __name__ == "__main__":
    sys.exit(main())
