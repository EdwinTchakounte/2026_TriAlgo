# =============================================================
# FICHIER : tests/Dockerfile
# ROLE    : Image de la suite de tests, batie SUR l'image de l'API
# =============================================================
#
# POURQUOI PARTIR DE L'IMAGE DE PRODUCTION
# ----------------------------------------
# Les tests doivent tourner avec EXACTEMENT les bibliotheques de la
# production : memes versions figees (requirements.lock.txt), meme
# libmagic systeme pour la detection des types d'images. Une suite
# qui passe dans un environnement different ne prouve rien sur
# celui qui sert les joueurs.
#
# On n'ajoute donc que les outils de test. Le code (app/, tests/,
# alembic/) n'est PAS copie : scripts/tests.sh le monte en lecture
# seule au lancement, si bien qu'une modification se teste sans
# reconstruire l'image.
# =============================================================

ARG BASE=trialgo-api:tests-base
FROM ${BASE}

USER root
RUN pip install --no-cache-dir pytest==8.3.4 pytest-asyncio==0.25.3
USER appuser

CMD ["pytest", "-q"]
