# =============================================================
# FICHIER : tests/test_codes.py
# ROLE    : Les codes d'activation (module app/codes)
# =============================================================
#
# Un code d'activation est une LICENCE vendue : il ouvre un jeu a
# un compte, sur un appareil. C'est le seul endroit du backend ou
# une erreur se compte directement en argent : un code reutilisable
# par deux joueurs est une vente perdue, un code qui se bloque a
# tort est un client mecontent et un ticket SAV.
#
# Ces tests verrouillent :
#   - les cinq issues de l'activation cote joueur, toutes en 200
#     avec un `reason` lisible par la machine (l'app traduit ce
#     code en message, elle ne lit pas le statut HTTP) ;
#   - la creation de la ligne user_games a la premiere activation
#     (sans elle le joueur a un code « actif » et aucun jeu) ;
#   - le compteur de changements d'appareil et son blocage ;
#   - le quota d'essais par compte, qui rend l'enumeration des
#     codes inexploitable ;
#   - le CRUD du studio, dont le « reset SAV », et ses gardes admin.
# =============================================================

import uuid
from uuid import uuid4

import pytest
from sqlalchemy import select

from app.codes.models import ActivationCode
from app.user_games.models import UserGame

from .conftest import creer_jeu, inscrire

ADMIN = "/api/admin/codes"
ACTIVER = "/api/codes/activate"


async def _creer_code(client, admin, game_id, code="TRIO-0001", max_changes=3) -> dict:
    r = await client.post(ADMIN, headers=admin.headers, json={
        "code": code, "game_id": game_id, "max_device_changes": max_changes})
    assert r.status_code == 201, r.text
    return r.json()


async def _activer(client, compte, code="TRIO-0001", device="appareil-1") -> dict:
    r = await client.post(ACTIVER, headers=compte.headers,
                          json={"code": code, "device_id": device})
    assert r.status_code == 200, r.text
    return r.json()


@pytest.fixture
async def code(client, admin, jeu) -> dict:
    return await _creer_code(client, admin, jeu["id"])


# =============================================================
# JOUEUR : activation
# =============================================================
async def test_premiere_activation_ouvre_le_jeu(client, session, joueur, jeu, code):
    res = await _activer(client, joueur)
    assert res["success"] is True
    assert res["game_id"] == jeu["id"]
    assert res["reason"] is None

    # Le jeu apparait dans « mes jeux » : c'est ce que lit l'app.
    mes_jeux = (await client.get("/api/me/games", headers=joueur.headers)).json()
    assert [g["game_id"] for g in mes_jeux] == [jeu["id"]]

    # Et la licence est liee au compte ET a l'appareil.
    c = await session.get(ActivationCode, "TRIO-0001")
    assert str(c.assigned_to) == joueur.id
    assert c.device_id == "appareil-1"
    assert c.activated_at is not None
    ug = await session.scalar(select(UserGame).where(UserGame.game_id == c.game_id))
    assert ug.activation_code == "TRIO-0001"


async def test_reactivation_meme_appareil_idempotente(client, session, joueur, code):
    await _activer(client, joueur)
    res = await _activer(client, joueur)
    assert res["success"] is True
    assert res["changes_left"] == 3
    c = await session.get(ActivationCode, "TRIO-0001")
    assert c.device_changes_count == 0
    # Pas de seconde ligne user_games.
    assert len(list(await session.scalars(select(UserGame)))) == 1


async def test_code_inconnu(client, joueur):
    res = await _activer(client, joueur, code="INEXISTANT")
    assert (res["success"], res["reason"]) == (False, "invalid")


async def test_code_desactive_par_l_admin(client, admin, joueur, code):
    await client.patch(f"{ADMIN}/TRIO-0001", headers=admin.headers, json={"is_active": False})
    res = await _activer(client, joueur)
    assert (res["success"], res["reason"]) == (False, "inactive")


async def test_code_deja_pris_par_un_autre_joueur(client, joueur, code):
    await _activer(client, joueur)
    intrus = await inscrire(client)
    res = await _activer(client, intrus, device="appareil-intrus")
    assert (res["success"], res["reason"]) == (False, "already_assigned_other")
    # L'intrus n'a gagne aucun jeu.
    assert (await client.get("/api/me/games", headers=intrus.headers)).json() == []


async def test_un_seul_code_par_jeu_et_par_compte(client, admin, session, joueur, jeu, code):
    # Activer un second code du meme jeu consommerait une seconde
    # licence pour rien (anti double vie).
    await _activer(client, joueur)
    await _creer_code(client, admin, jeu["id"], code="TRIO-0002")
    res = await _activer(client, joueur, code="TRIO-0002")
    assert (res["success"], res["reason"]) == (False, "already_active_other_game")
    assert "TRIO-0001" in res["message"]
    # Le second code reste vierge, revendable.
    c2 = await session.get(ActivationCode, "TRIO-0002")
    assert c2.assigned_to is None


async def test_changements_d_appareil_jusqu_au_blocage(client, session, joueur, code):
    # max_device_changes = 3 : TROIS changements sont autorises, et
    # changes_left les decompte honnetement. Le quatrieme bloque.
    assert (await _activer(client, joueur, device="tel-1"))["changes_left"] == 3
    r2 = await _activer(client, joueur, device="tel-2")
    assert (r2["success"], r2["changes_left"]) == (True, 2)
    r3 = await _activer(client, joueur, device="tel-3")
    assert (r3["success"], r3["changes_left"]) == (True, 1)
    r4 = await _activer(client, joueur, device="tel-4")
    assert (r4["success"], r4["changes_left"]) == (True, 0)

    # Au-dela, le code est bloque, et le reste : meme l'appareil
    # courant n'y a plus acces.
    for device in ("tel-5", "tel-5", "tel-1"):
        res = await _activer(client, joueur, device=device)
        assert (res["success"], res["reason"], res["changes_left"]) == (False, "blocked", 0)
    c = await session.get(ActivationCode, "TRIO-0001")
    assert c.is_blocked is True
    assert c.device_changes_count == 4


async def test_changes_left_annonce_dit_vrai(client, joueur, code):
    await _activer(client, joueur, device="tel-1")
    await _activer(client, joueur, device="tel-2")
    res = await _activer(client, joueur, device="tel-3")
    assert res["changes_left"] == 1
    # Le serveur vient d'annoncer UN changement restant : il doit passer.
    res = await _activer(client, joueur, device="tel-4")
    assert res["success"] is True


async def test_quota_d_essais_par_compte_429(client, joueur):
    # 20 essais par heure et par compte : au-dela, deviner des codes
    # exigerait un nouveau compte par tranche de 20. Ce quota est
    # adosse au compte, il tient meme quand la limite par IP est
    # coupee (c'est le cas dans cette suite).
    for _ in range(20):
        await _activer(client, joueur, code="DEVINE-XX")
    r = await client.post(ACTIVER, headers=joueur.headers,
                          json={"code": "DEVINE-XX", "device_id": "appareil-1"})
    assert r.status_code == 429
    assert "retry-after" in r.headers


async def test_activation_validation_422(client, joueur):
    for corps in ({"code": "abc", "device_id": "appareil-1"},
                  {"code": "TRIO-0001", "device_id": "ab"},
                  {"code": "TRIO-0001"}):
        r = await client.post(ACTIVER, headers=joueur.headers, json=corps)
        assert r.status_code == 422, corps


async def test_activation_anonyme_401(client, code):
    r = await client.post(ACTIVER, json={"code": "TRIO-0001", "device_id": "appareil-1"})
    assert r.status_code == 401


# =============================================================
# ADMIN : CRUD
# =============================================================
async def test_creation_etat_initial(client, admin, jeu, code):
    assert code["code"] == "TRIO-0001"
    assert code["game_id"] == jeu["id"]
    assert code["is_active"] is True
    assert code["is_blocked"] is False
    assert code["assigned_to"] is None
    assert code["device_changes_count"] == 0
    assert code["max_device_changes"] == 3


async def test_creation_doublon_409(client, admin, jeu, code):
    r = await client.post(ADMIN, headers=admin.headers,
                          json={"code": "TRIO-0001", "game_id": jeu["id"]})
    assert r.status_code == 409


async def test_creation_jeu_inexistant_404(client, admin):
    r = await client.post(ADMIN, headers=admin.headers,
                          json={"code": "TRIO-0001", "game_id": str(uuid4())})
    assert r.status_code == 404


async def test_creation_validation_422(client, admin, jeu):
    for corps in ({"code": "abc", "game_id": jeu["id"]},
                  {"code": "TRIO-0001", "game_id": jeu["id"], "max_device_changes": 0},
                  {"code": "TRIO-0001", "game_id": jeu["id"], "max_device_changes": 21}):
        r = await client.post(ADMIN, headers=admin.headers, json=corps)
        assert r.status_code == 422, corps


async def test_liste_paginee_et_filtree(client, admin, jeu):
    autre = await creer_jeu(client, admin, "Autre jeu")
    for i in range(5):
        await _creer_code(client, admin, jeu["id"], code=f"LOT-000{i}")
    await _creer_code(client, admin, autre["id"], code="AUTRE-001")

    page = (await client.get(ADMIN, headers=admin.headers,
                             params={"limit": 2, "offset": 1})).json()
    assert page["total"] == 6
    assert (page["limit"], page["offset"]) == (2, 1)
    assert len(page["items"]) == 2

    filtre = (await client.get(ADMIN, headers=admin.headers,
                               params={"game_id": autre["id"]})).json()
    assert filtre["total"] == 1
    assert [c["code"] for c in filtre["items"]] == ["AUTRE-001"]


async def test_liste_bornes_400(client, admin):
    for params in ({"limit": 0}, {"limit": 201}, {"offset": -1}):
        r = await client.get(ADMIN, headers=admin.headers, params=params)
        assert r.status_code == 400, params


async def test_detail_et_404(client, admin, code):
    r = await client.get(f"{ADMIN}/TRIO-0001", headers=admin.headers)
    assert r.status_code == 200
    assert r.json()["code"] == "TRIO-0001"
    r = await client.get(f"{ADMIN}/INCONNU", headers=admin.headers)
    assert r.status_code == 404


async def test_desactivation_puis_reactivation(client, admin, code):
    r = await client.patch(f"{ADMIN}/TRIO-0001", headers=admin.headers, json={"is_active": False})
    assert r.status_code == 200
    assert r.json()["is_active"] is False
    r = await client.patch(f"{ADMIN}/TRIO-0001", headers=admin.headers, json={"is_active": True})
    assert r.json()["is_active"] is True


async def test_reset_sav_debloque_un_code(client, admin, joueur, code):
    # Le joueur a epuise ses changements d'appareil : le SAV remet
    # le code a l'etat « jamais active », et le joueur peut le
    # reactiver sur son nouveau telephone.
    for device in ("tel-1", "tel-2", "tel-3", "tel-4", "tel-5"):
        await _activer(client, joueur, device=device)
    assert (await client.get(f"{ADMIN}/TRIO-0001", headers=admin.headers)).json()["is_blocked"]

    r = await client.patch(f"{ADMIN}/TRIO-0001", headers=admin.headers,
                           json={"reset_assignment": True})
    assert r.status_code == 200
    etat = r.json()
    assert etat["assigned_to"] is None
    assert etat["device_id"] is None
    assert etat["device_changes_count"] == 0
    assert etat["is_blocked"] is False
    assert etat["activated_at"] is None

    res = await _activer(client, joueur, device="telephone-neuf")
    assert res["success"] is True


async def test_reset_sav_meme_joueur_garde_sa_progression(client, session, admin, joueur, jeu, code):
    await _activer(client, joueur, device="tel-1")
    ug = await session.get(UserGame, (uuid.UUID(joueur.id), uuid.UUID(jeu["id"])))
    ug.current_level = 4
    await session.commit()

    await client.patch(f"{ADMIN}/TRIO-0001", headers=admin.headers, json={"reset_assignment": True})
    assert (await _activer(client, joueur, device="tel-neuf"))["success"] is True

    session.expire_all()
    ug = await session.get(UserGame, (uuid.UUID(joueur.id), uuid.UUID(jeu["id"])))
    assert ug is not None and ug.current_level == 4


async def test_reset_sav_puis_autre_compte_retire_l_ancien_acces(client, session, admin, joueur,
                                                               jeu, code):
    # Un code = un compte : apres le reset, si un AUTRE compte active
    # le code, l'ancien titulaire perd le jeu. Sinon un code vendu
    # une fois ouvrait le jeu a deux comptes.
    await _activer(client, joueur)
    await client.patch(f"{ADMIN}/TRIO-0001", headers=admin.headers, json={"reset_assignment": True})
    autre = await inscrire(client)
    assert (await _activer(client, autre, device="tel-autre"))["success"] is True

    titulaires = set(await session.scalars(
        select(UserGame.user_id).where(UserGame.game_id == uuid.UUID(jeu["id"]))))
    assert titulaires == {uuid.UUID(autre.id)}


# -------------------------------------------------------------
# NAVIGATEUR : le jeu suit le compte, pas la machine (option 3)
# -------------------------------------------------------------
async def test_navigateur_ne_consomme_aucun_changement(client, session, joueur, code):
    # Telephone, puis cinq navigateurs differents, puis retour au
    # telephone : rien n'est consomme, le code ne se bloque pas.
    assert (await _activer(client, joueur, device="android-1"))["changes_left"] == 3
    for i in range(5):
        res = await _activer(client, joueur, device=f"web-{i}")
        assert res["success"] is True and res["changes_left"] == 3, res
    assert (await _activer(client, joueur, device="android-1"))["changes_left"] == 3

    c = await session.get(ActivationCode, "TRIO-0001")
    assert c.device_id == "android-1"
    assert c.device_changes_count == 0
    assert c.is_blocked is False


async def test_premiere_activation_web_puis_telephone(client, session, joueur, code):
    # Acheteur sans telephone Android : il active sur PC. Le jour ou il
    # installe l'APK, ce telephone devient le PREMIER appareil.
    res = await _activer(client, joueur, device="web-pc")
    assert res["success"] is True
    c = await session.get(ActivationCode, "TRIO-0001")
    assert c.assigned_to is not None and c.device_id is None

    res = await _activer(client, joueur, device="android-1")
    assert res["success"] is True and res["changes_left"] == 3
    session.expire_all()
    c = await session.get(ActivationCode, "TRIO-0001")
    assert c.device_id == "android-1" and c.device_changes_count == 0


async def test_navigateur_ne_contourne_pas_un_code_d_un_autre_compte(client, joueur, code):
    # Le web ne lie pas l'appareil, mais le code reste a UN compte.
    await _activer(client, joueur, device="web-a")
    autre = await inscrire(client)
    res = await _activer(client, autre, device="web-b")
    assert res["success"] is False
    assert res["reason"] == "already_assigned_other"


async def test_patch_404(client, admin):
    r = await client.patch(f"{ADMIN}/INCONNU", headers=admin.headers, json={"is_active": False})
    assert r.status_code == 404


async def test_suppression_code_vierge_204(client, admin, code):
    r = await client.delete(f"{ADMIN}/TRIO-0001", headers=admin.headers)
    assert r.status_code == 204
    assert (await client.get(f"{ADMIN}/TRIO-0001", headers=admin.headers)).status_code == 404
    r = await client.delete(f"{ADMIN}/TRIO-0001", headers=admin.headers)
    assert r.status_code == 404


async def test_suppression_code_active_refusee_proprement_409(client, admin, joueur, code):
    await _activer(client, joueur)
    r = await client.delete(f"{ADMIN}/TRIO-0001", headers=admin.headers)
    assert r.status_code == 409


async def test_routes_admin_gardees(client, joueur, code):
    appels = [("GET", ADMIN, None), ("POST", ADMIN, {"code": "X-0001", "game_id": str(uuid4())}),
              ("GET", f"{ADMIN}/TRIO-0001", None),
              ("PATCH", f"{ADMIN}/TRIO-0001", {"is_active": False}),
              ("DELETE", f"{ADMIN}/TRIO-0001", None)]
    for methode, url, json in appels:
        kwargs = {"json": json} if json is not None else {}
        assert (await client.request(methode, url, **kwargs)).status_code == 401, (methode, url)
        r = await client.request(methode, url, headers=joueur.headers, **kwargs)
        assert r.status_code == 403, (methode, url)
