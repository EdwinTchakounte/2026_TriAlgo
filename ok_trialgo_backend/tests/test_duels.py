# =============================================================
# FICHIER : tests/test_duels.py
# ROLE    : Duels en reseau : salles, chrono, points, confidentialite
# =============================================================
#
# Le temps n'est pas simule : comme ailleurs dans la suite, on recule
# en base l'horodatage de la phase, puis on lit par HTTP.
# =============================================================

import asyncio
from uuid import UUID

import pytest
from sqlalchemy import text

from app.duels import service

from .conftest import creer_carte, creer_jeu, inscrire
from .test_progression import activer

DUELS = "/api/duels"


@pytest.fixture
async def duel(client, admin, jeu, cartes, joueur):
    """Salle ouverte par `joueur` (qui possede le jeu), plus un invite."""
    await activer(client, admin, joueur, jeu["id"])
    invite = await inscrire(client)
    r = await client.post(DUELS, headers=joueur.headers, json={
        "game_id": jeu["id"], "name": "Awa", "difficulty": "facile"})
    assert r.status_code == 201, r.text
    code = r.json()["code"]
    r = await client.post(f"{DUELS}/{code}/join", headers=invite.headers, json={"name": "Ben"})
    assert r.status_code == 200, r.text
    return code, joueur, invite


def questions(cartes, n=3):
    # A + B = ?  avec C juste, D et E en pieges.
    c = {k: v["id"] for k, v in cartes.items()}
    return [{"trio": [c["A"], c["B"], c["C"]], "roles": [0, 1, 2], "masked": 2,
             "choices": [c["D"], c["C"], c["E"]], "valid": [c["C"]], "distance": 1}
            for _ in range(n)]


async def lancer(client, code, hote, cartes, n=3, seconds=20):
    return await client.post(f"{DUELS}/{code}/start", headers=hote.headers,
                             json={"seconds": seconds, "questions": questions(cartes, n)})


async def reculer(session, secondes: float):
    """Fait comme si `secondes` venaient de s'ecouler."""
    await session.execute(text(
        "UPDATE duel_rooms SET phase_at = phase_at - make_interval(secs => :s)"),
        {"s": secondes})
    await session.commit()


async def etat(client, code, qui):
    r = await client.get(f"{DUELS}/{code}", headers=qui.headers)
    assert r.status_code == 200, r.text
    return r.json()


async def repondre(client, code, qui, carte, question=0, round=1):
    return await client.post(f"{DUELS}/{code}/answer", headers=qui.headers, json={
        "round": round, "question": question, "card_id": carte["id"]})


def joueur_de(e, nom):
    return next(j for j in e["players"] if j["name"] == nom)


# ---------------------------------------------------------------
# Salle
# ---------------------------------------------------------------
async def test_creer_exige_de_posseder_le_jeu(client, joueur, jeu):
    r = await client.post(DUELS, headers=joueur.headers,
                          json={"game_id": jeu["id"], "name": "X"})
    assert r.status_code == 403


async def test_sans_compte_rien_n_est_accessible(client):
    assert (await client.get(f"{DUELS}/ABCD")).status_code == 401
    assert (await client.post(f"{DUELS}/ABCD/join", json={"name": "X"})).status_code == 401


async def test_un_invite_sans_boite_rejoint_et_voit_la_salle(client, duel):
    code, _, invite = duel
    e = await etat(client, code.lower(), invite)  # casse indifferente
    assert e["phase"] == "lobby"
    assert [j["name"] for j in e["players"]] == ["Awa", "Ben"]
    assert joueur_de(e, "Ben")["is_me"] and joueur_de(e, "Awa")["is_host"]


async def test_les_autres_joueurs_ne_livrent_ni_compte_ni_adresse(client, duel):
    code, hote, invite = duel
    brut = (await client.get(f"{DUELS}/{code}", headers=invite.headers)).text
    assert hote.email not in brut and hote.id not in brut


async def test_trois_joueurs_maximum_meme_s_ils_arrivent_ensemble(client, duel):
    code, _, _ = duel
    nouveaux = [await inscrire(client) for _ in range(3)]
    reps = await asyncio.gather(*(
        client.post(f"{DUELS}/{code}/join", headers=n.headers, json={"name": "N"})
        for n in nouveaux))
    assert sorted(r.status_code for r in reps) == [200, 409, 409]


async def test_un_etranger_ne_voit_pas_la_salle(client, duel):
    code, *_ = duel
    autre = await inscrire(client)
    assert (await client.get(f"{DUELS}/{code}", headers=autre.headers)).status_code == 403
    assert (await client.get(f"{DUELS}/ZZZZ", headers=autre.headers)).status_code == 404


async def test_le_depart_du_createur_ferme_la_salle(client, duel):
    code, hote, invite = duel
    assert (await client.post(f"{DUELS}/{code}/leave", headers=hote.headers)).status_code == 204
    assert (await client.get(f"{DUELS}/{code}", headers=invite.headers)).status_code == 404


async def test_le_depart_d_un_invite_libere_sa_place(client, duel):
    code, hote, invite = duel
    await client.post(f"{DUELS}/{code}/leave", headers=invite.headers)
    assert len((await etat(client, code, hote))["players"]) == 1
    for nom in ("C1", "C2"):
        n = await inscrire(client)
        r = await client.post(f"{DUELS}/{code}/join", headers=n.headers, json={"name": nom})
        assert r.status_code == 200, r.text
    assert [j["seat"] for j in r.json()["players"]] == [1, 2, 3]


# ---------------------------------------------------------------
# Depart
# ---------------------------------------------------------------
async def test_seul_le_createur_lance_et_pas_tout_seul(client, duel, cartes):
    code, hote, invite = duel
    assert (await lancer(client, code, invite, cartes)).status_code == 403
    await client.post(f"{DUELS}/{code}/leave", headers=invite.headers)
    assert (await lancer(client, code, hote, cartes)).status_code == 409


async def test_compte_a_rebours_precharge_sans_reveler(client, duel, cartes):
    code, hote, _ = duel
    e = (await lancer(client, code, hote, cartes)).json()
    assert e["phase"] == "countdown" and 0 < e["remaining_ms"] <= 5000
    assert e["question"] is None and len(e["preload"]) == 5
    assert (await lancer(client, code, hote, cartes)).status_code == 409


async def test_une_carte_d_un_autre_jeu_est_refusee(client, admin, duel, cartes):
    code, hote, _ = duel
    autre = await creer_jeu(client, admin, "Autre")
    intruse = await creer_carte(client, admin, autre["id"], "Z")
    assert (await lancer(client, code, hote, {**cartes, "D": intruse})).status_code == 400


async def test_une_question_incoherente_est_refusee(client, duel, cartes):
    code, hote, _ = duel
    for abime in (
        lambda q: q.update(valid=[cartes["D"]["id"]]),              # faux corrige
        lambda q: q.update(choices=[cartes["A"]["id"], *q["choices"]]),  # visible
        lambda q: q.update(trio=[q["trio"][0]] * 3),
    ):
        qs = questions(cartes)
        abime(qs[0])
        r = await client.post(f"{DUELS}/{code}/start", headers=hote.headers,
                              json={"seconds": 20, "questions": qs})
        assert r.status_code == 422


# ---------------------------------------------------------------
# Partie
# ---------------------------------------------------------------
async def test_la_bonne_reponse_reste_cachee_jusqu_a_la_revelation(
        client, session, duel, cartes):
    code, hote, invite = duel
    await lancer(client, code, hote, cartes)
    await reculer(session, 5.1)
    e = await etat(client, code, invite)
    assert e["phase"] == "question"
    assert e["question"]["trio"][2] is None and e["question"]["valid"] is None

    e = (await repondre(client, code, invite, cartes["D"])).json()
    assert e["phase"] == "question", "l'autre n'a pas encore repondu"
    assert e["question"]["valid"] is None and joueur_de(e, "Ben")["was_correct"] is None
    vu = await etat(client, code, hote)
    assert joueur_de(vu, "Ben")["answered"] and vu["question"]["my_choice"] is None

    e = (await repondre(client, code, hote, cartes["C"])).json()
    assert e["phase"] == "reveal", "tous ont repondu : on n'attend pas le chrono"
    assert e["question"]["valid"] == [cartes["C"]["id"]]
    assert e["question"]["trio"][2]["label"] == "C"
    assert e["preload"], "les images de la question suivante se chargent d'avance"
    assert joueur_de(e, "Awa")["gained"] >= 190 and joueur_de(e, "Ben")["gained"] == 0


async def test_rapide_vaut_plus_que_lent(client, session, duel, cartes):
    code, hote, invite = duel
    await lancer(client, code, hote, cartes, seconds=20)
    await reculer(session, 5.1)
    await repondre(client, code, hote, cartes["C"])
    await reculer(session, 10)
    avant = await etat(client, code, invite)
    assert joueur_de(avant, "Awa")["answered"]
    assert joueur_de(avant, "Awa")["score"] == joueur_de(avant, "Awa")["correct"] == 0, (
        "un score qui monte avant la revelation trahit la bonne reponse")
    e = (await repondre(client, code, invite, cartes["C"])).json()
    awa, ben = joueur_de(e, "Awa")["score"], joueur_de(e, "Ben")["score"]
    assert 190 <= awa <= 200 and 140 <= ben <= 152


async def test_la_premiere_reponse_compte_meme_en_rafale(client, session, duel, cartes):
    code, hote, invite = duel
    await lancer(client, code, hote, cartes)
    await reculer(session, 5.1)
    await repondre(client, code, hote, cartes["D"])
    e = (await repondre(client, code, hote, cartes["C"])).json()
    assert e["question"]["my_choice"] == cartes["D"]["id"]
    assert joueur_de(e, "Awa")["score"] == 0
    reps = await asyncio.gather(*(repondre(client, code, invite, cartes["C"]) for _ in range(5)))
    assert all(r.status_code == 200 for r in reps)
    assert joueur_de(await etat(client, code, hote), "Ben")["score"] <= 200


async def test_reponses_simultanees_ne_bloquent_pas(client, session, duel, cartes):
    code, hote, invite = duel
    await lancer(client, code, hote, cartes)
    await reculer(session, 5.1)
    await asyncio.gather(repondre(client, code, hote, cartes["C"]),
                         repondre(client, code, invite, cartes["C"]))
    assert (await etat(client, code, hote))["phase"] == "reveal"


async def test_sonder_et_repondre_en_meme_temps(client, session, duel, cartes):
    # L'app demande l'etat chaque seconde : tot ou tard la demande part a
    # l'instant ou le joueur repond. Les deux s'interbloquaient (500).
    code, hote, invite = duel
    await lancer(client, code, hote, cartes, n=12)
    await reculer(session, 5.1)
    for q in range(12):
        # Presence "ancienne" : chaque sondage l'ecrit.
        await session.execute(text(
            "UPDATE duel_players SET last_seen = last_seen - interval '3 s'"))
        await session.commit()
        reps = await asyncio.gather(*(
            appel for j in (hote, invite) for appel in (
                client.get(f"{DUELS}/{code}", headers=j.headers),
                repondre(client, code, j, cartes["C"], question=q),
                client.get(f"{DUELS}/{code}", headers=j.headers))))
        assert [r.status_code for r in reps] == [200] * 6, f"question {q + 1}"
        for r in reps:
            e = r.json()
            for j in e["players"]:
                assert 100 * j["correct"] <= j["score"] <= 200 * j["correct"]
                if e["phase"] == "reveal":
                    assert j["correct"] == q + 1 and j["gained"] >= 100
        await reculer(session, 5.1)
    assert joueur_de(await etat(client, code, hote), "Awa")["correct"] == 12


async def test_reponse_avant_le_depart_ou_hors_des_choix(client, session, duel, cartes):
    code, hote, _ = duel
    await lancer(client, code, hote, cartes)
    e = (await repondre(client, code, hote, cartes["C"])).json()
    assert e["phase"] == "countdown" and joueur_de(e, "Awa")["score"] == 0
    await reculer(session, 5.1)
    assert (await repondre(client, code, hote, cartes["A"])).status_code == 400


async def test_le_temps_ecoule_fait_avancer_sans_personne(client, session, duel, cartes):
    code, hote, _ = duel
    await lancer(client, code, hote, cartes, seconds=20)
    await reculer(session, 5.1 + 20.9)
    e = await etat(client, code, hote)
    assert e["phase"] == "reveal" and joueur_de(e, "Awa")["gained"] == 0
    # Puis question 2, et une reponse en retard a la question 1 est sans effet.
    await reculer(session, 5)
    e = (await repondre(client, code, hote, cartes["C"], question=0)).json()
    assert e["question"]["number"] == 2 and joueur_de(e, "Awa")["score"] == 0


async def test_une_longue_absence_rattrape_jusqu_a_la_fin(client, session, duel, cartes):
    code, hote, _ = duel
    await lancer(client, code, hote, cartes)
    await reculer(session, 600)
    assert (await etat(client, code, hote))["phase"] == "finished"


async def test_un_joueur_absent_ne_bloque_pas_et_peut_revenir(client, session, duel, cartes):
    code, hote, invite = duel
    await lancer(client, code, hote, cartes)
    await reculer(session, 5.1)
    await session.execute(text(
        "UPDATE duel_players SET last_seen = now() - interval '1 minute' WHERE user_id = :u"),
        {"u": UUID(invite.id)})
    await session.commit()
    e = (await repondre(client, code, hote, cartes["C"])).json()
    assert e["phase"] == "reveal" and not joueur_de(e, "Ben")["online"]
    r = await client.post(f"{DUELS}/{code}/join", headers=invite.headers, json={"name": "Ben"})
    assert r.status_code == 200 and joueur_de(r.json(), "Ben")["online"]


async def test_on_n_entre_pas_en_cours_de_partie(client, duel, cartes):
    code, hote, _ = duel
    await lancer(client, code, hote, cartes)
    n = await inscrire(client)
    r = await client.post(f"{DUELS}/{code}/join", headers=n.headers, json={"name": "N"})
    assert r.status_code == 409


async def test_partie_complete_puis_revanche_a_zero(client, session, duel, cartes):
    code, hote, invite = duel
    await lancer(client, code, hote, cartes, n=3)
    await reculer(session, 5.1)
    for i in range(3):
        await repondre(client, code, hote, cartes["C"], question=i)
        e = (await repondre(client, code, invite, cartes["D"], question=i)).json()
        assert e["phase"] == "reveal" and e["question"]["number"] == i + 1
        await reculer(session, 5)
    e = await etat(client, code, invite)
    assert e["phase"] == "finished" and e["question"] is None
    assert joueur_de(e, "Awa")["correct"] == 3 and joueur_de(e, "Ben")["score"] == 0

    e = (await lancer(client, code, hote, cartes)).json()
    assert e["round"] == 2 and all(j["score"] == 0 for j in e["players"])
    await reculer(session, 5.1)
    # Une reponse attardee de la premiere manche ne compte pas.
    e = (await repondre(client, code, invite, cartes["C"], round=1)).json()
    assert not joueur_de(e, "Ben")["answered"]


async def test_le_duel_ne_touche_ni_vies_ni_niveau(client, session, duel, jeu, cartes):
    code, hote, _ = duel
    url = f"/api/me/games/{jeu['id']}"
    avant = (await client.get(url, headers=hote.headers)).json()
    await lancer(client, code, hote, cartes)
    await reculer(session, 600)
    await etat(client, code, hote)
    apres = (await client.get(url, headers=hote.headers)).json()
    for champ in ("lives", "current_level", "total_score"):
        assert avant[champ] == apres[champ]


async def test_purge_des_salles_abandonnees_et_suppression_de_compte(
        client, session, duel):
    code, hote, invite = duel
    r = await client.post("/api/auth/delete-account", headers=invite.headers,
                          json={"password": invite.password})
    assert r.status_code < 300, r.text
    assert len((await etat(client, code, hote))["players"]) == 1
    assert await service.purger_salles_inactives(session) == 0
    await session.execute(text("UPDATE duel_rooms SET last_activity = now() - interval '4 hours'"))
    await session.commit()
    assert await service.purger_salles_inactives(session) == 1
