# =============================================================
# FICHIER : tests/test_auth.py
# ROLE    : Inscription, connexion, jetons, confirmation, reset
# =============================================================
#
# Les regles verrouillees ici sont celles dont depend tout le
# reste : le premier inscrit devient admin, les jetons ont deux
# formes differentes selon la route (imbriques au register, a plat
# au login/refresh), un refresh token ne vaut pas un access token.
# =============================================================

from uuid import UUID

from app.mail.models import EMAIL_PURPOSE_CONFIRM, EMAIL_PURPOSE_RESET
from app.mail.tokens import generate_email_token

from .conftest import inscrire


async def test_le_premier_inscrit_est_admin_les_suivants_non(client):
    premier = await inscrire(client)
    second = await inscrire(client)
    assert premier.is_admin is True
    assert second.is_admin is False


async def test_email_deja_utilise_409(client):
    await inscrire(client, "double@tests.mixalgo.com")
    r = await client.post("/api/auth/register",
                          json={"email": "double@tests.mixalgo.com", "password": "autre-motdepasse"})
    assert r.status_code == 409


async def test_inscription_mot_de_passe_trop_court_422(client):
    r = await client.post("/api/auth/register",
                          json={"email": "court@tests.mixalgo.com", "password": "court"})
    assert r.status_code == 422


async def test_login_renvoie_les_jetons_a_plat(client, admin):
    r = await client.post("/api/auth/login",
                          json={"email": admin.email, "password": admin.password})
    assert r.status_code == 200
    corps = r.json()
    # Forme A PLAT, contrairement au register : les clients s'y fient.
    assert "access_token" in corps and "refresh_token" in corps
    assert "tokens" not in corps


async def test_login_mauvais_mot_de_passe_401(client, admin):
    r = await client.post("/api/auth/login",
                          json={"email": admin.email, "password": "pas-le-bon-mot"})
    assert r.status_code == 401


async def test_login_compte_inconnu_401(client):
    r = await client.post("/api/auth/login",
                          json={"email": "personne@tests.mixalgo.com", "password": "peu-importe"})
    assert r.status_code == 401


async def test_me_avec_et_sans_jeton(client, joueur):
    r = await client.get("/api/auth/me", headers=joueur.headers)
    assert r.status_code == 200
    assert r.json()["email"] == joueur.email
    assert (await client.get("/api/auth/me")).status_code == 401
    r = await client.get("/api/auth/me", headers={"Authorization": "Bearer nimporte-quoi"})
    assert r.status_code == 401


async def test_refresh_donne_un_nouvel_access_token(client, joueur):
    r = await client.post("/api/auth/refresh", json={"refresh_token": joueur.refresh_token})
    assert r.status_code == 200
    nouveau = r.json()["access_token"]
    r = await client.get("/api/auth/me", headers={"Authorization": f"Bearer {nouveau}"})
    assert r.status_code == 200


async def test_un_access_token_ne_sert_pas_de_refresh_token(client, joueur):
    r = await client.post("/api/auth/refresh", json={"refresh_token": joueur.access_token})
    assert r.status_code == 401


async def test_compte_desactive_ne_peut_plus_se_connecter(client, admin, joueur):
    r = await client.patch(f"/api/admin/users/{joueur.id}", json={"is_active": False},
                           headers=admin.headers)
    assert r.status_code == 200, r.text
    r = await client.post("/api/auth/login",
                          json={"email": joueur.email, "password": joueur.password})
    assert r.status_code == 403


async def test_confirmation_email_consomme_le_jeton_une_seule_fois(client, session, joueur):
    jeton = await generate_email_token(session, UUID(joueur.id), EMAIL_PURPOSE_CONFIRM)
    await session.commit()

    r = await client.post("/api/auth/confirm-email", json={"token": jeton})
    assert r.status_code == 200
    me = (await client.get("/api/auth/me", headers=joueur.headers)).json()
    assert me["email_confirmed_at"] is not None

    # Un jeton consomme ne resert pas.
    r = await client.post("/api/auth/confirm-email", json={"token": jeton})
    assert r.status_code == 400


async def test_confirmation_jeton_inconnu_400(client):
    r = await client.post("/api/auth/confirm-email", json={"token": "x" * 40})
    assert r.status_code == 400


async def test_reinitialisation_du_mot_de_passe(client, session, joueur):
    jeton = await generate_email_token(session, UUID(joueur.id), EMAIL_PURPOSE_RESET)
    await session.commit()

    r = await client.post("/api/auth/reset-password",
                          json={"token": jeton, "new_password": "nouveau-motdepasse"})
    assert r.status_code == 200

    ancien = await client.post("/api/auth/login",
                               json={"email": joueur.email, "password": joueur.password})
    assert ancien.status_code == 401
    nouveau = await client.post("/api/auth/login",
                                json={"email": joueur.email, "password": "nouveau-motdepasse"})
    assert nouveau.status_code == 200


async def test_un_jeton_de_confirmation_ne_reinitialise_pas_le_mot_de_passe(client, session, joueur):
    jeton = await generate_email_token(session, UUID(joueur.id), EMAIL_PURPOSE_CONFIRM)
    await session.commit()
    r = await client.post("/api/auth/reset-password",
                          json={"token": jeton, "new_password": "nouveau-motdepasse"})
    assert r.status_code == 400


async def test_mot_de_passe_oublie_ne_revele_pas_si_le_compte_existe(client, joueur):
    # Meme reponse pour un compte existant et inexistant : sinon la
    # route servirait a tester quelles adresses sont inscrites.
    existant = await client.post("/api/auth/forgot-password", json={"email": joueur.email})
    inconnu = await client.post("/api/auth/forgot-password", json={"email": "x@tests.mixalgo.com"})
    assert existant.status_code == inconnu.status_code == 200
    assert existant.json() == inconnu.json()
