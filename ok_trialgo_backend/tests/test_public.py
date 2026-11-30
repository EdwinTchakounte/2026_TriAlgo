# =============================================================
# FICHIER : tests/test_public.py
# ROLE    : Endpoints de decouverte sans authentification
#           (module app/public)
# =============================================================
#
# /api/public/* est ouvert a tout le monde, sans jeton : c'est ce
# que lit la vitrine avant toute inscription. Deux promesses y sont
# verrouillees :
#
#   - UN BROUILLON N'EXISTE PAS pour le public : ni dans la liste,
#     ni par son id (404, pas 403, pour ne pas confirmer son
#     existence), ni par ses cartes. Et cela meme si la requete porte
#     un jeton admin : la route publique ne regarde pas le jeton.
#
#   - AUCUN CHAMP SENSIBLE : pas de card_type (il revelerait le role
#     de chaque carte et aiderait a deviner les fusions), pas
#     d'object_key, pas d'is_active ni de created_at. On teste
#     l'ensemble exact des cles, pour qu'un champ ajoute par megarde
#     au schema fasse echouer la suite.
# =============================================================

import uuid

from .conftest import creer_carte, creer_jeu

CHAMPS_JEU = {"id", "name", "description", "theme", "cover_image"}
CHAMPS_CARTE = {"id", "game_id", "label", "image_url", "thumb_url"}


async def _depublier(client, admin, jeu):
    r = await client.patch(f"/api/games/{jeu['id']}", json={"is_active": False},
                           headers=admin.headers)
    assert r.status_code == 200, r.text


# -------------------------------------------------------------
# Jeux
# -------------------------------------------------------------
async def test_liste_sans_jeton_ne_montre_que_les_jeux_actifs(client, admin):
    ancien = await creer_jeu(client, admin, "Ancien")
    brouillon = await creer_jeu(client, admin, "Brouillon")
    recent = await creer_jeu(client, admin, "Recent")
    await _depublier(client, admin, brouillon)

    r = await client.get("/api/public/games")
    assert r.status_code == 200
    jeux = r.json()
    # Du plus recent au plus ancien.
    assert [j["id"] for j in jeux] == [recent["id"], ancien["id"]]
    for j in jeux:
        assert set(j) == CHAMPS_JEU


async def test_liste_vide_sur_base_vide(client):
    r = await client.get("/api/public/games")
    assert r.status_code == 200
    assert r.json() == []


async def test_un_jeton_admin_ne_revele_pas_les_brouillons_ici(client, admin):
    brouillon = await creer_jeu(client, admin, "Brouillon")
    await _depublier(client, admin, brouillon)
    r = await client.get("/api/public/games", headers=admin.headers)
    assert r.json() == []
    r = await client.get(f"/api/public/games/{brouillon['id']}", headers=admin.headers)
    assert r.status_code == 404


async def test_detail_d_un_jeu_actif(client, admin):
    r = await client.post("/api/games",
                          json={"name": "Savane", "description": "Des lions", "theme": "animaux"},
                          headers=admin.headers)
    jeu = r.json()
    r = await client.get(f"/api/public/games/{jeu['id']}")
    assert r.status_code == 200
    assert r.json() == {"id": jeu["id"], "name": "Savane", "description": "Des lions",
                        "theme": "animaux", "cover_image": None}


async def test_detail_brouillon_ou_inconnu_404(client, admin, jeu):
    await _depublier(client, admin, jeu)
    assert (await client.get(f"/api/public/games/{jeu['id']}")).status_code == 404
    assert (await client.get(f"/api/public/games/{uuid.uuid4()}")).status_code == 404
    assert (await client.get("/api/public/games/pas-un-uuid")).status_code == 422


# -------------------------------------------------------------
# Cartes
# -------------------------------------------------------------
async def test_cartes_sans_jeton_triees_par_libelle_sans_card_type(client, admin, jeu):
    for label, role in (("Zebre", "receptrice"), ("Aigle", "cable"), ("Lion", "emettrice")):
        await creer_carte(client, admin, jeu["id"], label, card_type=role)

    r = await client.get(f"/api/public/games/{jeu['id']}/cards")
    assert r.status_code == 200
    cartes = r.json()
    assert [c["label"] for c in cartes] == ["Aigle", "Lion", "Zebre"]
    for c in cartes:
        assert set(c) == CHAMPS_CARTE
        assert c["game_id"] == jeu["id"]
        assert c["image_url"]
        assert c["thumb_url"]


async def test_les_urls_publiques_servent_bien_l_image(client, admin, jeu):
    await creer_carte(client, admin, jeu["id"], "Lion")
    carte = (await client.get(f"/api/public/games/{jeu['id']}/cards")).json()[0]
    # On ne garde que le chemin : PUBLIC_BASE_URL vise un hote reel.
    chemin = carte["thumb_url"][carte["thumb_url"].index("/api/cards/file/"):]
    r = await client.get(chemin)
    assert r.status_code == 200
    assert r.headers["content-type"] == "image/jpeg"


async def test_cartes_cloisonnees_par_jeu(client, admin, jeu):
    autre = await creer_jeu(client, admin, "Autre")
    await creer_carte(client, admin, jeu["id"], "Mienne")
    await creer_carte(client, admin, autre["id"], "Intruse")
    labels = [c["label"] for c in (await client.get(f"/api/public/games/{jeu['id']}/cards")).json()]
    assert labels == ["Mienne"]


async def test_cartes_d_un_brouillon_ou_jeu_inconnu_404(client, admin, jeu):
    await creer_carte(client, admin, jeu["id"], "Secret")
    await _depublier(client, admin, jeu)
    assert (await client.get(f"/api/public/games/{jeu['id']}/cards")).status_code == 404
    assert (await client.get(f"/api/public/games/{uuid.uuid4()}/cards")).status_code == 404


async def test_parametre_limite(client, admin, jeu):
    for label in ("A", "B", "C"):
        await creer_carte(client, admin, jeu["id"], label)
    url = f"/api/public/games/{jeu['id']}/cards"
    r = await client.get(url, params={"limite": 2})
    assert r.status_code == 200
    # La limite s'applique APRES le tri : ce sont les deux premieres.
    assert [c["label"] for c in r.json()] == ["A", "B"]
    # Bornes [1, 500].
    assert (await client.get(url, params={"limite": 0})).status_code == 422
    assert (await client.get(url, params={"limite": 501})).status_code == 422
    assert (await client.get(url, params={"limite": 500})).status_code == 200
