#!/usr/bin/env python3
# =============================================================
# FICHIER : vitrine/outils/generer_document_accueil.py
# ROLE    : Recopier le contenu ACTUEL de la vitrine en document
#           "accueil" publiable (GET/PUT /api/.../site/accueil)
# =============================================================
#
# LE PROBLEME
# -----------
# La vitrine porte son contenu dans son HTML (index.html) et dans
# son script (scripts/vitrine.js) : textes, trios de demonstration,
# bandeau, grille du deck, cartes du mode collectif. Le studio,
# lui, n'edite que le document publie en base. Tant que ce document
# est vide, l'ecran « Vitrine du site » du studio n'affiche RIEN,
# alors que le site montre des dizaines d'images : l'administrateur
# part d'une page blanche au lieu de partir de ce qu'il voit.
#
# LA REPONSE
# ----------
# Ce script lit le HTML et le script tels qu'ils sont, et en tire un
# document conforme au contrat AccueilContent
# (ok_trialgo_backend/app/site/schemas.py) qui reproduit la page a
# l'identique. Publie une fois (commande app.site.amorcer cote API),
# il donne au studio un point de depart fidele.
#
# On LIT la page au lieu de recopier ses valeurs ici : une liste
# tenue a la main dans ce fichier divergerait du HTML a la premiere
# retouche, sans que rien ne le signale.
#
# CE QUE CONTIENT LE DOCUMENT
# ---------------------------
#   hero, sections   les textes marques data-cms, en texte brut
#                    (le contrat n'accepte pas de HTML ; vitrine.js
#                    garde le HTML d'origine quand le texte publie
#                    est identique, mises en valeur comprises)
#   trios            les fusions de la REGLE d'abord (dans leur
#                    ordre, avec leur phrase : le hero et la regle
#                    commencent donc par KEZEU + BABADJI = BEMA comme
#                    aujourd'hui), puis les autres trios de la
#                    partie de demonstration
#   defilement_ms    la cadence par defaut du script
#   bandeau          les images du double bandeau, dans l'ordre
#   galerie          les vignettes de la grille du deck, dans l'ordre
#   collectif        les trois cartes imprimees
#
# LES URL
# -------
# Absolues (le contrat refuse les chemins relatifs), sur
# https://mixalgo.com. Les originaux existent en deux tailles ; on
# publie la 960 pour les trios (montres en grand), la 480 pour le
# bandeau et la galerie. vitrine.js reconnait ces adresses comme des
# originaux et leur rend le srcset 480/960 du HTML : le rendu ne
# depend donc pas de la taille publiee, seul l'apercu du studio la
# voit.
#
# USAGE
#   python3 vitrine/outils/generer_document_accueil.py                 # sur la sortie standard
#   python3 vitrine/outils/generer_document_accueil.py -o accueil.json
#   python3 vitrine/outils/generer_document_accueil.py --base https://mixalgo.com
#
# Validation contre le schema de l'API (pydantic requis, ou dans le
# conteneur de l'API) :
#   python3 vitrine/outils/generer_document_accueil.py --valider -o accueil.json
# =============================================================

from __future__ import annotations

import argparse
import json
import re
import sys
from html import unescape
from html.parser import HTMLParser
from pathlib import Path

VITRINE = Path(__file__).resolve().parent.parent
BACKEND = VITRINE.parent / "ok_trialgo_backend"

# Elements HTML sans balise fermante : ils ne s'empilent pas.
VIDES = {"area", "base", "br", "col", "embed", "hr", "img", "input",
         "link", "meta", "source", "track", "wbr"}


# =============================================================
# Un mini-DOM : juste ce qu'il faut pour interroger la page
# =============================================================
# La bibliotheque standard n'a pas de selecteurs CSS. Plutot que
# d'ajouter une dependance (BeautifulSoup) pour un outil lance deux
# fois par an, on construit un arbre minimal et on le parcourt.
class Noeud:
    def __init__(self, balise: str, attributs: dict[str, str], parent: "Noeud | None"):
        self.balise = balise
        self.attributs = attributs
        self.parent = parent
        self.enfants: list["Noeud | str"] = []

    def attr(self, nom: str) -> str:
        return self.attributs.get(nom) or ""

    def classes(self) -> list[str]:
        return self.attr("class").split()

    def texte(self) -> str:
        """Equivalent de textContent, blancs ramenes a un espace."""
        morceaux: list[str] = []

        def parcourir(n: "Noeud | str") -> None:
            if isinstance(n, str):
                morceaux.append(n)
            else:
                for e in n.enfants:
                    parcourir(e)

        parcourir(self)
        return re.sub(r"\s+", " ", "".join(morceaux)).strip()

    def descendants(self):
        for e in self.enfants:
            if isinstance(e, Noeud):
                yield e
                yield from e.descendants()

    def trouver(self, predicat) -> list["Noeud"]:
        return [n for n in self.descendants() if predicat(n)]

    def ancetres(self):
        p = self.parent
        while p is not None:
            yield p
            p = p.parent


class Lecteur(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.racine = Noeud("#document", {}, None)
        self.courant = self.racine

    def handle_starttag(self, balise, attrs):
        noeud = Noeud(balise, {k: (v or "") for k, v in attrs}, self.courant)
        self.courant.enfants.append(noeud)
        if balise not in VIDES:
            self.courant = noeud

    def handle_startendtag(self, balise, attrs):
        self.courant.enfants.append(Noeud(balise, {k: (v or "") for k, v in attrs}, self.courant))

    def handle_endtag(self, balise):
        # Remonte jusqu'a la balise ouverte correspondante : tolere un
        # HTML ou une balise optionnelle (</li>, </p>) serait omise.
        n = self.courant
        while n is not None and n.balise != balise:
            n = n.parent
        if n is not None and n.parent is not None:
            self.courant = n.parent

    def handle_data(self, data):
        self.courant.enfants.append(data)


def lire_page(chemin: Path) -> Noeud:
    lecteur = Lecteur()
    lecteur.feed(chemin.read_text(encoding="utf-8"))
    lecteur.close()
    return lecteur.racine


# =============================================================
# Lecture du script : noms, trios, lecons, cadence
# =============================================================
def lire_script(chemin: Path) -> dict:
    js = chemin.read_text(encoding="utf-8")

    def bloc(debut: str, fin: str) -> str:
        i = js.index(debut)
        return js[i:js.index(fin, i)]

    noms = dict(re.findall(r"(\w+):\s*'([^']*)'", bloc("var NOMS = {", "};")))
    trios = re.findall(r"\['(\w+)',\s*'(\w+)',\s*'(\w+)'\]", bloc("var TRIOS = [", "];"))
    lecons = [
        (e, c, r, json.loads(f'"{phrase}"'))
        for e, c, r, phrase in re.findall(
            r"\{\s*e:\s*'(\w+)',\s*c:\s*'(\w+)',\s*r:\s*'(\w+)',\s*lecture:\s*\"((?:[^\"\\]|\\.)*)\"\s*\}",
            bloc("var LECONS = [", "];"),
        )
    ]
    cadence = int(re.search(r"var DEFILEMENT_PAR_DEFAUT = (\d+);", js).group(1))
    if not (noms and trios and lecons):
        raise SystemExit("vitrine.js : NOMS, TRIOS ou LECONS introuvables (le script a change ?)")
    return {"noms": noms, "trios": trios, "lecons": lecons, "cadence": cadence}


def sans_balises(html: str) -> str:
    return re.sub(r"\s+", " ", unescape(re.sub(r"<[^>]*>", "", html))).strip()


# =============================================================
# Construction du document
# =============================================================
def construire(base: str) -> dict:
    page = lire_page(VITRINE / "index.html")
    script = lire_script(VITRINE / "scripts" / "vitrine.js")
    noms: dict[str, str] = script["noms"]

    def original(code: str, largeur: int) -> str:
        return f"{base}/assets/originaux/{code}-{largeur}.webp"

    def element(code: str, url: str, nom: str | None = None) -> dict:
        # Le nom n'est publie que s'il est CONNU : un nom egal au code
        # n'apprend rien, et la vitrine retombe d'elle-meme sur le code.
        nom = nom or noms.get(code)
        e = {"image_url": url, "code": code}
        if nom and nom != code:
            e["nom"] = nom
        return e

    def code_de(figure: Noeud) -> str:
        etiquette = figure.trouver(lambda n: "illu__code" in n.classes())
        if not etiquette:
            raise SystemExit("index.html : une figure sans illu__code")
        return etiquette[0].texte()

    # ---- Textes : tous les data-cms de la forme zone.champ -------
    hero: dict[str, str] = {}
    sections: dict[str, dict[str, str]] = {}
    for n in page.trouver(lambda n: "." in n.attr("data-cms")):
        chemin = n.attr("data-cms").split(".")
        if chemin[0] == "hero" and len(chemin) == 2:
            hero[chemin[1]] = n.texte()
        elif chemin[0] == "sections" and len(chemin) == 3:
            sections.setdefault(chemin[1], {})[chemin[2]] = n.texte()
        else:
            raise SystemExit(f"index.html : data-cms inconnu {n.attr('data-cms')!r}")

    # ---- Trios : la regle d'abord, puis la partie ----------------
    # Un trio est identifie par sa receptrice et la PAIRE de parents,
    # non ordonnee : le referentiel note [Z8, B3] ce que la regle
    # montre B3 + Z8 (referentiels/mixalgo-savane.yml, « parents »
    # est une paire non ordonnee). Sans cela, le meme trio
    # apparaitrait deux fois.
    vus: set[tuple] = set()
    trios: list[dict] = []

    def ajouter_trio(e: str, c: str, r: str, lecture: str | None) -> None:
        cle = (frozenset((e, c)), r)
        if cle in vus:
            return
        vus.add(cle)
        trio = {
            "emettrice": element(e, original(e, 960)),
            "cable": element(c, original(c, 960)),
            "receptrice": element(r, original(r, 960)),
        }
        if lecture:
            trio["lecture"] = lecture
        trios.append(trio)

    for e, c, r, phrase in script["lecons"]:
        ajouter_trio(e, c, r, sans_balises(phrase))
    for e, c, r in script["trios"]:
        ajouter_trio(e, c, r, None)

    # ---- Bandeau : les deux rangees, SANS leur copie aria-hidden -
    # Chaque rangee est doublee (div aria-hidden) pour boucler sans
    # couture ; vitrine.js refait ce doublement lui-meme. On ne garde
    # que la premiere occurrence, rangee 1 puis rangee 2 : le script
    # recoupe la liste en deux moities, ce qui redonne les memes
    # rangees.
    bandeau: list[dict] = []
    for rangee in page.trouver(lambda n: n.attr("data-cms") == "galerie-rangee"):
        for figure in rangee.trouver(lambda n: n.balise == "figure" and "illu" in n.classes()):
            if _copie_dans(figure, rangee):
                continue
            code = code_de(figure)
            bandeau.append(element(code, original(code, 480)))

    # ---- Galerie : la grille du deck, dans l'ordre ---------------
    galerie: list[dict] = []
    grille = page.trouver(lambda n: n.attr("id") == "grille-deck")[0]
    for vignette in grille.trouver(lambda n: "vignette" in n.classes()):
        code = vignette.attr("data-code")
        nom = vignette.trouver(lambda n: "illu__nom" in n.classes())
        galerie.append(element(code, original(code, 480), nom[0].texte() if nom else None))

    # ---- Collectif : les cartes imprimees posees sur la table ----
    collectif: list[dict] = []
    table = page.trouver(lambda n: n.attr("id") == "collectif")[0]
    for image in table.trouver(lambda n: n.balise == "img" and _dans_classe(n, "table")):
        src = image.attr("src")
        code = Path(src).stem
        collectif.append(element(code, base + src))

    document = {
        "hero": hero,
        "trios": trios,
        "defilement_ms": script["cadence"],
        "bandeau": bandeau,
        "galerie": galerie,
        "collectif": collectif,
        "sections": sections,
    }
    return document


def _copie_dans(figure: Noeud, rangee: Noeud) -> bool:
    """La figure est-elle dans la COPIE aria-hidden de sa rangee ?

    On s'arrete a la rangee : tout le bandeau est lui-meme
    aria-hidden (decoratif), seule la copie interieure compte.
    """
    for a in figure.ancetres():
        if a is rangee:
            return False
        if a.attr("aria-hidden") == "true":
            return True
    return False


def _dans_classe(noeud: Noeud, classe: str) -> bool:
    return any(classe in a.classes() for a in noeud.ancetres())


# =============================================================
# Validation contre le contrat de l'API
# =============================================================
def valider(document: dict) -> None:
    sys.path.insert(0, str(BACKEND))
    try:
        from app.site.schemas import AccueilContent  # type: ignore
    except ImportError as e:
        raise SystemExit(
            f"Validation impossible ici ({e}). La commande d'amorcage "
            "valide de toute facon le document avant de l'ecrire."
        ) from e
    contenu = AccueilContent.model_validate(document)
    # Le stockage applique exclude_none : le document publie doit
    # etre celui qu'on a genere, sans perte.
    if contenu.model_dump(mode="json", exclude_none=True) != document:
        raise SystemExit("Le schema a modifie le document (normalisation d'URL ?)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("-o", "--sortie", type=Path, help="fichier JSON (defaut : sortie standard)")
    parser.add_argument("--base", default="https://mixalgo.com",
                        help="origine publique de la vitrine (defaut : https://mixalgo.com)")
    parser.add_argument("--valider", action="store_true",
                        help="valider contre app.site.schemas.AccueilContent (pydantic requis)")
    args = parser.parse_args()

    document = construire(args.base.rstrip("/"))
    if args.valider:
        valider(document)

    texte = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    if args.sortie:
        args.sortie.write_text(texte, encoding="utf-8")
    else:
        sys.stdout.write(texte)

    print(
        f"{len(document['trios'])} trios, {len(document['bandeau'])} images de bandeau, "
        f"{len(document['galerie'])} de galerie, {len(document['collectif'])} cartes collectif"
        + (" -- document valide." if args.valider else "."),
        file=sys.stderr,
    )


if __name__ == "__main__":
    main()
