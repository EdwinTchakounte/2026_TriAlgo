# =============================================================
# FICHIER : tests/test_limitation_debit.py
# ROLE    : Limiteur de debit (app/core/rate_limit.py) sur le login
# =============================================================
#
# scripts/tests.sh coupe le limiteur par IP (RATE_LIMIT_ENABLED=false)
# pour que le reste de la suite ne bute pas sur ses propres quotas.
# Ici on le rallume, test par test, via `monkeypatch` sur l'objet
# `settings` : rate_limit.py relit `settings.RATE_LIMIT_ENABLED` et
# `settings.TRUST_PROXY_HEADERS` a CHAQUE requete, la modification
# s'applique donc sans recharger l'application.
#
# CE QUI EST VERROUILLE
# ---------------------
# 1. Le login par IP : 10 tentatives par minute, la 11e en 429.
# 2. L'usurpation de X-Forwarded-For : derriere le proxy, seul le
#    DERNIER maillon est ecrit par nginx/Caddy. Un attaquant qui
#    invente un premier maillon different a chaque requete ne doit
#    pas obtenir un compteur neuf a chaque fois. Verifie une fois a
#    la main en production (14 essais, bloques des le 11e) ; ce test
#    rend la verification permanente.
# 3. Sans TRUST_PROXY_HEADERS, l'en-tete est purement ignore.
# 4. La limite PAR COMPTE (10 / 15 min), active meme quand celle par
#    IP est coupee : elle arrete une attaque repartie sur de
#    nombreuses machines visant une seule adresse.
#
# DEUX PRECAUTIONS
# ----------------
# - rate_limit_buckets n'est pas un modele SQLAlchemy : le TRUNCATE
#   de conftest ne la vide pas. On la vide nous-memes avant ET apres
#   chaque test, pour ne pas heriter des compteurs d'autres fichiers
#   ni leur laisser les notres.
# - L'algorithme est a fenetre FIXE alignee sur l'horloge. Une rafale
#   a cheval sur deux fenetres serait comptee en deux moities et le
#   429 n'arriverait pas : on attend le debut d'une fenetre neuve
#   quand on en est trop pres.
# =============================================================

import asyncio
import time
import uuid

import pytest
from sqlalchemy import text

import app.db as db_module
from app.config import settings

from .conftest import inscrire

LOGIN = "/api/auth/login"


@pytest.fixture(autouse=True)
async def compteurs_vides():
    async def vider():
        async with db_module.engine.begin() as conn:
            await conn.execute(text("TRUNCATE rate_limit_buckets"))
    await vider()
    yield
    await vider()


@pytest.fixture
def limiteur(monkeypatch):
    """Rallume le limiteur par IP ; renvoie un reglage du proxy."""
    monkeypatch.setattr(settings, "RATE_LIMIT_ENABLED", True)

    def faire_confiance_au_proxy(valeur: bool) -> None:
        monkeypatch.setattr(settings, "TRUST_PROXY_HEADERS", valeur)

    faire_confiance_au_proxy(False)
    return faire_confiance_au_proxy


async def loin_du_bord_de_fenetre(fenetre: int, marge: float) -> None:
    """Attend le debut de la fenetre suivante si la courante finit bientot."""
    reste = fenetre - (time.time() % fenetre)
    if reste < marge:
        await asyncio.sleep(reste + 0.5)


def email_neuf() -> str:
    # Une adresse differente a chaque essai : la limite PAR COMPTE ne
    # se declenche pas, seule celle par IP est mise a l'epreuve.
    return f"{uuid.uuid4().hex[:10]}@tests.mixalgo.com"


async def essai(client, *, email: str | None = None, xff: str | None = None,
                password: str = "mauvais-motdepasse"):
    headers = {"X-Forwarded-For": xff} if xff else {}
    return await client.post(LOGIN, json={"email": email or email_neuf(), "password": password},
                             headers=headers)


# =============================================================
# Par IP
# =============================================================
async def test_la_onzieme_tentative_de_la_minute_est_refusee(client, limiteur):
    await loin_du_bord_de_fenetre(60, 10)
    for _ in range(10):
        assert (await essai(client)).status_code == 401
    r = await essai(client)
    assert r.status_code == 429
    # Le client sait quand reessayer, dans la fenetre d'une minute.
    assert 1 <= int(r.headers["retry-after"]) <= 60


async def test_usurper_x_forwarded_for_ne_contourne_pas_la_limite(client, limiteur):
    limiteur(True)
    await loin_du_bord_de_fenetre(60, 10)
    # Le premier maillon change a chaque fois (invente par l'attaquant),
    # le dernier est celui que notre proxy a ajoute : la vraie IP.
    statuts = [
        (await essai(client, xff=f"10.0.0.{i}, 203.0.113.7")).status_code
        for i in range(14)
    ]
    assert statuts[:10] == [401] * 10
    assert statuts[10:] == [429] * 4


async def test_chaque_vraie_ip_a_son_propre_compteur(client, limiteur):
    # Pendant de l'essai precedent : si le dernier maillon change,
    # ce sont bien des clients differents, et aucun n'est bloque.
    # Sans cela, tout le trafic tomberait dans un seau unique.
    limiteur(True)
    await loin_du_bord_de_fenetre(60, 10)
    for i in range(12):
        r = await essai(client, xff=f"198.51.100.{i}")
        assert r.status_code == 401


async def test_sans_confiance_au_proxy_l_en_tete_est_ignore(client, limiteur):
    limiteur(False)
    await loin_du_bord_de_fenetre(60, 10)
    # Meme en changeant le DERNIER maillon : sans proxy de confiance,
    # l'en-tete n'est qu'une valeur choisie par le client.
    statuts = [(await essai(client, xff=f"198.51.100.{i}")).status_code for i in range(11)]
    assert statuts[:10] == [401] * 10
    assert statuts[10] == 429


async def test_limiteur_coupe_aucun_refus_par_ip(client, monkeypatch):
    monkeypatch.setattr(settings, "RATE_LIMIT_ENABLED", False)
    for _ in range(12):
        assert (await essai(client)).status_code == 401


# =============================================================
# Par compte vise
# =============================================================
async def test_limite_par_compte_meme_depuis_des_ip_differentes(client, limiteur):
    limiteur(True)
    victime = await inscrire(client)
    await loin_du_bord_de_fenetre(900, 20)
    # Attaque repartie : une IP differente a chaque essai, et des
    # variations de casse pour tenter de fabriquer des compteurs neufs.
    for i in range(10):
        email = victime.email.upper() if i % 2 else victime.email
        r = await essai(client, email=email, xff=f"198.51.100.{i}")
        assert r.status_code == 401
    r = await essai(client, email=victime.email, xff="198.51.100.200")
    assert r.status_code == 429

    # Bloque meme avec le BON mot de passe : sinon la 11e tentative
    # d'une force brute reussie passerait.
    r = await essai(client, email=victime.email, xff="198.51.100.201",
                    password=victime.password)
    assert r.status_code == 429


async def test_limite_par_compte_active_meme_limiteur_ip_coupe(client, monkeypatch):
    monkeypatch.setattr(settings, "RATE_LIMIT_ENABLED", False)
    victime = await inscrire(client)
    await loin_du_bord_de_fenetre(900, 20)
    for _ in range(10):
        assert (await essai(client, email=victime.email)).status_code == 401
    assert (await essai(client, email=victime.email)).status_code == 429
