#!/usr/bin/env python3
# =============================================================
# FICHIER : outils/generer_banniere_tv.py
# ROLE    : Generer la banniere Android TV de l'app joueur
# =============================================================
#
# CE QU'EST LA BANNIERE
# ---------------------
# Sur l'ecran d'accueil d'une Android TV / Google TV, une app n'est
# pas representee par son icone carree mais par une BANNIERE
# 16:9 de 320 x 180 dp. Le manifeste la designe par
# android:banner="@drawable/tv_banner". Sans elle, selon le lanceur,
# l'app s'affiche avec une icone etiree, ou pas du tout.
#
# On la range dans drawable-xhdpi : 320 x 180 dp = 640 x 360 px en
# xhdpi (facteur 2). Android la reduit pour les densites inferieures,
# ce qui reste net ; l'inverse (agrandir une petite image) serait flou.
#
# LA SOURCE
# ---------
# Le logo detoure de la vitrine (vitrine/assets/mixalgo-logo.png),
# deja produit par vitrine/outils/detourer_logo.py : une lumiere neon
# sur fond transparent. On le pose sur le bleu nuit de la marque
# (#05031A, le --nuit de la vitrine) : le logo est concu pour le noir,
# le poser sur du clair reviendrait a l'eteindre.
#
# Usage (depuis la racine du depot) :
#     python3 outils/generer_banniere_tv.py
# Dependance : pillow.
# =============================================================

from pathlib import Path

from PIL import Image

RACINE = Path(__file__).resolve().parent.parent
SOURCE = RACINE / "vitrine" / "assets" / "mixalgo-logo.png"
CIBLE = (RACINE / "trialgo" / "android" / "app" / "src" / "main" / "res"
         / "drawable-xhdpi" / "tv_banner.png")

LARGEUR, HAUTEUR = 640, 360
FOND = (5, 3, 26, 255)  # #05031A

# Le logo occupe au plus 84 % de la largeur et 80 % de la hauteur :
# les lanceurs TV recadrent et arrondissent les bords de la banniere.
MARGE_L, MARGE_H = 0.84, 0.80


def main() -> None:
    logo = Image.open(SOURCE).convert("RGBA")
    # On rogne d'abord la transparence autour du logo, pour que la
    # mise a l'echelle se fasse sur le dessin et non sur son cadre.
    logo = logo.crop(logo.getbbox())

    echelle = min(LARGEUR * MARGE_L / logo.width, HAUTEUR * MARGE_H / logo.height)
    taille = (round(logo.width * echelle), round(logo.height * echelle))
    logo = logo.resize(taille, Image.LANCZOS)

    banniere = Image.new("RGBA", (LARGEUR, HAUTEUR), FOND)
    position = ((LARGEUR - taille[0]) // 2, (HAUTEUR - taille[1]) // 2)
    banniere.alpha_composite(logo, position)

    CIBLE.parent.mkdir(parents=True, exist_ok=True)
    # Une banniere TV doit etre OPAQUE : on retire le canal alpha.
    banniere.convert("RGB").save(CIBLE, optimize=True)
    print(f"banniere ecrite : {CIBLE.relative_to(RACINE)} ({LARGEUR}x{HAUTEUR})")


if __name__ == "__main__":
    main()
