# =============================================================
# FICHIER : tests/test_site_amorcer.py
# ROLE    : La commande d'amorcage du document de la vitrine
#           (python -m app.site.amorcer)
# =============================================================
#
# Ce qui est verrouille ici :
#   - sur une base vide, le document est ecrit et la vitrine le lit
#     exactement comme si le studio l'avait publie ;
#   - un document deja publie n'est JAMAIS ecrase sans --forcer :
#     l'amorcage ne doit pas effacer le travail d'un administrateur ;
#   - --forcer remplace bien le document ;
#   - un document invalide est refuse, et rien n'est ecrit.
#
# La commande est appelee par `executer(argv)`, sa forme asynchrone :
# meme analyse des arguments, meme lecture de fichier, memes codes de
# sortie que `python -m app.site.amorcer`, sans asyncio.run (pytest
# fournit deja la boucle).
# =============================================================

import json

from app.site.amorcer import SORTIE_EXISTANT, SORTIE_INVALIDE, SORTIE_OK, executer

PUBLIC = "/api/public/site/accueil"
ADMIN = "/api/admin/site/accueil"


def _original(code: str, largeur: int = 960) -> dict:
    return {"image_url": f"https://mixalgo.com/assets/originaux/{code}-{largeur}.webp",
            "code": code}


# Un extrait fidele de ce que produit vitrine/outils/generer_document_accueil.py.
DOCUMENT = {
    "hero": {"titre": "Deux cartes fusionnent.", "titre_accent": "Une troisième apparaît."},
    "trios": [
        {"emettrice": {**_original("B3"), "nom": "KEZEU"},
         "cable": {**_original("M3"), "nom": "BABADJI"},
         "receptrice": {**_original("A4"), "nom": "BEMA"},
         "lecture": "Le circuit rouge de BABADJI se pose sur l'armure de KEZEU : "
                    "BEMA porte la maille des deux."},
        {"emettrice": _original("A7"), "cable": _original("K4"), "receptrice": _original("B3")},
    ],
    "defilement_ms": 1000,
    "bandeau": [_original(c, 480) for c in ("B3", "Y5", "K2", "N1")],
    # 28 vignettes : la grille du deck actuelle (limite portee a 40).
    "galerie": [_original(f"X{i}", 480) for i in range(28)],
    "collectif": [{"image_url": f"https://mixalgo.com/assets/cartes/{c}.webp", "code": c}
                  for c in ("B3", "M3", "A4")],
    "sections": {"regle": {"titre": "Une forme, une touche, un résultat"}},
}


def _fichier(tmp_path, contenu, nom="accueil.json"):
    chemin = tmp_path / nom
    chemin.write_text(json.dumps(contenu, ensure_ascii=False), encoding="utf-8")
    return str(chemin)


async def test_amorce_une_base_vide(client, tmp_path):
    assert (await client.get(PUBLIC)).json()["contenu"] == {}

    code = await executer([_fichier(tmp_path, DOCUMENT)])
    assert code == SORTIE_OK

    r = (await client.get(PUBLIC)).json()
    # Stocke tel quel : le document genere est deja sous sa forme
    # normalisee (exclude_none, URL absolues).
    assert r["contenu"] == DOCUMENT
    assert r["maj_le"] is not None


async def test_le_studio_relit_le_document_amorce(client, admin, tmp_path):
    await executer([_fichier(tmp_path, DOCUMENT)])
    r = await client.get(ADMIN, headers=admin.headers)
    assert r.status_code == 200
    assert len(r.json()["contenu"]["galerie"]) == 28


async def test_accepte_l_enveloppe_d_un_get(client, tmp_path):
    # Une sauvegarde faite par GET se reinjecte telle quelle.
    enveloppe = {"contenu": DOCUMENT, "maj_le": "2026-12-01T10:00:00+00:00"}
    assert await executer([_fichier(tmp_path, enveloppe)]) == SORTIE_OK
    assert (await client.get(PUBLIC)).json()["contenu"] == DOCUMENT


async def test_refuse_d_ecraser_un_document_publie(client, admin, tmp_path):
    publie = {"hero": {"titre": "Publié depuis le studio"}}
    r = await client.put(ADMIN, json={"contenu": publie}, headers=admin.headers)
    assert r.status_code == 200

    code = await executer([_fichier(tmp_path, DOCUMENT)])
    assert code == SORTIE_EXISTANT
    # Rien n'a bouge.
    assert (await client.get(PUBLIC)).json()["contenu"] == publie


async def test_forcer_remplace_le_document(client, admin, session, tmp_path):
    await client.put(ADMIN, json={"contenu": {"hero": {"titre": "Ancien"}}},
                     headers=admin.headers)

    code = await executer([_fichier(tmp_path, DOCUMENT), "--forcer"])
    assert code == SORTIE_OK
    assert (await client.get(PUBLIC)).json()["contenu"] == DOCUMENT

    # Ecrit par la ligne de commande : aucun compte n'en est l'auteur.
    from app.site.models import SiteContent
    ligne = await session.get(SiteContent, "accueil")
    assert ligne.maj_par is None


async def test_un_document_vide_en_base_ne_bloque_pas(client, admin, tmp_path):
    # Tout vider depuis le studio laisse une ligne a {} : il n'y a
    # rien a proteger, l'amorcage passe sans --forcer.
    await client.put(ADMIN, json={"contenu": {}}, headers=admin.headers)
    assert await executer([_fichier(tmp_path, DOCUMENT)]) == SORTIE_OK


async def test_document_invalide_refuse_sans_rien_ecrire(client, tmp_path):
    invalides = {
        "cle inconnue": {**DOCUMENT, "titre_acent": "faute de frappe"},
        "url relative": {"galerie": [{"image_url": "/assets/originaux/B3-480.webp"}]},
        "trio a deux images identiques": {"trios": [
            {"emettrice": _original("B3"), "cable": _original("B3"), "receptrice": _original("A4")}
        ]},
        "galerie trop longue": {"galerie": [_original(f"X{i}") for i in range(41)]},
        "document vide": {},
        "pas un objet": [DOCUMENT],
    }
    for cas, contenu in invalides.items():
        code = await executer([_fichier(tmp_path, contenu)])
        assert code == SORTIE_INVALIDE, cas
        assert (await client.get(PUBLIC)).json()["contenu"] == {}, cas


async def test_fichier_illisible(client, tmp_path):
    chemin = tmp_path / "casse.json"
    chemin.write_text("{ pas du json", encoding="utf-8")
    assert await executer([str(chemin)]) == SORTIE_INVALIDE
    assert await executer([str(tmp_path / "absent.json")]) == SORTIE_INVALIDE
    assert (await client.get(PUBLIC)).json()["contenu"] == {}
