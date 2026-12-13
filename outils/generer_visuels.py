#!/usr/bin/env python3
# =============================================================
# FICHIER : outils/generer_visuels.py
# ROLE    : Icones de l'app web et visuels de la fiche Play Store
# =============================================================
#
# DEUX DESTINATIONS, UNE SEULE SOURCE
# -----------------------------------
# Le logo detoure de la vitrine (vitrine/assets/mixalgo-logo.png,
# lumiere neon sur fond transparent) et l'icone carree de la vitrine
# (vitrine/assets/favicon.png, 512 px, celle de l'APK). Tout ce qui
# suit en derive : une marque qui change ne se repeint qu'une fois.
#
#   1. trialgo/web/            l'app joueur servie sur mixalgo.com/jouer
#      favicon.png, icons/Icon-{192,512}.png, icons/Icon-maskable-*.png
#      (remplacent les icones Flutter par defaut, le logo bleu de
#      Flutter dans l'onglet d'un jeu MIXALGO).
#
#   2. trialgo/statics/logo.png  le logo affiche DANS l'app (ecran de
#      connexion, accueil). C'etait encore l'ancien logo « TriAlgo ».
#      L'icone carree aux coins arrondis : le logo detoure, concu pour
#      le noir, s'eteindrait sur l'ecran de connexion qui est clair.
#
#   3. playstore/visuels/      les images exigees par la Play Console
#      icone-512.png           512 x 512, PNG 32 bits
#      banniere-1024x500.png   « feature graphic », obligatoire
#      banniere-tv-1280x720.png banniere TV, exigee pour etre propose
#                              sur Android TV / Google TV
#
# POURQUOI UNE VERSION « MASKABLE »
# ---------------------------------
# Un navigateur qui installe l'app web (Chrome, Edge) peut decouper
# l'icone en cercle ou en goutte. La zone garantie visible est le
# disque central de 80 % du cote. L'icone ordinaire, dessinee
# jusqu'aux bords, y perdrait les cartes laterales du logo : la
# version maskable reduit le dessin dans cette zone sur le fond nuit.
#
# Usage (depuis la racine du depot) :
#     python3 outils/generer_visuels.py
# Dependance : pillow.
# =============================================================

from pathlib import Path

from PIL import Image, ImageDraw

RACINE = Path(__file__).resolve().parent.parent
LOGO = RACINE / "vitrine" / "assets" / "mixalgo-logo.png"
ICONE = RACINE / "vitrine" / "assets" / "favicon.png"
CARTES = RACINE / "vitrine" / "assets" / "originaux"
WEB = RACINE / "trialgo" / "web"
STORE = RACINE / "playstore" / "visuels"

# Le fond de l'icone source, mesure a ses quatre coins : le reprendre
# tel quel evite une lisiere visible autour du dessin reduit.
FOND_ICONE = (9, 7, 24, 255)
# Le --nuit de la vitrine, deja employe pour la banniere TV de l'APK.
NUIT = (5, 3, 26, 255)


def _logo_detoure() -> Image.Image:
    logo = Image.open(LOGO).convert("RGBA")
    return logo.crop(logo.getbbox())


def _ajuster(img: Image.Image, largeur: float, hauteur: float) -> Image.Image:
    """Reduit `img` pour tenir dans largeur x hauteur, proportions gardees."""
    echelle = min(largeur / img.width, hauteur / img.height)
    return img.resize((round(img.width * echelle), round(img.height * echelle)), Image.LANCZOS)


def _ecrire(img: Image.Image, cible: Path) -> None:
    cible.parent.mkdir(parents=True, exist_ok=True)
    img.save(cible, optimize=True)
    print(f"  {cible.relative_to(RACINE)}  {img.width}x{img.height}")


# -------------------------------------------------------------
# 1. L'app web
# -------------------------------------------------------------
def icones_web() -> None:
    print("App web (trialgo/web) :")
    icone = Image.open(ICONE).convert("RGBA")
    for cote in (192, 512):
        _ecrire(icone.resize((cote, cote), Image.LANCZOS), WEB / "icons" / f"Icon-{cote}.png")

        # Maskable : le dessin dans 80 % du cote, centre sur le fond.
        fond = Image.new("RGBA", (cote, cote), FOND_ICONE)
        interieur = round(cote * 0.80)
        dessin = icone.resize((interieur, interieur), Image.LANCZOS)
        fond.alpha_composite(dessin, ((cote - interieur) // 2,) * 2)
        _ecrire(fond, WEB / "icons" / f"Icon-maskable-{cote}.png")

    # 64 px : assez pour l'onglet d'un ecran haute densite.
    _ecrire(icone.resize((64, 64), Image.LANCZOS), WEB / "favicon.png")


def logo_app() -> None:
    print("Logo de l'app (trialgo/statics) :")
    icone = Image.open(ICONE).convert("RGBA")
    cote = icone.width
    # Coins arrondis a 22 % du cote, comme une icone d'application :
    # hors du masque, transparent, pour se poser sur fond clair ou sombre.
    masque = Image.new("L", (cote, cote), 0)
    ImageDraw.Draw(masque).rounded_rectangle((0, 0, cote - 1, cote - 1), radius=round(cote * 0.22), fill=255)
    icone.putalpha(masque)
    _ecrire(icone, RACINE / "trialgo" / "statics" / "logo.png")


# -------------------------------------------------------------
# 2. La fiche Play Store
# -------------------------------------------------------------
def icone_store() -> None:
    # La Play Console exige un PNG 32 bits : la source est en RGB
    # (24 bits), on ajoute un canal alpha entierement opaque. Google
    # arrondit lui-meme les coins : on ne les arrondit pas ici.
    icone = Image.open(ICONE).convert("RGBA")
    _ecrire(icone, STORE / "icone-512.png")


def banniere(largeur: int, hauteur: int, nom: str, avec_cartes: bool) -> None:
    """Logo a gauche, eventail de trois vraies cartes a droite.

    Google superpose parfois un bouton « lecture » au centre de la
    banniere et en rogne les bords sur certains ecrans : rien
    d'essentiel n'est pose dans les 10 % de chaque bord.
    """
    toile = Image.new("RGBA", (largeur, hauteur), NUIT)
    marge = 0.10

    if avec_cartes:
        zone_logo = (largeur * 0.46, hauteur * (1 - 2 * marge))
        # Trois cartes du referentiel, celles de l'eventail de la vitrine.
        noms = ["A4", "M3", "B3"]
        h_carte = hauteur * 0.52
        angles = [-12, 0, 12]
        centre_x = largeur * 0.71
        for i, (n, angle) in enumerate(zip(noms, angles)):
            carte = Image.open(CARTES / f"{n}-960.webp").convert("RGBA")
            carte = _ajuster(carte, h_carte, h_carte)
            carte = carte.rotate(-angle, expand=True, resample=Image.BICUBIC)
            x = round(centre_x + (i - 1) * h_carte * 0.32 - carte.width / 2)
            y = round(hauteur / 2 - carte.height / 2 + abs(i - 1) * h_carte * 0.04)
            toile.alpha_composite(carte, (x, y))
        logo = _ajuster(_logo_detoure(), *zone_logo)
        position = (round(largeur * 0.06), (hauteur - logo.height) // 2)
    else:
        logo = _ajuster(_logo_detoure(), largeur * 0.84, hauteur * 0.80)
        position = ((largeur - logo.width) // 2, (hauteur - logo.height) // 2)

    toile.alpha_composite(logo, position)
    # Les deux bannieres doivent etre OPAQUES (refus sinon).
    _ecrire(toile.convert("RGB"), STORE / nom)


def main() -> None:
    icones_web()
    logo_app()
    print("Play Store (playstore/visuels) :")
    icone_store()
    banniere(1024, 500, "banniere-1024x500.png", avec_cartes=True)
    banniere(1280, 720, "banniere-tv-1280x720.png", avec_cartes=False)


if __name__ == "__main__":
    main()
