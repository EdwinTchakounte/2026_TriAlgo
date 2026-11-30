# =============================================================
# FICHIER : tests/test_classement_profil.py
# ROLE    : Profil joueur, classement par jeu, statistiques perso
# =============================================================
#
# Le classement et les statistiques ne stockent rien : ils lisent
# user_games et user_sessions. Ce qu'on verrouille ici, c'est donc
# la LECTURE : ordre (score decroissant, a egalite le plus ancien
# active d'abord), perimetre (seuls les joueurs du jeu), bornes, et
# des agregats justes pour un compte neuf comme pour un compte qui
# a joue -- un compte neuf ne doit pas recevoir des `null` la ou
# l'ecran Profil attend des zeros.
#
# Cote profil : un PATCH est partiel, `selected_game_id: null`
# deselectionne explicitement alors qu'un champ absent ne touche a
# rien. La difference entre "absent" et "null" est facile a perdre
# lors d'une refonte du schema.
# =============================================================

import uuid

import pytest

from .conftest import creer_jeu, inscrire
from .test_progression import activer, partie

PROFIL = "/api/me/profile"
STATS = "/api/me/stats"
PARTIES = "/api/me/sessions"


def classement(game_id: str) -> str:
    return f"/api/games/{game_id}/leaderboard"


# =============================================================
# Profil
# =============================================================
async def test_profil_par_defaut(client, joueur):
    r = await client.get(PROFIL, headers=joueur.headers)
    assert r.status_code == 200
    assert r.json() == {
        "user_id": joueur.id, "username": "Joueur", "avatar_id": "avatar_1",
        "selected_game_id": None, "stars": 10, "stars_max": 50,
    }


async def test_profil_exige_une_authentification(client):
    assert (await client.get(PROFIL)).status_code == 401
    assert (await client.patch(PROFIL, json={"username": "x"})).status_code == 401


async def test_patch_partiel_du_profil(client, joueur):
    r = await client.patch(PROFIL, json={"username": "Lionne"}, headers=joueur.headers)
    assert r.status_code == 200
    assert r.json()["username"] == "Lionne"
    assert r.json()["avatar_id"] == "avatar_1"

    r = await client.patch(PROFIL, json={"avatar_id": "avatar_7"}, headers=joueur.headers)
    assert (r.json()["username"], r.json()["avatar_id"]) == ("Lionne", "avatar_7")

    # Patch vide : no-op, pas une erreur.
    r = await client.patch(PROFIL, json={}, headers=joueur.headers)
    assert r.status_code == 200
    assert r.json()["username"] == "Lionne"


@pytest.mark.parametrize("corps", [
    {"username": ""}, {"username": "x" * 61}, {"avatar_id": "a" * 41},
    {"selected_game_id": "pas-un-uuid"},
])
async def test_patch_profil_invalide_422(client, joueur, corps):
    r = await client.patch(PROFIL, json=corps, headers=joueur.headers)
    assert r.status_code == 422


async def test_le_profil_ne_permet_pas_de_s_attribuer_des_etoiles(client, joueur):
    # stars n'est pas dans ProfileUpdate : le champ est ignore.
    r = await client.patch(PROFIL, json={"stars": 50}, headers=joueur.headers)
    assert r.status_code == 200
    assert r.json()["stars"] == 10


async def test_jeu_selectionne_absent_null_et_inexistant(client, joueur, jeu):
    r = await client.patch(PROFIL, json={"selected_game_id": str(uuid.uuid4())},
                           headers=joueur.headers)
    assert r.status_code == 404

    r = await client.patch(PROFIL, json={"selected_game_id": jeu["id"]}, headers=joueur.headers)
    assert r.json()["selected_game_id"] == jeu["id"]

    # Champ ABSENT : la selection reste.
    r = await client.patch(PROFIL, json={"username": "Autre"}, headers=joueur.headers)
    assert r.json()["selected_game_id"] == jeu["id"]

    # Champ a null EXPLICITE : deselection.
    r = await client.patch(PROFIL, json={"selected_game_id": None}, headers=joueur.headers)
    assert r.json()["selected_game_id"] is None


# =============================================================
# Classement
# =============================================================
async def test_classement_jeu_inexistant_404(client, joueur):
    r = await client.get(classement(str(uuid.uuid4())), headers=joueur.headers)
    assert r.status_code == 404


@pytest.mark.parametrize("limite", [0, 101])
async def test_classement_limite_hors_bornes_400(client, joueur, jeu, limite):
    r = await client.get(classement(jeu["id"]), params={"limit": limite}, headers=joueur.headers)
    assert r.status_code == 400


async def test_classement_exige_une_authentification(client, jeu):
    assert (await client.get(classement(jeu["id"]))).status_code == 401


async def test_classement_ordre_egalites_et_perimetre(client, admin, joueur, jeu):
    gid = jeu["id"]
    # Trois joueurs actives dans cet ordre : joueur, b, c.
    b = await inscrire(client)
    c = await inscrire(client)
    await activer(client, admin, joueur, gid, code="CODE-A")
    await activer(client, admin, b, gid, code="CODE-B", device="appareil-b")
    await activer(client, admin, c, gid, code="CODE-C", device="appareil-c")
    await client.patch(PROFIL, json={"username": "Cesar", "avatar_id": "avatar_3"},
                       headers=c.headers)

    # c : 300 ; joueur et b a egalite a 100 (joueur active en premier).
    await client.post(PARTIES, json=partie(gid, score_gained=300), headers=c.headers)
    await client.post(PARTIES, json=partie(gid, score_gained=100), headers=b.headers)
    await client.post(PARTIES, json=partie(gid, score_gained=100), headers=joueur.headers)

    # Un inscrit sans code, et un joueur d'un AUTRE jeu au gros score :
    # aucun des deux ne doit figurer ici.
    await inscrire(client)
    autre_jeu = await creer_jeu(client, admin, "Autre jeu")
    d = await inscrire(client)
    await activer(client, admin, d, autre_jeu["id"], code="CODE-D", device="appareil-d")
    await client.post(PARTIES, json=partie(autre_jeu["id"], score_gained=999), headers=d.headers)

    r = await client.get(classement(gid), headers=joueur.headers)
    assert r.status_code == 200
    corps = r.json()
    assert corps["game_id"] == gid
    ordre = [(e["rank"], e["user_id"], e["total_score"]) for e in corps["entries"]]
    assert ordre == [(1, c.id, 300), (2, joueur.id, 100), (3, b.id, 100)]
    premier = corps["entries"][0]
    assert (premier["username"], premier["avatar_id"]) == ("Cesar", "avatar_3")
    assert premier["current_level"] == 2

    r = await client.get(classement(gid), params={"limit": 1}, headers=joueur.headers)
    assert [e["user_id"] for e in r.json()["entries"]] == [c.id]


# =============================================================
# Statistiques personnelles
# =============================================================
async def test_statistiques_d_un_compte_neuf_sont_des_zeros(client, joueur):
    r = await client.get(STATS, headers=joueur.headers)
    assert r.status_code == 200
    assert r.json() == {
        "games_activated": 0, "total_sessions_played": 0, "sessions_passed": 0,
        "total_score_cumulated": 0, "best_session_score": 0, "total_stars_earned": 0,
    }


async def test_statistiques_agregees_sur_plusieurs_jeux(client, admin, joueur, jeu):
    second = await creer_jeu(client, admin, "Second jeu")
    await activer(client, admin, joueur, jeu["id"], code="CODE-1")
    await activer(client, admin, joueur, second["id"], code="CODE-2")
    await client.post(PARTIES, json=partie(jeu["id"], score_gained=120, stars_earned=3),
                      headers=joueur.headers)
    await client.post(PARTIES, json=partie(jeu["id"], score_gained=40, passed=False,
                                           stars_earned=0), headers=joueur.headers)
    await client.post(PARTIES, json=partie(second["id"], score_gained=70, stars_earned=1),
                      headers=joueur.headers)

    # Les parties d'un autre joueur ne comptent pas.
    autre = await inscrire(client)
    await activer(client, admin, autre, jeu["id"], code="CODE-3", device="appareil-x")
    await client.post(PARTIES, json=partie(jeu["id"], score_gained=900), headers=autre.headers)

    r = await client.get(STATS, headers=joueur.headers)
    assert r.json() == {
        "games_activated": 2, "total_sessions_played": 3, "sessions_passed": 2,
        "total_score_cumulated": 230, "best_session_score": 120, "total_stars_earned": 4,
    }


async def test_statistiques_exigent_une_authentification(client):
    assert (await client.get(STATS)).status_code == 401
