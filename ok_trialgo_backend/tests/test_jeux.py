# =============================================================
# FICHIER : tests/test_jeux.py
# ROLE    : CRUD des jeux (module app/games)
# =============================================================
#
# Un jeu est le conteneur de tout le reste : cartes, noeuds,
# codes. Ce fichier verrouille trois choses :
#
#   1. LES ECRITURES SONT RESERVEES AUX ADMINS. Un joueur qui
#      pourrait creer, modifier ou supprimer un jeu casserait le
#      catalogue de tout le monde.
#
#   2. LA VISIBILITE HYBRIDE DES BROUILLONS. GET /api/games et
#      GET /api/games/{id} changent de comportement selon le
#      jeton : l'admin voit les jeux inactifs (en preparation),
#      les autres non -- et pas meme par leur identifiant direct,
#      sinon un brouillon fuirait a qui devine son UUID. Un jeton
#      invalide degrade en "anonyme" au lieu de bloquer.
#
#   3. LA SUPPRESSION EN CASCADE. Supprimer un jeu doit emporter
#      ses cartes et ses noeuds, sans quoi la base garderait des
#      lignes rattachees a un jeu qui n'existe plus.
# =============================================================

import uuid

from sqlalchemy import func, select

from app.cards.models import Card
from app.nodes.models import GameNode

from .conftest import creer_jeu


async def _brouillon(client, admin, nom="Brouillon") -> dict:
    """Un jeu cree puis depublie : la creation le publie par defaut."""
    jeu = await creer_jeu(client, admin, nom)
    r = await client.patch(f"/api/games/{jeu['id']}", json={"is_active": False},
                           headers=admin.headers)
    assert r.status_code == 200, r.text
    return r.json()


# -------------------------------------------------------------
# Creation
# -------------------------------------------------------------
async def test_creation_par_un_admin(client, admin):
    r = await client.post("/api/games",
                          json={"name": "Savane", "description": "Des lions", "theme": "animaux"},
                          headers=admin.headers)
    assert r.status_code == 201, r.text
    jeu = r.json()
    assert jeu["name"] == "Savane"
    assert jeu["description"] == "Des lions"
    assert jeu["theme"] == "animaux"
    assert jeu["cover_image"] is None
    # Le modele publie par defaut : GameCreate n'expose pas is_active.
    assert jeu["is_active"] is True
    uuid.UUID(jeu["id"])


async def test_creation_refusee_au_joueur_403_et_a_l_anonyme_401(client, joueur):
    r = await client.post("/api/games", json={"name": "Pirate"}, headers=joueur.headers)
    assert r.status_code == 403
    r = await client.post("/api/games", json={"name": "Pirate"})
    assert r.status_code == 401


async def test_creation_validation_des_champs_422(client, admin):
    invalides = [
        {},
        {"name": ""},
        {"name": "x" * 121},
        {"name": "ok", "theme": "t" * 61},
    ]
    for corps in invalides:
        r = await client.post("/api/games", json=corps, headers=admin.headers)
        assert r.status_code == 422, corps


# -------------------------------------------------------------
# Lecture : visibilite des brouillons
# -------------------------------------------------------------
async def test_liste_admin_voit_les_brouillons_les_autres_non(client, admin, joueur):
    publie = await creer_jeu(client, admin, "Publie")
    brouillon = await _brouillon(client, admin)

    ids_admin = {j["id"] for j in (await client.get("/api/games", headers=admin.headers)).json()}
    assert ids_admin == {publie["id"], brouillon["id"]}

    for headers in (joueur.headers, {}, {"Authorization": "Bearer jeton-bidon"}):
        r = await client.get("/api/games", headers=headers)
        # Un jeton invalide n'est pas un 401 ici : la route degrade
        # en anonyme, ce qui garde la liste publique consultable.
        assert r.status_code == 200
        assert [j["id"] for j in r.json()] == [publie["id"]]


async def test_liste_triee_du_plus_recent_au_plus_ancien(client, admin):
    premier = await creer_jeu(client, admin, "Premier")
    second = await creer_jeu(client, admin, "Second")
    ids = [j["id"] for j in (await client.get("/api/games", headers=admin.headers)).json()]
    assert ids == [second["id"], premier["id"]]


async def test_un_brouillon_est_introuvable_par_son_id_pour_un_non_admin(client, admin, joueur):
    brouillon = await _brouillon(client, admin)
    url = f"/api/games/{brouillon['id']}"
    # 404 et non 403 : un 403 confirmerait que le brouillon existe.
    assert (await client.get(url, headers=joueur.headers)).status_code == 404
    assert (await client.get(url)).status_code == 404
    r = await client.get(url, headers=admin.headers)
    assert r.status_code == 200
    assert r.json()["is_active"] is False


async def test_detail_jeu_inconnu_404_et_id_mal_forme_422(client, admin):
    r = await client.get(f"/api/games/{uuid.uuid4()}", headers=admin.headers)
    assert r.status_code == 404
    r = await client.get("/api/games/pas-un-uuid", headers=admin.headers)
    assert r.status_code == 422


# -------------------------------------------------------------
# Modification
# -------------------------------------------------------------
async def test_patch_partiel_ne_touche_que_les_champs_fournis(client, admin):
    r = await client.post("/api/games",
                          json={"name": "Savane", "description": "Des lions", "theme": "animaux"},
                          headers=admin.headers)
    jeu = r.json()
    r = await client.patch(f"/api/games/{jeu['id']}", json={"theme": "faune"},
                           headers=admin.headers)
    assert r.status_code == 200, r.text
    maj = r.json()
    assert maj["theme"] == "faune"
    assert maj["name"] == "Savane"
    assert maj["description"] == "Des lions"
    assert maj["created_at"] == jeu["created_at"]


async def test_republication_rend_le_jeu_visible_aux_joueurs(client, admin, joueur):
    brouillon = await _brouillon(client, admin)
    r = await client.patch(f"/api/games/{brouillon['id']}", json={"is_active": True},
                           headers=admin.headers)
    assert r.status_code == 200
    r = await client.get(f"/api/games/{brouillon['id']}", headers=joueur.headers)
    assert r.status_code == 200


async def test_patch_refuse_au_joueur_et_jeu_inconnu(client, admin, joueur, jeu):
    r = await client.patch(f"/api/games/{jeu['id']}", json={"name": "Vole"},
                           headers=joueur.headers)
    assert r.status_code == 403
    r = await client.patch(f"/api/games/{jeu['id']}", json={"name": "Vole"})
    assert r.status_code == 401
    r = await client.patch(f"/api/games/{uuid.uuid4()}", json={"name": "X"},
                           headers=admin.headers)
    assert r.status_code == 404
    r = await client.patch(f"/api/games/{jeu['id']}", json={"name": ""},
                           headers=admin.headers)
    assert r.status_code == 422
    # Rien n'a bouge.
    assert (await client.get(f"/api/games/{jeu['id']}")).json()["name"] == jeu["name"]


# -------------------------------------------------------------
# Suppression
# -------------------------------------------------------------
async def test_suppression_par_l_admin_puis_404(client, admin, jeu):
    r = await client.delete(f"/api/games/{jeu['id']}", headers=admin.headers)
    assert r.status_code == 204
    assert (await client.get(f"/api/games/{jeu['id']}", headers=admin.headers)).status_code == 404
    r = await client.delete(f"/api/games/{jeu['id']}", headers=admin.headers)
    assert r.status_code == 404


async def test_suppression_refusee_au_joueur_et_a_l_anonyme(client, joueur, jeu):
    assert (await client.delete(f"/api/games/{jeu['id']}", headers=joueur.headers)).status_code == 403
    assert (await client.delete(f"/api/games/{jeu['id']}")).status_code == 401
    assert (await client.get(f"/api/games/{jeu['id']}")).status_code == 200


async def test_suppression_emporte_cartes_et_noeuds(client, session, admin, jeu, chaine):
    gid = uuid.UUID(jeu["id"])
    # Sanity : la chaine a bien pose 5 cartes et 2 noeuds.
    assert await session.scalar(select(func.count(Card.id)).where(Card.game_id == gid)) == 5
    assert await session.scalar(select(func.count(GameNode.id)).where(GameNode.game_id == gid)) == 2

    r = await client.delete(f"/api/games/{jeu['id']}", headers=admin.headers)
    assert r.status_code == 204

    assert await session.scalar(select(func.count(Card.id)).where(Card.game_id == gid)) == 0
    assert await session.scalar(select(func.count(GameNode.id)).where(GameNode.game_id == gid)) == 0


async def test_suppression_efface_les_images_sauf_celles_de_la_vitrine(client, admin, jeu,
                                                                     cartes, session):
    # La cascade SQL n'atteint pas le stockage : sans nettoyage, chaque
    # jeu supprime laissait toutes ses images sur le disque.
    from pathlib import Path

    from app.config import settings

    racine = Path(settings.LOCAL_STORAGE_DIR)
    lignes = (await session.execute(
        select(Card.label, Card.object_key, Card.thumb_key)
        .where(Card.game_id == uuid.UUID(jeu["id"])))).all()
    fichiers = {label: [racine / k for k in (o, t) if k] for label, o, t in lignes}
    assert all(f.is_file() for liste in fichiers.values() for f in liste)

    # La vitrine montre la carte A : son image doit survivre au jeu.
    r = await client.put("/api/admin/site/accueil", headers=admin.headers, json={"contenu": {
        "galerie": [{"image_url": cartes["A"]["image_url"]}]}})
    assert r.status_code == 200, r.text

    assert (await client.delete(f"/api/games/{jeu['id']}", headers=admin.headers)).status_code == 204

    for label, liste in fichiers.items():
        principal = liste[0]
        if label == "A":
            assert principal.is_file(), "image utilisee par la vitrine effacee"
        else:
            assert not any(f.exists() for f in liste), label
