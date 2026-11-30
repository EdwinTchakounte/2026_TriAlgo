# =============================================================
# FICHIER : tests/test_deck_et_parcours.py
# ROLE    : Cartes debloquees (deck) et noeuds deja joues
# =============================================================
#
# POURQUOI CE FICHIER EXISTE
# --------------------------
# POST /api/me/played-nodes et POST /api/me/unlocked-cards sont
# documentes comme IDEMPOTENTS : l'application les rejoue sans
# hesiter (reseau instable, reprise de partie). Ils repondaient
# pourtant 500 au rejeu : le `db.rollback()` qui rattrapait le
# conflit UNIQUE expirait le `user` injecte, et la lecture suivante
# de `user.id` declenchait un MissingGreenlet (CLAUDE.md, section 7).
#
# Les deux routes passent desormais par INSERT ... ON CONFLICT DO
# NOTHING. Les tests de rejeu ci-dessous sont les gardiens de cette
# correction : un retour au motif try/commit/rollback les ferait
# echouer immediatement.
#
# Le reste verrouille le cloisonnement : un joueur ne lit ni ne
# remet a zero les donnees d'un autre, et une carte ne se debloque
# que dans le jeu auquel elle appartient.
# =============================================================

import uuid
from uuid import UUID

import pytest
from sqlalchemy import text

from .conftest import creer_carte, creer_jeu, inscrire

DECK = "/api/me/unlocked-cards"
JOUES = "/api/me/played-nodes"


# =============================================================
# unlocked-cards
# =============================================================
async def test_debloquer_une_carte_renvoie_label_et_image(client, joueur, jeu, cartes):
    carte = cartes["A"]
    r = await client.post(DECK, json={"card_id": carte["id"], "game_id": jeu["id"]},
                          headers=joueur.headers)
    assert r.status_code == 201, r.text
    corps = r.json()
    assert corps["card_id"] == carte["id"]
    assert corps["game_id"] == jeu["id"]
    assert corps["label"] == "A"
    assert corps["image_url"]


async def test_rejouer_un_deblocage_est_idempotent_et_ne_fait_pas_500(client, session, joueur,
                                                                       jeu, cartes):
    # REGRESSION : ce second appel repondait 500 (MissingGreenlet).
    corps = {"card_id": cartes["A"]["id"], "game_id": jeu["id"]}
    premier = await client.post(DECK, json=corps, headers=joueur.headers)
    second = await client.post(DECK, json=corps, headers=joueur.headers)
    assert premier.status_code == second.status_code == 201
    # La ligne existante est renvoyee telle quelle, date d'origine comprise.
    assert second.json()["unlocked_at"] == premier.json()["unlocked_at"]

    lignes = await session.scalar(
        text("SELECT count(*) FROM user_unlocked_cards WHERE user_id = :u"),
        {"u": UUID(joueur.id)},
    )
    assert lignes == 1


async def test_carte_d_un_autre_jeu_404(client, admin, joueur, jeu, cartes):
    # Anti-cross-game : declarer le jeu B pour une carte du jeu A ne
    # doit pas glisser la carte dans le deck du jeu B.
    autre_jeu = await creer_jeu(client, admin, "Autre jeu")
    r = await client.post(DECK, json={"card_id": cartes["A"]["id"], "game_id": autre_jeu["id"]},
                          headers=joueur.headers)
    assert r.status_code == 404


async def test_carte_inexistante_404(client, joueur, jeu):
    r = await client.post(DECK, json={"card_id": str(uuid.uuid4()), "game_id": jeu["id"]},
                          headers=joueur.headers)
    assert r.status_code == 404


async def test_le_deck_est_personnel_et_limite_au_jeu(client, admin, joueur, jeu, cartes):
    autre_jeu = await creer_jeu(client, admin, "Autre jeu")
    carte_ailleurs = await creer_carte(client, admin, autre_jeu["id"], "Z")
    for nom in ("A", "B"):
        await client.post(DECK, json={"card_id": cartes[nom]["id"], "game_id": jeu["id"]},
                          headers=joueur.headers)
    await client.post(DECK, json={"card_id": carte_ailleurs["id"], "game_id": autre_jeu["id"]},
                      headers=joueur.headers)

    r = await client.get(DECK, params={"game_id": jeu["id"]}, headers=joueur.headers)
    assert r.status_code == 200
    assert sorted(c["label"] for c in r.json()) == ["A", "B"]

    autre = await inscrire(client)
    r = await client.get(DECK, params={"game_id": jeu["id"]}, headers=autre.headers)
    assert r.json() == []


async def test_deck_exige_game_id_et_authentification(client, joueur):
    assert (await client.get(DECK, headers=joueur.headers)).status_code == 422
    assert (await client.get(DECK, params={"game_id": str(uuid.uuid4())})).status_code == 401
    r = await client.post(DECK, json={"card_id": str(uuid.uuid4()), "game_id": str(uuid.uuid4())})
    assert r.status_code == 401


# =============================================================
# played-nodes
# =============================================================
async def test_marquer_un_noeud_joue(client, joueur, jeu):
    r = await client.post(JOUES, json={"game_id": jeu["id"], "tracking_key": "N1:D1:t0"},
                          headers=joueur.headers)
    assert r.status_code == 201, r.text
    corps = r.json()
    assert corps["tracking_key"] == "N1:D1:t0"
    assert corps["user_id"] == joueur.id


async def test_rejouer_un_marquage_est_idempotent_et_ne_fait_pas_500(client, session, joueur, jeu):
    # REGRESSION : ce second appel repondait 500 (MissingGreenlet).
    corps = {"game_id": jeu["id"], "tracking_key": "N1:D1:t0"}
    premier = await client.post(JOUES, json=corps, headers=joueur.headers)
    second = await client.post(JOUES, json=corps, headers=joueur.headers)
    assert premier.status_code == second.status_code == 201
    # Meme ligne : meme identifiant, meme date.
    assert second.json() == premier.json()

    lignes = await session.scalar(
        text("SELECT count(*) FROM user_played_nodes WHERE user_id = :u"),
        {"u": UUID(joueur.id)},
    )
    assert lignes == 1


@pytest.mark.parametrize("cle", ["", "x" * 256])
async def test_tracking_key_hors_bornes_422(client, joueur, jeu, cle):
    r = await client.post(JOUES, json={"game_id": jeu["id"], "tracking_key": cle},
                          headers=joueur.headers)
    assert r.status_code == 422


async def test_marquer_sur_un_jeu_inexistant_404(client, joueur):
    r = await client.post(JOUES, json={"game_id": str(uuid.uuid4()), "tracking_key": "k"},
                          headers=joueur.headers)
    assert r.status_code == 404


async def test_liste_des_noeuds_joues_personnelle_et_par_jeu(client, admin, joueur, jeu):
    autre_jeu = await creer_jeu(client, admin, "Autre jeu")
    for cle in ("k1", "k2"):
        await client.post(JOUES, json={"game_id": jeu["id"], "tracking_key": cle},
                          headers=joueur.headers)
    await client.post(JOUES, json={"game_id": autre_jeu["id"], "tracking_key": "k3"},
                      headers=joueur.headers)
    autre = await inscrire(client)
    # Meme cle chez un autre joueur : l'unicite est PAR joueur.
    r = await client.post(JOUES, json={"game_id": jeu["id"], "tracking_key": "k1"},
                          headers=autre.headers)
    assert r.status_code == 201

    r = await client.get(JOUES, params={"game_id": jeu["id"]}, headers=joueur.headers)
    assert r.status_code == 200
    assert sorted(n["tracking_key"] for n in r.json()) == ["k1", "k2"]
    assert all(n["user_id"] == joueur.id for n in r.json())

    r = await client.get(JOUES, params={"game_id": jeu["id"]}, headers=autre.headers)
    assert [n["tracking_key"] for n in r.json()] == ["k1"]


async def test_remise_a_zero_ne_touche_que_mes_lignes_de_ce_jeu(client, admin, joueur, jeu):
    autre_jeu = await creer_jeu(client, admin, "Autre jeu")
    autre = await inscrire(client)
    await client.post(JOUES, json={"game_id": jeu["id"], "tracking_key": "k1"},
                      headers=joueur.headers)
    await client.post(JOUES, json={"game_id": autre_jeu["id"], "tracking_key": "k2"},
                      headers=joueur.headers)
    await client.post(JOUES, json={"game_id": jeu["id"], "tracking_key": "k1"},
                      headers=autre.headers)

    r = await client.delete(JOUES, params={"game_id": jeu["id"]}, headers=joueur.headers)
    assert r.status_code == 204
    assert r.content == b""

    assert (await client.get(JOUES, params={"game_id": jeu["id"]},
                             headers=joueur.headers)).json() == []
    # L'autre jeu du meme joueur est intact...
    restants = (await client.get(JOUES, params={"game_id": autre_jeu["id"]},
                                 headers=joueur.headers)).json()
    assert [n["tracking_key"] for n in restants] == ["k2"]
    # ... et les lignes de l'autre joueur aussi.
    restants = (await client.get(JOUES, params={"game_id": jeu["id"]},
                                 headers=autre.headers)).json()
    assert [n["tracking_key"] for n in restants] == ["k1"]


async def test_un_autre_joueur_ne_peut_pas_effacer_mon_parcours(client, joueur, jeu):
    await client.post(JOUES, json={"game_id": jeu["id"], "tracking_key": "k1"},
                      headers=joueur.headers)
    autre = await inscrire(client)
    # La route ne prend que game_id : elle ne peut viser que les
    # lignes de l'appelant. Le 204 est normal, l'effet est nul.
    r = await client.delete(JOUES, params={"game_id": jeu["id"]}, headers=autre.headers)
    assert r.status_code == 204
    restants = (await client.get(JOUES, params={"game_id": jeu["id"]},
                                 headers=joueur.headers)).json()
    assert len(restants) == 1


async def test_noeuds_joues_exigent_une_authentification(client, jeu):
    params = {"game_id": jeu["id"]}
    assert (await client.get(JOUES, params=params)).status_code == 401
    assert (await client.delete(JOUES, params=params)).status_code == 401
    r = await client.post(JOUES, json={"game_id": jeu["id"], "tracking_key": "k"})
    assert r.status_code == 401
