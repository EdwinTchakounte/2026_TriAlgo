# =============================================================
# FICHIER : tests/test_progression.py
# ROLE    : Jeux actives, vies, historique de parties, etoiles
# =============================================================
#
# Ces trois modules (user_games, sessions_history, stars) forment
# l'economie du joueur : un code active ouvre un jeu, chaque partie
# perdue coute une vie, les vies reviennent avec le temps, et les
# etoiles s'echangent contre une vie.
#
# La regle qui structure tout : c'est le SERVEUR qui decremente les
# vies (CLAUDE.md, section 7). Le client envoie le resultat d'une
# partie, jamais un nombre de vies. Si cette regle cedait, n'importe
# quel client modifie jouerait a l'infini.
#
# Le temps (recharge des vies, regeneration des etoiles) n'est pas
# simule par une horloge truquee : on recule simplement en base la
# date du dernier rechargement, puis on lit par HTTP comme le ferait
# l'application. C'est le meme calcul que celui de la production.
# =============================================================

import uuid
from uuid import UUID

import pytest
from sqlalchemy import text

from .conftest import Compte, creer_jeu, inscrire

MES_JEUX = "/api/me/games"
PARTIES = "/api/me/sessions"
ETOILES = "/api/me/stars"
ECHANGE = "/api/me/stars/exchange-for-life"


# =============================================================
# Mise en place : un joueur qui a active le jeu par un code
# =============================================================
async def activer(client, admin: Compte, joueur: Compte, game_id: str,
                  code: str = "CODE-0001", device: str = "appareil-1") -> dict:
    """Le parcours reel : l'admin cree un code, le joueur l'active."""
    r = await client.post("/api/admin/codes", json={"code": code, "game_id": game_id},
                          headers=admin.headers)
    assert r.status_code == 201, r.text
    r = await client.post("/api/codes/activate", json={"code": code, "device_id": device},
                          headers=joueur.headers)
    assert r.status_code == 200, r.text
    assert r.json()["success"] is True, r.text
    return r.json()


@pytest.fixture
async def jeu_active(client, admin, joueur, jeu) -> dict:
    await activer(client, admin, joueur, jeu["id"])
    return jeu


def partie(game_id: str, **modifs) -> dict:
    """Le corps envoye par l'application a la fin d'une partie."""
    corps = {
        "game_id": game_id, "level": 1, "score_gained": 100,
        "correct_answers": 5, "wrong_answers": 1, "questions_total": 6,
        "max_streak": 3, "duration_seconds": 60, "passed": True, "stars_earned": 2,
    }
    corps.update(modifs)
    return corps


async def reculer_recharge(session, user_id: str, game_id: str, *,
                           minutes: int, vies: int | None = None) -> None:
    """Place le dernier rechargement de vies `minutes` dans le passe."""
    await session.execute(
        text("UPDATE user_games SET lives_last_refill = now() - make_interval(mins => :m), "
             "lives = COALESCE(:v, lives) WHERE user_id = :u AND game_id = :g"),
        {"m": minutes, "v": vies, "u": UUID(user_id), "g": UUID(game_id)},
    )
    await session.commit()


async def vies_en_base(session, user_id: str, game_id: str) -> int:
    return await session.scalar(
        text("SELECT lives FROM user_games WHERE user_id = :u AND game_id = :g"),
        {"u": UUID(user_id), "g": UUID(game_id)},
    )


# =============================================================
# user_games : liste, detail, recharge des vies
# =============================================================
async def test_aucun_jeu_avant_activation_puis_le_jeu_apparait(client, admin, joueur, jeu):
    r = await client.get(MES_JEUX, headers=joueur.headers)
    assert r.status_code == 200
    assert r.json() == []

    await activer(client, admin, joueur, jeu["id"])
    r = await client.get(MES_JEUX, headers=joueur.headers)
    assert r.status_code == 200
    (ug,) = r.json()
    assert ug["game_id"] == jeu["id"]
    assert ug["user_id"] == joueur.id
    assert ug["activation_code"] == "CODE-0001"
    # Etat initial d'un jeu fraichement active.
    assert (ug["lives"], ug["max_lives"]) == (5, 5)
    assert (ug["current_level"], ug["total_score"]) == (1, 0)
    # Au maximum, il n'y a pas de prochaine vie a attendre.
    assert ug["seconds_to_next_life"] is None


async def test_mes_jeux_exige_une_authentification(client):
    assert (await client.get(MES_JEUX)).status_code == 401


async def test_detail_404_sans_dire_si_le_jeu_existe(client, admin, joueur, jeu):
    # Jeu existant mais non active, et jeu inexistant : meme reponse.
    # Sinon la route servirait a sonder le catalogue.
    existant = await client.get(f"{MES_JEUX}/{jeu['id']}", headers=joueur.headers)
    inexistant = await client.get(f"{MES_JEUX}/{uuid.uuid4()}", headers=joueur.headers)
    assert existant.status_code == inexistant.status_code == 404
    assert existant.json() == inexistant.json()


async def test_le_jeu_d_un_autre_joueur_reste_invisible(client, admin, joueur, jeu_active):
    autre = await inscrire(client)
    assert (await client.get(MES_JEUX, headers=autre.headers)).json() == []
    r = await client.get(f"{MES_JEUX}/{jeu_active['id']}", headers=autre.headers)
    assert r.status_code == 404


async def test_recharge_une_vie_par_demi_heure_et_persiste(client, session, joueur, jeu_active):
    gid = jeu_active["id"]
    # 2 vies, dernier rechargement il y a 65 minutes : deux tranches
    # de 30 minutes sont acquises, la troisieme est entamee de 5.
    await reculer_recharge(session, joueur.id, gid, minutes=65, vies=2)

    r = await client.get(f"{MES_JEUX}/{gid}", headers=joueur.headers)
    assert r.status_code == 200
    corps = r.json()
    assert corps["lives"] == 4
    # Reste ~25 minutes avant la suivante (marge pour la duree du test).
    assert 25 * 60 - 10 <= corps["seconds_to_next_life"] <= 25 * 60

    # La recharge est ECRITE en base, pas seulement affichee : sinon
    # chaque lecture recalculerait depuis un point de depart perime.
    assert await vies_en_base(session, joueur.id, gid) == 4


async def test_recharge_plafonnee_au_maximum(client, session, joueur, jeu_active):
    gid = jeu_active["id"]
    await reculer_recharge(session, joueur.id, gid, minutes=600, vies=1)
    (ug,) = (await client.get(MES_JEUX, headers=joueur.headers)).json()
    assert ug["lives"] == ug["max_lives"] == 5
    assert ug["seconds_to_next_life"] is None


# =============================================================
# sessions_history : le serveur tient le compte des vies
# =============================================================
async def test_partie_perdue_coute_une_vie_decidee_par_le_serveur(client, joueur, jeu_active):
    gid = jeu_active["id"]
    r = await client.post(PARTIES, json=partie(gid, passed=False, score_gained=30),
                          headers=joueur.headers)
    assert r.status_code == 201, r.text
    corps = r.json()
    assert corps["new_lives"] == 4
    assert corps["new_max_lives"] == 5
    assert corps["new_total_score"] == 30
    # Une defaite ne fait pas monter de niveau.
    assert corps["new_current_level"] == 1
    assert corps["session"]["passed"] is False

    # Et l'etat lu ensuite concorde.
    ug = (await client.get(f"{MES_JEUX}/{gid}", headers=joueur.headers)).json()
    assert ug["lives"] == 4


async def test_un_champ_lives_envoye_par_le_client_est_ignore(client, joueur, jeu_active):
    # Le schema n'a pas de champ "lives" : un client modifie qui
    # tenterait de s'en attribuer ne doit rien obtenir.
    corps = partie(jeu_active["id"], passed=False)
    corps["lives"] = 99
    r = await client.post(PARTIES, json=corps, headers=joueur.headers)
    assert r.status_code == 201
    assert r.json()["new_lives"] == 4


async def test_partie_gagnee_fait_monter_de_niveau_sans_couter_de_vie(client, joueur, jeu_active):
    gid = jeu_active["id"]
    r = await client.post(PARTIES, json=partie(gid, level=1, score_gained=100),
                          headers=joueur.headers)
    assert r.status_code == 201
    assert (r.json()["new_current_level"], r.json()["new_lives"]) == (2, 5)

    # Rejouer un niveau deja franchi ne fait pas regresser ni sauter
    # de niveau ; le score, lui, s'additionne.
    r = await client.post(PARTIES, json=partie(gid, level=1, score_gained=50),
                          headers=joueur.headers)
    assert r.json()["new_current_level"] == 2
    assert r.json()["new_total_score"] == 150


async def test_les_vies_ne_descendent_jamais_sous_zero(client, joueur, jeu_active):
    gid = jeu_active["id"]
    for attendu in (4, 3, 2, 1, 0, 0):
        r = await client.post(PARTIES, json=partie(gid, passed=False), headers=joueur.headers)
        assert r.status_code == 201
        assert r.json()["new_lives"] == attendu


async def test_une_vie_perdue_ne_revient_pas_a_la_lecture_suivante(client, session, joueur,
                                                                    jeu_active):
    gid = jeu_active["id"]
    # Le cas le plus courant : le joueur a active son jeu hier, il a
    # ses 5 vies, il perd une partie aujourd'hui.
    await reculer_recharge(session, joueur.id, gid, minutes=24 * 60)
    r = await client.post(PARTIES, json=partie(gid, passed=False), headers=joueur.headers)
    assert r.json()["new_lives"] == 4

    ug = (await client.get(f"{MES_JEUX}/{gid}", headers=joueur.headers)).json()
    # Attendu : 4 vies, la prochaine dans ~30 minutes.
    assert ug["lives"] == 4


async def test_partie_sur_un_jeu_non_active_403(client, admin, joueur, jeu):
    r = await client.post(PARTIES, json=partie(jeu["id"]), headers=joueur.headers)
    assert r.status_code == 403
    # Inexistant : meme refus, la route ne revele rien du catalogue.
    r = await client.post(PARTIES, json=partie(str(uuid.uuid4())), headers=joueur.headers)
    assert r.status_code == 403


async def test_on_ne_joue_pas_sur_le_jeu_active_par_un_autre(client, joueur, jeu_active):
    autre = await inscrire(client)
    r = await client.post(PARTIES, json=partie(jeu_active["id"], passed=False),
                          headers=autre.headers)
    assert r.status_code == 403
    # Les vies du proprietaire sont intactes.
    ug = (await client.get(f"{MES_JEUX}/{jeu_active['id']}", headers=joueur.headers)).json()
    assert ug["lives"] == 5


@pytest.mark.parametrize("modif", [
    {"level": 0}, {"level": 101}, {"stars_earned": 4}, {"stars_earned": -1},
    {"score_gained": -5}, {"duration_seconds": -1}, {"passed": None},
])
async def test_partie_aux_valeurs_hors_bornes_422(client, joueur, jeu_active, modif):
    r = await client.post(PARTIES, json=partie(jeu_active["id"], **modif),
                          headers=joueur.headers)
    assert r.status_code == 422


async def test_partie_aux_compteurs_incoherents_422(client, joueur, jeu_active):
    corps = partie(jeu_active["id"], correct_answers=5, wrong_answers=5, questions_total=6)
    r = await client.post(PARTIES, json=corps, headers=joueur.headers)
    assert r.status_code == 422


async def test_historique_personnel_filtrable_et_pagine(client, admin, joueur, jeu_active):
    gid = jeu_active["id"]
    second = await creer_jeu(client, admin, "Second jeu")
    await activer(client, admin, joueur, second["id"], code="CODE-0002")
    for score in (10, 20, 30):
        await client.post(PARTIES, json=partie(gid, score_gained=score), headers=joueur.headers)
    await client.post(PARTIES, json=partie(second["id"]), headers=joueur.headers)

    # Un autre joueur, avec ses propres parties, ne voit que les siennes.
    autre = await inscrire(client)
    await activer(client, admin, autre, gid, code="CODE-0003", device="appareil-2")
    await client.post(PARTIES, json=partie(gid), headers=autre.headers)

    r = await client.get(PARTIES, headers=joueur.headers)
    assert r.status_code == 200
    assert r.json()["total"] == 4
    assert all(s["user_id"] == joueur.id for s in r.json()["items"])

    r = await client.get(PARTIES, params={"game_id": gid, "limit": 2}, headers=joueur.headers)
    corps = r.json()
    assert corps["total"] == 3
    assert len(corps["items"]) == 2
    assert all(s["game_id"] == gid for s in corps["items"])

    r = await client.get(PARTIES, headers=autre.headers)
    assert r.json()["total"] == 1


@pytest.mark.parametrize("params", [{"limit": 0}, {"limit": 101}, {"offset": -1}])
async def test_historique_bornes_de_pagination_400(client, joueur, params):
    r = await client.get(PARTIES, params=params, headers=joueur.headers)
    assert r.status_code == 400


# =============================================================
# stars : portefeuille, regeneration, echange contre une vie
# =============================================================
async def test_portefeuille_initial(client, joueur):
    r = await client.get(ETOILES, headers=joueur.headers)
    assert r.status_code == 200
    corps = r.json()
    assert (corps["stars"], corps["stars_max"]) == (10, 50)
    # Une etoile toutes les 5 minutes, le compte vient d'etre cree.
    assert 290 <= corps["seconds_to_next_star"] <= 300


async def test_regeneration_une_etoile_par_cinq_minutes_et_persiste(client, session, joueur):
    await session.execute(
        text("UPDATE users SET stars = 0, "
             "stars_last_regen = now() - make_interval(mins => 12) WHERE id = :u"),
        {"u": UUID(joueur.id)},
    )
    await session.commit()

    corps = (await client.get(ETOILES, headers=joueur.headers)).json()
    assert corps["stars"] == 2
    assert 170 <= corps["seconds_to_next_star"] <= 180
    en_base = await session.scalar(text("SELECT stars FROM users WHERE id = :u"),
                                   {"u": UUID(joueur.id)})
    assert en_base == 2


async def test_echange_sans_jeu_designe(client, joueur):
    r = await client.post(ECHANGE, json={}, headers=joueur.headers)
    assert r.status_code == 200
    assert r.json()["success"] is False
    assert r.json()["reason"] == "no_game_selected"


async def test_echange_sur_un_jeu_non_active(client, joueur, jeu):
    r = await client.post(ECHANGE, json={"game_id": jeu["id"]}, headers=joueur.headers)
    assert r.json()["reason"] == "game_not_activated"
    # Rien n'a ete debite.
    assert r.json()["stars_after"] == 10


async def test_echange_refuse_quand_les_vies_sont_pleines(client, joueur, jeu_active):
    r = await client.post(ECHANGE, json={"game_id": jeu_active["id"]}, headers=joueur.headers)
    corps = r.json()
    assert corps["success"] is False
    assert corps["reason"] == "lives_already_max"
    # Payer 10 etoiles pour une vie qui ne tiendrait pas serait une
    # perte seche pour le joueur.
    assert corps["stars_after"] == 10


async def test_echange_reussi_debite_dix_etoiles_et_rend_une_vie(client, session, joueur,
                                                                  jeu_active):
    gid = jeu_active["id"]
    await client.post(PARTIES, json=partie(gid, passed=False), headers=joueur.headers)

    r = await client.post(ECHANGE, json={"game_id": gid}, headers=joueur.headers)
    corps = r.json()
    assert corps["success"] is True
    assert corps["stars_after"] == 0
    assert (corps["lives_after"], corps["max_lives_after"]) == (5, 5)
    assert await vies_en_base(session, joueur.id, gid) == 5

    # Une seconde defaite, mais plus assez d'etoiles.
    await client.post(PARTIES, json=partie(gid, passed=False), headers=joueur.headers)
    r = await client.post(ECHANGE, json={"game_id": gid}, headers=joueur.headers)
    assert r.json()["success"] is False
    assert r.json()["reason"] == "not_enough_stars"
    assert await vies_en_base(session, joueur.id, gid) == 4


async def test_echange_vise_le_jeu_selectionne_du_profil_par_defaut(client, joueur, jeu_active):
    gid = jeu_active["id"]
    await client.post(PARTIES, json=partie(gid, passed=False), headers=joueur.headers)
    r = await client.patch("/api/me/profile", json={"selected_game_id": gid},
                           headers=joueur.headers)
    assert r.status_code == 200

    r = await client.post(ECHANGE, json={}, headers=joueur.headers)
    assert r.json()["success"] is True
    assert r.json()["lives_after"] == 5


async def test_echange_applique_d_abord_la_recharge_due(client, session, joueur, jeu_active):
    gid = jeu_active["id"]
    await client.post(PARTIES, json=partie(gid, passed=False), headers=joueur.headers)
    # Une heure plus tard, la vie est revenue toute seule.
    await reculer_recharge(session, joueur.id, gid, minutes=60)
    corps = (await client.post(ECHANGE, json={"game_id": gid}, headers=joueur.headers)).json()
    # Payer pour elle serait une perte seche.
    assert corps["reason"] == "lives_already_max"
    assert corps["stars_after"] == 10
    assert await vies_en_base(session, joueur.id, gid) == 5


async def test_defaite_decomptee_apres_la_recharge_due(client, session, joueur, jeu_active):
    gid = jeu_active["id"]
    for _ in range(5):
        await client.post(PARTIES, json=partie(gid, passed=False), headers=joueur.headers)
    # 0 vie, puis deux jours d'absence : le compteur est de nouveau plein.
    await reculer_recharge(session, joueur.id, gid, minutes=2 * 24 * 60)
    r = await client.post(PARTIES, json=partie(gid, passed=False), headers=joueur.headers)
    assert r.json()["new_lives"] == 4
    ug = (await client.get(f"{MES_JEUX}/{gid}", headers=joueur.headers)).json()
    assert ug["lives"] == 4


async def test_les_etoiles_depensees_ne_reviennent_pas_aussitot(client, session, joueur,
                                                                jeu_active):
    gid = jeu_active["id"]
    await client.post(PARTIES, json=partie(gid, passed=False), headers=joueur.headers)
    # Portefeuille plein depuis dix jours : l'horloge n'a pas bouge.
    await session.execute(
        text("UPDATE users SET stars = stars_max, "
             "stars_last_regen = now() - interval '10 days' WHERE id = :u"),
        {"u": UUID(joueur.id)})
    await session.commit()
    corps = (await client.post(ECHANGE, json={"game_id": gid}, headers=joueur.headers)).json()
    assert corps["success"] is True
    solde = (await client.get("/api/me/stars", headers=joueur.headers)).json()
    assert solde["stars"] == corps["stars_after"] == solde["stars_max"] - 10
