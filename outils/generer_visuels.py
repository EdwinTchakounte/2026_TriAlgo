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
#   2. trialgo/statics/logo_mixalgo.webp  le logo affiche DANS l'app
#      (connexion, accueil, resultat...), detoure depuis ok_logo.jpeg
#      (voir detourer_logo). Le logo DETOURE : l'icone
#      carree qu'on y mettait avant posait un carre noir sur le fond
#      violet du theme sombre. Le widget LogoMixalgo lui ajoute un
#      liseré blanc lumineux en sombre, une ombre douce en clair.
#
#   2 bis. trialgo/statics/dos_carte.webp  le dos de carte MIXALGO
#      (cartes/derriere_carte.png recadre, coins transparents), montre
#      a la place de la carte a trouver dans le jeu.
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
# Dependances : pillow, numpy, opencv-python (detourage du logo).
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


def detourer_logo(source: Path) -> Image.Image:
    """Logo sans son fond noir, cartes et titre restant OPAQUES.

    Le logo detoure de la vitrine (mixalgo-logo.png) a ete obtenu en
    transformant la luminosite en transparence : parfait sur fond noir,
    mais les trois quarts de ses pixels sont semi-transparents, cartes
    comprises. Pose sur le fond clair de l'app, ou sous un liseré, il
    paraissait delave.

    Ici, seul le FOND est retire : les grandes plages presque noires
    (luminosite < 22, plus de 1 500 pixels d'un seul tenant). Les
    zones sombres du dessin (cheveux, ombres) sont petites ou plus
    claires, elles restent opaques. Dans le fond retire, les lueurs
    du circuit gardent une transparence proportionnelle a leur eclat
    (« dematricage » du noir), d'ou des filaments propres sur tout
    fond.
    """
    import cv2  # opencv-python : etiquetage des zones connexes
    import numpy as np

    rgb = np.asarray(Image.open(source).convert("RGB")).astype(np.float32)
    eclat = rgb.max(axis=2)
    sombre = (eclat < 22).astype(np.uint8)
    n, etiquettes, stats, _ = cv2.connectedComponentsWithStats(sombre, connectivity=4)
    grand = np.zeros(n, bool)
    grand[1:] = stats[1:, cv2.CC_STAT_AREA] > 1500
    fond = grand[etiquettes]
    alpha = np.where(fond, np.clip(eclat / 255 * 1.3, 0, 1), 1.0)
    # Le fond de la photo n'est pas un noir pur : ce reste (3/255)
    # dessinait un carre pale autour du logo en theme clair.
    alpha = np.where(alpha < 12 / 255, 0.0, alpha)
    couleur = np.where(
        fond[..., None], np.clip(rgb / np.maximum(alpha[..., None], 1e-3), 0, 255), rgb)
    return Image.fromarray(np.dstack([couleur, alpha * 255]).astype(np.uint8), "RGBA")


def logo_app() -> None:
    print("Logo et dos de carte de l'app (trialgo/statics) :")
    logo = detourer_logo(RACINE / "ok_logo.jpeg")
    largeur = 600
    logo = logo.resize((largeur, round(largeur * logo.height / logo.width)), Image.LANCZOS)
    cible = RACINE / "trialgo" / "statics" / "logo_mixalgo.webp"
    logo.save(cible, "WEBP", quality=88, method=6)
    print(f"  {cible.relative_to(RACINE)}  {logo.width}x{logo.height}")

    # Dos de carte : la maquette est posee sur un fond gris clair. On
    # garde la carte seule (cadre mesure sur la maquette 1066 x 1476)
    # et on rend ses coins arrondis transparents.
    # La maquette (1,9 Mo) n'est pas versionnee : sans elle, on garde
    # le dos deja present dans trialgo/statics.
    maquette = RACINE / "cartes" / "derriere_carte.png"
    if not maquette.exists():
        print("  (cartes/derriere_carte.png absent : dos de carte conserve)")
        return
    dos = Image.open(maquette).convert("RGB")
    dos = dos.crop((63, 44, 996, 1349))
    l, h = dos.size
    masque = Image.new("L", (l * 4, h * 4), 0)
    ImageDraw.Draw(masque).rounded_rectangle(
        (0, 0, l * 4 - 1, h * 4 - 1), radius=round(l * 0.055) * 4, fill=255)
    dos = dos.convert("RGBA")
    dos.putalpha(masque.resize((l, h), Image.LANCZOS))
    dos = dos.resize((480, round(480 * h / l)), Image.LANCZOS)
    cible = RACINE / "trialgo" / "statics" / "dos_carte.webp"
    dos.save(cible, "WEBP", quality=82, method=6)
    print(f"  {cible.relative_to(RACINE)}  {dos.width}x{dos.height}")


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
