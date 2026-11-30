# =============================================================
# FICHIER : tests/test_collectif.py
# ROLE    : Le mode collectif (module app/collective)
# =============================================================
#
# En mode collectif, un animateur annonce un numero de trio
# (« T2 ») et l'app de chaque joueur demande au serveur ce qu'il
# recouvre. Le point delicat est l'enfant : son emettrice n'est pas
# stockee sur la ligne, elle se lit sur le parent (N2.E = N1.R).
# C'est exactement le cas valide en navigateur reel (CLAUDE.md §7) ;
# ces tests le figent, avec les reponses « trio inexistant » qui
# ne doivent jamais etre des erreurs HTTP (l'app affiche un message,
# elle ne plante pas), et l'exigence d'un compte connecte.
# =============================================================

from uuid import uuid4

from .conftest import creer_jeu


def _url(game_id) -> str:
    return f"/api/games/{game_id}/verify-collective"


async def test_trio_racine_resolu(client, joueur, jeu, chaine):
    r = await client.post(_url(jeu["id"]), json={"node_index": 1}, headers=joueur.headers)
    assert r.status_code == 200
    assert r.json() == {
        "exists": True, "node_index": 1, "depth": 1,
        "emettrice_label": "A", "cable_label": "B", "receptrice_label": "C",
        "message": None,
    }


async def test_trio_enfant_emettrice_heritee_du_parent(client, joueur, jeu, chaine):
    # N2 n'a pas d'emettrice en base : le serveur doit annoncer C,
    # la receptrice de N1, et pas un libelle vide.
    r = await client.post(_url(jeu["id"]), json={"node_index": 2}, headers=joueur.headers)
    corps = r.json()
    assert corps["exists"] is True
    assert corps["depth"] == 2
    assert (corps["emettrice_label"], corps["cable_label"], corps["receptrice_label"]) \
        == ("C", "D", "E")


async def test_numero_inconnu_200_exists_false(client, joueur, jeu, chaine):
    r = await client.post(_url(jeu["id"]), json={"node_index": 99}, headers=joueur.headers)
    assert r.status_code == 200
    corps = r.json()
    assert corps["exists"] is False
    assert corps["emettrice_label"] is None
    assert corps["message"] == "Trio inexistant pour ce jeu"


async def test_numero_d_un_autre_jeu_non_trouve(client, admin, joueur, chaine):
    # Les numeros sont propres a chaque jeu : T1 du jeu A n'existe
    # pas dans un jeu B vide.
    autre = await creer_jeu(client, admin, "Autre jeu")
    r = await client.post(_url(autre["id"]), json={"node_index": 1}, headers=joueur.headers)
    assert r.json()["exists"] is False


async def test_jeu_inexistant_404(client, joueur):
    r = await client.post(_url(uuid4()), json={"node_index": 1}, headers=joueur.headers)
    assert r.status_code == 404


async def test_numero_invalide_422(client, joueur, jeu):
    for valeur in (0, -1, "T1"):
        r = await client.post(_url(jeu["id"]), json={"node_index": valeur},
                              headers=joueur.headers)
        assert r.status_code == 422, valeur


async def test_anonyme_refuse_401(client, jeu, chaine):
    # Sans compte, cet endpoint permettrait d'aspirer tout le graphe
    # en iterant sur les numeros.
    r = await client.post(_url(jeu["id"]), json={"node_index": 1})
    assert r.status_code == 401
