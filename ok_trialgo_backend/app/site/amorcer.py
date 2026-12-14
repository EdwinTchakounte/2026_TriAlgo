# =============================================================
# FICHIER : app/site/amorcer.py
# ROLE    : Commande d'amorcage du document "accueil" de la vitrine
# =============================================================
#
# A QUOI SERT CETTE COMMANDE
# --------------------------
# Tant que rien n'a ete publie, le document "accueil" est vide : la
# vitrine montre son contenu statique, et l'ecran « Vitrine du site »
# du studio n'affiche RIEN. L'administrateur partirait d'une page
# blanche au lieu de partir de ce que montre le site.
#
# vitrine/outils/generer_document_accueil.py fabrique, a partir du
# HTML et du script de la vitrine, un document qui reproduit la page
# a l'identique. Cette commande l'ecrit en base, la ou le PUT du
# studio l'aurait ecrit :
#
#   python -m app.site.amorcer accueil.json            # base vide seulement
#   python -m app.site.amorcer accueil.json --forcer   # ecrase l'existant
#
# POURQUOI UNE COMMANDE ET PAS UN APPEL AU PUT
# --------------------------------------------
# Le PUT exige un jeton d'admin, donc un mot de passe tape quelque
# part, et ne sait pas dire « seulement si c'est vide ». La commande
# tourne DANS le conteneur de l'API, qui a deja acces a la base : ni
# compte, ni jeton, ni reseau.
#
# LES MEMES GARANTIES QUE LE PUT
# ------------------------------
#   - validation par le MEME schema (AccueilContent, extra="forbid") :
#     un document que le studio ne pourrait pas publier est refuse ;
#   - ecriture par la MEME fonction (routes.enregistrer_accueil) :
#     meme format stocke, meme date de publication.
#
# LE REFUS PAR DEFAUT
# -------------------
# Si un document NON VIDE existe deja, la commande refuse et ne
# touche a rien : un administrateur a peut-etre publie entre-temps,
# et l'amorcage effacerait son travail sans prevenir. --forcer leve
# ce garde-fou, explicitement.
#
# CODES DE SORTIE
#   0  document ecrit
#   1  fichier illisible ou document invalide (rien n'est ecrit)
#   2  un document existe deja, --forcer absent (rien n'est ecrit)
# =============================================================

from __future__ import annotations

import argparse
import asyncio
import json
import sys
from pathlib import Path

from pydantic import ValidationError
from sqlalchemy.ext.asyncio import AsyncSession

# Le module, pas ses noms : les tests remplacent SessionLocal et
# engine dans app.db (voir tests/conftest.py). Les lire au moment
# de l'appel garantit qu'on utilise la base de test.
from .. import db as db_module
from .models import SiteContent
from .routes import CLE_ACCUEIL, enregistrer_accueil
from .schemas import AccueilContent

SORTIE_OK = 0
SORTIE_INVALIDE = 1
SORTIE_EXISTANT = 2


class DocumentInvalide(Exception):
    """Le fichier ne contient pas un document publiable."""


class DocumentExistant(Exception):
    """Un document non vide est deja publie, et --forcer est absent."""


def valider(brut: object) -> AccueilContent:
    """Transforme le JSON lu en document valide, ou leve DocumentInvalide.

    Deux formes acceptees :
      - le document lui-meme (ce que produit l'outil de la vitrine) ;
      - l'enveloppe {"contenu": {...}, "maj_le": ...} renvoyee par
        GET /api/admin/site/accueil : une sauvegarde faite par un GET
        se reinjecte telle quelle. Sans ambiguite possible : le
        document n'a pas de cle "contenu" (extra="forbid").
    """
    if isinstance(brut, dict) and isinstance(brut.get("contenu"), dict):
        brut = brut["contenu"]
    if not isinstance(brut, dict):
        raise DocumentInvalide("le fichier doit contenir un objet JSON")
    try:
        contenu = AccueilContent.model_validate(brut)
    except ValidationError as e:
        raise DocumentInvalide(str(e)) from e
    # Un document vide ne publierait rien : l'ecrire effacerait au
    # mieux un document existant, ce qui n'est pas un amorcage.
    if not contenu.model_dump(exclude_none=True):
        raise DocumentInvalide("le document est vide, il n'y a rien a publier")
    return contenu


async def amorcer(db: AsyncSession, brut: object, *, forcer: bool = False) -> dict:
    """Valide puis ecrit le document. Renvoie le contenu stocke.

    Leve DocumentInvalide (rien n'est lu en base) ou DocumentExistant
    (rien n'est ecrit).
    """
    # Valider AVANT de lire la base : un fichier faux est signale
    # comme tel, meme quand un document existe deja.
    contenu = valider(brut)

    existant = await db.get(SiteContent, CLE_ACCUEIL)
    # Une ligne au contenu {} (tout vide publie depuis le studio)
    # compte comme vide : il n'y a rien a proteger.
    if existant is not None and existant.contenu and not forcer:
        raise DocumentExistant(
            "un document est deja publie (maj_le = "
            f"{existant.maj_le.isoformat() if existant.maj_le else '?'}) ; "
            "relancer avec --forcer pour le remplacer"
        )

    sortie = await enregistrer_accueil(db, contenu, auteur_id=None)
    return sortie.contenu


async def executer(argv: list[str] | None = None) -> int:
    """Corps de la commande, sans asyncio.run : appelable par les tests."""
    parser = argparse.ArgumentParser(
        prog="python -m app.site.amorcer",
        description="Ecrit le document 'accueil' de la vitrine en base.",
    )
    parser.add_argument("fichier", type=Path, help="document JSON (AccueilContent)")
    parser.add_argument(
        "--forcer", action="store_true",
        help="remplacer un document deja publie (refuse par defaut)",
    )
    args = parser.parse_args(argv)

    try:
        brut = json.loads(args.fichier.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        print(f"ERREUR : lecture de {args.fichier} impossible : {e}", file=sys.stderr)
        return SORTIE_INVALIDE

    async with db_module.SessionLocal() as db:
        try:
            contenu = await amorcer(db, brut, forcer=args.forcer)
        except DocumentInvalide as e:
            print(f"ERREUR : document refuse, rien n'a ete ecrit.\n{e}", file=sys.stderr)
            return SORTIE_INVALIDE
        except DocumentExistant as e:
            print(f"REFUS : {e}", file=sys.stderr)
            return SORTIE_EXISTANT

    resume = ", ".join(
        f"{len(contenu[cle])} {cle}"
        for cle in ("trios", "bandeau", "galerie", "collectif")
        if cle in contenu
    )
    print(f"Document 'accueil' ecrit ({resume or 'textes seuls'}).")
    return SORTIE_OK


def main() -> None:
    async def lancer() -> int:
        try:
            return await executer()
        finally:
            # Ferme les connexions du pool AVANT la fin de la boucle :
            # sinon asyncpg les ferme apres, et l'avertit bruyamment.
            await db_module.engine.dispose()

    sys.exit(asyncio.run(lancer()))


if __name__ == "__main__":
    main()
