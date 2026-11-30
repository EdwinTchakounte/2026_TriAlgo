# =============================================================
# FICHIER : tests/conftest.py
# ROLE    : Socle commun de la suite : base, client HTTP, acteurs
# =============================================================
#
# COMMENT LES TESTS PARLENT A L'API
# ---------------------------------
# Par httpx + ASGITransport : la requete traverse l'application
# FastAPI COMPLETE (routage, dependances, validation Pydantic,
# authentification, SQL reel) sans passer par le reseau. On teste
# donc le meme chemin qu'un client, sans serveur a demarrer.
#
# LA BASE
# -------
# Un PostgreSQL jetable, cree par scripts/tests.sh et deja migre
# par Alembic. Chaque test part d'une base VIDE : la fixture
# `base_vide` tronque toutes les tables avant lui. Les tests sont
# ainsi independants de leur ordre d'execution.
#
# GARDE-FOU : cette suite EFFACE des donnees. Elle refuse de
# demarrer si la base visee ne s'appelle pas "*_tests" : une
# variable DATABASE_URL mal reglee ne doit jamais pouvoir vider la
# base de developpement, encore moins celle de production.
#
# POURQUOI NullPool
# -----------------
# pytest-asyncio donne a chaque test sa propre boucle d'evenements.
# Une connexion asyncpg appartient a la boucle qui l'a ouverte : un
# pool qui la garderait pour le test suivant provoquerait des
# erreurs "attached to a different loop". Sans pool, chaque session
# ouvre sa connexion et la ferme : un peu plus lent, toujours juste.
# =============================================================

from __future__ import annotations

import io
import os
import uuid
from dataclasses import dataclass, field

import httpx
import pytest
from PIL import Image
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

# -- Garde-fou, AVANT d'importer l'application -------------------
_URL = os.environ.get("DATABASE_URL", "")
if not _URL.rsplit("/", 1)[-1].endswith("_tests"):
    raise RuntimeError(
        "Refus de lancer la suite : DATABASE_URL doit viser une base "
        "dont le nom finit par '_tests' (la suite vide toutes les tables). "
        "Passer par scripts/tests.sh."
    )

import app.db as db_module  # noqa: E402
from app.db import Base  # noqa: E402
from app.main import app  # noqa: E402

# Remplace le moteur de l'application par un moteur sans pool (voir
# l'en-tete). get_db() relit `SessionLocal` dans le module a chaque
# requete : la substitution suffit.
db_module.engine = create_async_engine(_URL, poolclass=NullPool)
db_module.SessionLocal = async_sessionmaker(
    bind=db_module.engine,
    class_=AsyncSession,
    expire_on_commit=False,
    autoflush=False,
)


# =============================================================
# Base vide avant chaque test
# =============================================================
#
# La liste des tables est lue DANS LA BASE, pas dans les modeles
# SQLAlchemy : certaines tables n'ont pas de modele ORM (les
# compteurs du limiteur de debit, rate_limit_buckets, ecrits en SQL
# direct). Ne vider que Base.metadata les laissait s'accumuler d'un
# test a l'autre : le quota de connexion par compte (10 par quart
# d'heure, toujours actif) finissait par renvoyer des 429 sur les
# adresses fixes des fixtures, selon l'ordre d'execution.
# alembic_version est preservee : c'est l'etat du schema, pas une
# donnee.
@pytest.fixture(autouse=True)
async def base_vide():
    async with db_module.engine.begin() as conn:
        tables = (await conn.execute(text(
            "SELECT tablename FROM pg_tables "
            "WHERE schemaname = 'public' AND tablename <> 'alembic_version'"
        ))).scalars().all()
        noms = ", ".join(f'"{t}"' for t in tables)
        await conn.execute(text(f"TRUNCATE {noms} RESTART IDENTITY CASCADE"))
    yield


@pytest.fixture
async def session():
    """Session SQL directe, pour verifier l'etat de la base."""
    async with db_module.SessionLocal() as s:
        yield s


# =============================================================
# Client HTTP
# =============================================================
@pytest.fixture
async def client():
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as c:
        yield c


# =============================================================
# Les acteurs
# =============================================================
@dataclass
class Compte:
    id: str
    email: str
    password: str
    access_token: str
    refresh_token: str
    is_admin: bool
    headers: dict = field(default_factory=dict)


async def inscrire(client: httpx.AsyncClient, email: str | None = None,
                   password: str = "motdepasse-solide") -> Compte:
    """Inscrit un compte et renvoie ses jetons.

    Rappel : le PREMIER inscrit de la base devient admin. Les
    fixtures `admin` et `joueur` dependent l'une de l'autre dans cet
    ordre pour que ce soit toujours vrai.
    """
    email = email or f"{uuid.uuid4().hex[:10]}@tests.mixalgo.com"
    r = await client.post("/api/auth/register", json={"email": email, "password": password})
    assert r.status_code == 201, r.text
    corps = r.json()
    jetons = corps["tokens"]  # imbriques au register, a plat au login
    return Compte(
        id=corps["user"]["id"],
        email=email,
        password=password,
        access_token=jetons["access_token"],
        refresh_token=jetons["refresh_token"],
        is_admin=corps["user"]["is_admin"],
        headers={"Authorization": f"Bearer {jetons['access_token']}"},
    )


@pytest.fixture
async def admin(client) -> Compte:
    compte = await inscrire(client, "admin@tests.mixalgo.com")
    assert compte.is_admin, "le premier inscrit doit etre admin"
    return compte


@pytest.fixture
async def joueur(client, admin) -> Compte:
    compte = await inscrire(client, "joueur@tests.mixalgo.com")
    assert not compte.is_admin
    return compte


# =============================================================
# Le contenu : jeu, cartes, noeuds
# =============================================================
def image_jpeg(couleur=(200, 30, 30), taille=(64, 80)) -> bytes:
    """Une vraie image JPEG, minuscule, de la couleur demandee."""
    tampon = io.BytesIO()
    Image.new("RGB", taille, couleur).save(tampon, "JPEG")
    return tampon.getvalue()


async def creer_jeu(client, admin: Compte, nom: str = "Jeu de test") -> dict:
    r = await client.post("/api/games", json={"name": nom}, headers=admin.headers)
    assert r.status_code == 201, r.text
    return r.json()


async def creer_carte(client, admin: Compte, game_id: str, label: str,
                      card_type: str = "emettrice", couleur=(200, 30, 30)) -> dict:
    r = await client.post(
        f"/api/games/{game_id}/cards",
        data={"label": label, "card_type": card_type},
        files={"file": (f"{label}.jpg", image_jpeg(couleur), "image/jpeg")},
        headers=admin.headers,
    )
    assert r.status_code == 201, r.text
    return r.json()


async def creer_noeud(client, admin: Compte, game_id: str, *, cable_id: str,
                      receptrice_id: str, emettrice_id: str | None = None,
                      parent_node_id: str | None = None, depth: int = 1) -> dict:
    corps = {"cable_id": cable_id, "receptrice_id": receptrice_id, "depth": depth}
    if emettrice_id:
        corps["emettrice_id"] = emettrice_id
    if parent_node_id:
        corps["parent_node_id"] = parent_node_id
    r = await client.post(f"/api/games/{game_id}/nodes", json=corps, headers=admin.headers)
    assert r.status_code == 201, r.text
    return r.json()


@pytest.fixture
async def jeu(client, admin) -> dict:
    return await creer_jeu(client, admin)


@pytest.fixture
async def cartes(client, admin, jeu) -> dict[str, dict]:
    """Cinq cartes de couleurs distinctes : A, B, C, D, E."""
    couleurs = {"A": (220, 40, 40), "B": (40, 220, 40), "C": (40, 40, 220),
                "D": (220, 220, 40), "E": (40, 220, 220)}
    return {nom: await creer_carte(client, admin, jeu["id"], nom, couleur=c)
            for nom, c in couleurs.items()}


@pytest.fixture
async def chaine(client, admin, jeu, cartes) -> dict[str, dict]:
    """Une chaine de deux noeuds : N1 = A + B = C, puis N2 = (C) + D = E.

    N2 est un enfant : il herite de son emettrice, la receptrice de
    N1 (chainage N2.E = N1.R).
    """
    n1 = await creer_noeud(client, admin, jeu["id"], emettrice_id=cartes["A"]["id"],
                           cable_id=cartes["B"]["id"], receptrice_id=cartes["C"]["id"])
    n2 = await creer_noeud(client, admin, jeu["id"], parent_node_id=n1["id"], depth=2,
                           cable_id=cartes["D"]["id"], receptrice_id=cartes["E"]["id"])
    return {"N1": n1, "N2": n2}
