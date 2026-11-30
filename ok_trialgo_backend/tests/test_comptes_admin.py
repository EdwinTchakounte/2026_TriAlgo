# =============================================================
# FICHIER : tests/test_comptes_admin.py
# ROLE    : Gestion des comptes par l'admin (module app/admin_users)
# =============================================================
#
# Ces routes tiennent les cles du royaume : promouvoir un compte le
# rend admin, desactiver un compte coupe son acces. Les tests
# verrouillent :
#
#   - L'ACCES : 401 sans jeton, 403 pour un joueur -- y compris sur
#     /promote, sinon un joueur se promouvrait lui-meme.
#
#   - LES GARDE-FOUS ANTI-VERROUILLAGE. Un admin ne peut ni se
#     desactiver, ni se retirer le statut admin s'il est le dernier
#     admin ACTIF. Un admin desactive ne compte pas : il ne peut plus
#     se connecter, il ne sauverait personne. Sans ces gardes, un
#     clic malheureux dans le studio laisse la production sans
#     aucun administrateur, et il faut alors toucher la base a la
#     main pour en recreer un.
#
#   - L'EFFET REEL : une desactivation invalide immediatement le
#     jeton en cours (pas seulement la prochaine connexion), une
#     promotion ouvre immediatement les routes admin.
# =============================================================

import uuid

from .conftest import inscrire

USERS = "/api/admin/users"


# -------------------------------------------------------------
# Acces
# -------------------------------------------------------------
async def test_routes_reservees_aux_admins(client, admin, joueur):
    routes = [
        ("GET", USERS, None),
        ("GET", f"{USERS}/{admin.id}", None),
        ("POST", f"{USERS}/{joueur.id}/promote", None),
        ("PATCH", f"{USERS}/{admin.id}", {"is_active": False}),
    ]
    for methode, url, corps in routes:
        r = await client.request(methode, url, json=corps, headers=joueur.headers)
        assert r.status_code == 403, (methode, url)
        r = await client.request(methode, url, json=corps)
        assert r.status_code == 401, (methode, url)
    # Le joueur ne s'est pas promu, l'admin n'a pas ete desactive.
    r = await client.get(f"{USERS}/{joueur.id}", headers=admin.headers)
    assert r.json()["is_admin"] is False
    assert (await client.get("/api/auth/me", headers=admin.headers)).status_code == 200


# -------------------------------------------------------------
# Liste et detail
# -------------------------------------------------------------
async def test_liste_paginee_du_plus_recent_au_plus_ancien(client, admin, joueur):
    troisieme = await inscrire(client)
    r = await client.get(USERS, headers=admin.headers)
    assert r.status_code == 200
    page = r.json()
    assert page["total"] == 3
    assert page["limit"] == 20 and page["offset"] == 0
    assert [u["id"] for u in page["items"]] == [troisieme.id, joueur.id, admin.id]

    r = await client.get(USERS, params={"limit": 2, "offset": 1}, headers=admin.headers)
    page = r.json()
    assert page["total"] == 3
    assert [u["id"] for u in page["items"]] == [joueur.id, admin.id]


async def test_liste_bornes_de_pagination_400(client, admin):
    for params in ({"limit": 0}, {"limit": 101}, {"offset": -1}):
        r = await client.get(USERS, params=params, headers=admin.headers)
        assert r.status_code == 400, params
    assert (await client.get(USERS, params={"limit": 100}, headers=admin.headers)).status_code == 200


async def test_detail_sans_fuite_du_mot_de_passe(client, admin, joueur):
    r = await client.get(f"{USERS}/{joueur.id}", headers=admin.headers)
    assert r.status_code == 200
    compte = r.json()
    assert set(compte) == {"id", "email", "is_admin", "is_active",
                           "email_confirmed_at", "created_at"}
    assert compte["email"] == joueur.email
    assert compte["is_active"] is True
    assert joueur.password not in r.text


async def test_detail_compte_inconnu_404(client, admin):
    r = await client.get(f"{USERS}/{uuid.uuid4()}", headers=admin.headers)
    assert r.status_code == 404
    r = await client.post(f"{USERS}/{uuid.uuid4()}/promote", headers=admin.headers)
    assert r.status_code == 404
    r = await client.patch(f"{USERS}/{uuid.uuid4()}", json={"is_active": False},
                           headers=admin.headers)
    assert r.status_code == 404


# -------------------------------------------------------------
# Promotion (bascule is_admin)
# -------------------------------------------------------------
async def test_promotion_ouvre_immediatement_les_routes_admin(client, admin, joueur):
    r = await client.post(f"{USERS}/{joueur.id}/promote", headers=admin.headers)
    assert r.status_code == 200
    assert r.json()["is_admin"] is True
    # Le MEME jeton suffit : is_admin est relu en base a chaque requete.
    assert (await client.get(USERS, headers=joueur.headers)).status_code == 200


async def test_promote_est_une_bascule(client, admin, joueur):
    await client.post(f"{USERS}/{joueur.id}/promote", headers=admin.headers)
    r = await client.post(f"{USERS}/{joueur.id}/promote", headers=admin.headers)
    assert r.status_code == 200
    assert r.json()["is_admin"] is False
    assert (await client.get(USERS, headers=joueur.headers)).status_code == 403


async def test_le_dernier_admin_ne_peut_pas_se_retrograder(client, admin):
    r = await client.post(f"{USERS}/{admin.id}/promote", headers=admin.headers)
    assert r.status_code == 400
    assert (await client.get(f"{USERS}/{admin.id}", headers=admin.headers)).json()["is_admin"] is True


async def test_un_admin_peut_se_retrograder_s_il_en_reste_un_autre_actif(client, admin, joueur):
    await client.post(f"{USERS}/{joueur.id}/promote", headers=admin.headers)
    r = await client.post(f"{USERS}/{admin.id}/promote", headers=admin.headers)
    assert r.status_code == 200
    assert r.json()["is_admin"] is False
    # Le second admin, lui, est desormais le dernier : il est protege.
    r = await client.post(f"{USERS}/{joueur.id}/promote", headers=joueur.headers)
    assert r.status_code == 400


async def test_un_admin_desactive_ne_compte_pas_comme_autre_admin(client, admin, joueur):
    await client.post(f"{USERS}/{joueur.id}/promote", headers=admin.headers)
    await client.patch(f"{USERS}/{joueur.id}", json={"is_active": False}, headers=admin.headers)
    r = await client.post(f"{USERS}/{admin.id}/promote", headers=admin.headers)
    assert r.status_code == 400


# -------------------------------------------------------------
# Activation / desactivation
# -------------------------------------------------------------
async def test_desactivation_coupe_le_jeton_en_cours(client, admin, joueur):
    assert (await client.get("/api/auth/me", headers=joueur.headers)).status_code == 200
    r = await client.patch(f"{USERS}/{joueur.id}", json={"is_active": False},
                           headers=admin.headers)
    assert r.status_code == 200
    assert r.json()["is_active"] is False
    assert (await client.get("/api/auth/me", headers=joueur.headers)).status_code == 401


async def test_reactivation_rend_l_acces(client, admin, joueur):
    await client.patch(f"{USERS}/{joueur.id}", json={"is_active": False}, headers=admin.headers)
    r = await client.patch(f"{USERS}/{joueur.id}", json={"is_active": True},
                           headers=admin.headers)
    assert r.status_code == 200
    assert r.json()["is_active"] is True
    assert (await client.get("/api/auth/me", headers=joueur.headers)).status_code == 200


async def test_un_admin_ne_peut_pas_se_desactiver(client, admin, joueur):
    # Meme s'il existe un autre admin : la regle est absolue.
    await client.post(f"{USERS}/{joueur.id}/promote", headers=admin.headers)
    r = await client.patch(f"{USERS}/{admin.id}", json={"is_active": False},
                           headers=admin.headers)
    assert r.status_code == 400
    assert (await client.get("/api/auth/me", headers=admin.headers)).status_code == 200


async def test_patch_vide_ne_change_rien(client, admin, joueur):
    r = await client.patch(f"{USERS}/{joueur.id}", json={}, headers=admin.headers)
    assert r.status_code == 200
    assert r.json()["is_active"] is True
    assert r.json()["is_admin"] is False
