# =============================================================
# FICHIER : tests/test_compte_suppression.py
# ROLE    : Suppression de compte et desabonnement des courriels
# =============================================================
#
# Deux exigences de publication sur Google Play et de respect des
# joueurs :
#   - supprimer son compte, depuis l'app (POST /api/auth/delete-account)
#     ET sans l'app (page /supprimer-mon-compte) ;
#   - arreter les courriels de notification (page /desabonnement).
# =============================================================

import uuid

from sqlalchemy import select

from app.auth.models import User
from app.codes.models import ActivationCode
from app.mail.desabonnement import signature, url_desabonnement
from app.mail.models import EmailPreferences
from app.user_games.models import UserGame

from .conftest import inscrire

SUPPRIMER = "/api/auth/delete-account"


async def _jeu_active(client, admin, joueur, jeu) -> None:
    r = await client.post("/api/admin/codes", headers=admin.headers, json={
        "code": "TRIO-0001", "game_id": jeu["id"], "max_device_changes": 3})
    assert r.status_code == 201, r.text
    r = await client.post("/api/codes/activate", headers=joueur.headers,
                          json={"code": "TRIO-0001", "device_id": "android-1"})
    assert r.json()["success"] is True


# -------------------------------------------------------------
# Depuis l'application
# -------------------------------------------------------------
async def test_suppression_efface_le_compte_et_libere_le_code(client, session, admin, joueur, jeu):
    await _jeu_active(client, admin, joueur, jeu)

    r = await client.post(SUPPRIMER, headers=joueur.headers, json={"password": joueur.password})
    assert r.status_code == 200, r.text

    assert await session.get(User, uuid.UUID(joueur.id)) is None
    assert (await session.scalars(select(UserGame))).all() == []
    code = await session.get(ActivationCode, "TRIO-0001")
    # Le code redevient vierge : l'acheteur peut le reutiliser.
    assert code.assigned_to is None and code.device_id is None
    assert code.device_changes_count == 0 and code.is_blocked is False

    # Le compte n'existe plus : ni connexion, ni jeton encore valable.
    r = await client.post("/api/auth/login", json={"email": joueur.email, "password": joueur.password})
    assert r.status_code == 401
    assert (await client.get("/api/auth/me", headers=joueur.headers)).status_code == 401

    # Un nouveau compte peut reprendre le code.
    nouveau = await inscrire(client)
    r = await client.post("/api/codes/activate", headers=nouveau.headers,
                          json={"code": "TRIO-0001", "device_id": "android-2"})
    assert r.json()["success"] is True


async def test_suppression_redemande_le_mot_de_passe(client, session, joueur):
    r = await client.post(SUPPRIMER, headers=joueur.headers, json={"password": "pas-le-bon"})
    assert r.status_code == 401
    assert await session.get(User, uuid.UUID(joueur.id)) is not None


async def test_suppression_exige_une_connexion(client):
    assert (await client.post(SUPPRIMER, json={"password": "x"})).status_code == 401


async def test_le_dernier_admin_ne_peut_pas_se_supprimer(client, session, admin):
    r = await client.post(SUPPRIMER, headers=admin.headers, json={"password": admin.password})
    assert r.status_code == 409
    assert await session.get(User, uuid.UUID(admin.id)) is not None


# -------------------------------------------------------------
# Sans l'application : la page web
# -------------------------------------------------------------
async def test_page_de_suppression_affiche_le_formulaire(client):
    r = await client.get("/supprimer-mon-compte")
    assert r.status_code == 200
    assert r.headers["cache-control"] == "no-store"
    assert 'action="/supprimer-mon-compte"' in r.text
    # Formulaire avec mot de passe : interdit d'affichage dans un cadre.
    assert r.headers["x-frame-options"] == "DENY"
    assert "frame-ancestors 'none'" in r.headers["content-security-policy"]


async def test_page_de_suppression_efface_le_compte(client, session, joueur):
    r = await client.post("/supprimer-mon-compte", data={
        "email": joueur.email, "password": joueur.password, "confirmation": "oui"})
    assert r.status_code == 200
    assert "a été supprimé" in r.text
    assert await session.get(User, uuid.UUID(joueur.id)) is None


async def test_page_de_suppression_refuse_sans_la_case(client, session, joueur):
    r = await client.post("/supprimer-mon-compte", data={
        "email": joueur.email, "password": joueur.password})
    assert r.status_code == 400
    assert await session.get(User, uuid.UUID(joueur.id)) is not None


async def test_page_de_suppression_meme_reponse_compte_inconnu_ou_mauvais_mot(client, joueur):
    # Ne pas reveler quelles adresses sont inscrites.
    inconnu = await client.post("/supprimer-mon-compte", data={
        "email": "personne@tests.mixalgo.com", "password": "x", "confirmation": "oui"})
    mauvais = await client.post("/supprimer-mon-compte", data={
        "email": joueur.email, "password": "pas-le-bon", "confirmation": "oui"})
    assert inconnu.status_code == mauvais.status_code == 401
    assert "Adresse ou mot de passe incorrect" in inconnu.text
    assert "Adresse ou mot de passe incorrect" in mauvais.text


async def test_page_de_suppression_echappe_l_adresse_resaisie(client):
    r = await client.post("/supprimer-mon-compte", data={
        "email": '"><script>alert(1)</script>', "password": "x", "confirmation": "oui"})
    assert "<script>alert(1)</script>" not in r.text


# -------------------------------------------------------------
# Desabonnement
# -------------------------------------------------------------
async def _prefs(session, joueur) -> EmailPreferences:
    session.expire_all()
    return await session.scalar(
        select(EmailPreferences).where(EmailPreferences.user_id == uuid.UUID(joueur.id)))


async def test_desabonnement_get_n_ecrit_rien_post_desabonne(client, session, joueur):
    s = signature(joueur.id)
    r = await client.get("/desabonnement", params={"u": joueur.id, "s": s})
    assert r.status_code == 200
    # Un antivirus qui « visite » le lien ne desabonne personne.
    assert (await _prefs(session, joueur)).session_summary is True

    r = await client.post("/desabonnement", data={"u": joueur.id, "s": s})
    assert r.status_code == 200
    p = await _prefs(session, joueur)
    assert (p.session_summary, p.new_game, p.marketing) == (False, False, False)


async def test_desabonnement_signature_d_un_autre_compte_refusee(client, session, admin, joueur):
    # La signature de l'admin ne permet pas de desabonner le joueur.
    r = await client.post("/desabonnement", data={"u": joueur.id, "s": signature(admin.id)})
    assert r.status_code == 400
    assert (await _prefs(session, joueur)).session_summary is True


async def test_url_de_desabonnement_bien_formee(joueur):
    url = url_desabonnement(joueur.id)
    assert f"/desabonnement?u={joueur.id}&s=" in url


# -------------------------------------------------------------
# Reinitialisation : le bouton « sur ordinateur »
# -------------------------------------------------------------
async def test_page_de_reinitialisation_propose_le_navigateur(client):
    jeton = "a" * 40
    r = await client.get("/reset-password", params={"token": jeton})
    assert f"/jouer/reset-password?token={jeton}" in r.text
