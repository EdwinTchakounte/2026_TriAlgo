# =============================================================
# FICHIER : tests/test_pages_liens.py
# ROLE    : Pages de rebond des courriels (app/links)
# =============================================================
#
# Deux pages HTML, servies HORS de /api, et deux comportements
# opposes qu'il ne faut jamais intervertir (CLAUDE.md, section 7) :
#
#   GET /reset-password  NE CONSOMME PAS le jeton. Un antivirus de
#                        messagerie qui suit le lien le brulerait
#                        avant que le joueur ne clique.
#   GET /confirm-email   CONSOMME le jeton : le clic est l'action.
#
# La premiere page recopie dans son HTML une valeur entierement
# controlee par l'URL (le jeton). C'est la definition d'un vecteur
# de XSS reflechi : on verifie donc que chaque endroit ou le jeton
# est reinjecte (attribut href, bloc <code>, bloc <script>) resiste
# a une valeur hostile.
# =============================================================

from uuid import UUID

import pytest
from sqlalchemy import text

from app.mail.models import EMAIL_PURPOSE_CONFIRM, EMAIL_PURPOSE_RESET
from app.mail.tokens import generate_email_token


async def jeton(session, compte, but: str) -> str:
    valeur = await generate_email_token(session, UUID(compte.id), but)
    await session.commit()
    return valeur


async def date_de_confirmation(session, compte):
    return await session.scalar(text("SELECT email_confirmed_at FROM users WHERE id = :u"),
                                {"u": UUID(compte.id)})


# =============================================================
# /reset-password
# =============================================================
async def test_page_de_reinitialisation_bascule_vers_l_application(client, session, joueur):
    valeur = await jeton(session, joueur, EMAIL_PURPOSE_RESET)
    r = await client.get("/reset-password", params={"token": valeur})
    assert r.status_code == 200
    assert r.headers["content-type"].startswith("text/html")
    # Une URL porteuse de jeton n'a rien a faire dans un cache partage.
    assert r.headers["cache-control"] == "no-store"
    assert f"trialgo://reset-password?token={valeur}" in r.text


async def test_la_page_de_reinitialisation_ne_consomme_pas_le_jeton(client, session, joueur):
    valeur = await jeton(session, joueur, EMAIL_PURPOSE_RESET)
    # Deux visites : l'aspirateur de liens, puis le vrai joueur.
    for _ in range(2):
        assert (await client.get("/reset-password", params={"token": valeur})).status_code == 200

    # Le jeton sert encore, depuis l'application.
    r = await client.post("/api/auth/reset-password",
                          json={"token": valeur, "new_password": "nouveau-motdepasse"})
    assert r.status_code == 200


@pytest.mark.parametrize("params", [{}, {"token": "court"}, {"token": "x" * 513}])
async def test_page_de_reinitialisation_jeton_absent_ou_hors_bornes_422(client, params):
    assert (await client.get("/reset-password", params=params)).status_code == 422


async def test_jeton_hostile_echappe_dans_l_attribut_et_le_texte(client):
    hostile = '"><img src=x onerror=alert(1)>'
    r = await client.get("/reset-password", params={"token": hostile})
    assert r.status_code == 200
    # Dans le href et dans le bloc <code>, la valeur est echappee.
    assert 'href="trialgo://reset-password?token=&quot;&gt;&lt;img' in r.text
    assert "<code>&quot;&gt;&lt;img src=x onerror=alert(1)&gt;</code>" in r.text


async def test_jeton_hostile_ne_sort_pas_du_bloc_script(client):
    charge = "</script><script>alert(1)</script>"
    r = await client.get("/reset-password", params={"token": charge})
    assert r.status_code == 200
    assert "<script>alert(1)</script>" not in r.text


# =============================================================
# /confirm-email
# =============================================================
async def test_la_page_de_confirmation_consomme_le_jeton(client, session, joueur):
    valeur = await jeton(session, joueur, EMAIL_PURPOSE_CONFIRM)
    r = await client.get("/confirm-email", params={"token": valeur})
    assert r.status_code == 200
    assert r.headers["content-type"].startswith("text/html")
    assert r.headers["cache-control"] == "no-store"
    assert "Adresse confirmee" in r.text
    assert await date_de_confirmation(session, joueur) is not None

    # Consomme : la seconde visite du MEME lien echoue.
    r = await client.get("/confirm-email", params={"token": valeur})
    assert r.status_code == 400
    assert "plus valable" in r.text


async def test_une_seconde_confirmation_ne_reecrit_pas_la_date(client, session, joueur):
    await client.get("/confirm-email",
                     params={"token": await jeton(session, joueur, EMAIL_PURPOSE_CONFIRM)})
    premiere = await date_de_confirmation(session, joueur)

    # Un nouveau lien, valide, recu apres coup.
    r = await client.get("/confirm-email",
                         params={"token": await jeton(session, joueur, EMAIL_PURPOSE_CONFIRM)})
    assert r.status_code == 200
    assert "deja confirmee" in r.text
    assert await date_de_confirmation(session, joueur) == premiere


async def test_jeton_inconnu_400_en_html(client):
    r = await client.get("/confirm-email", params={"token": "y" * 40})
    assert r.status_code == 400
    assert r.headers["content-type"].startswith("text/html")


async def test_un_jeton_de_reinitialisation_ne_confirme_pas_et_reste_utilisable(client, session,
                                                                               joueur):
    valeur = await jeton(session, joueur, EMAIL_PURPOSE_RESET)
    r = await client.get("/confirm-email", params={"token": valeur})
    assert r.status_code == 400
    assert await date_de_confirmation(session, joueur) is None
    # Le mauvais usage n'a pas brule le jeton pour son vrai usage.
    r = await client.post("/api/auth/reset-password",
                          json={"token": valeur, "new_password": "nouveau-motdepasse"})
    assert r.status_code == 200


async def test_les_pages_sont_hors_du_schema_openapi(client):
    chemins = (await client.get("/openapi.json")).json()["paths"]
    assert "/reset-password" not in chemins
    assert "/confirm-email" not in chemins
