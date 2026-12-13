#!/usr/bin/env bash
# =============================================================
# FICHIER : scripts/tests.sh
# ROLE    : Lancer la suite de tests du backend, de bout en bout
# =============================================================
#
# CE QUE FAIT CE SCRIPT
# ---------------------
#   1. construit l'image de l'API (celle de la production), puis
#      l'image de test qui n'y ajoute que pytest ;
#   2. demarre un PostgreSQL 16 JETABLE, sur un reseau Docker prive,
#      sans aucun port publie : il n'entre en collision avec aucune
#      autre stack du poste et n'est joignable que par les tests ;
#   3. applique TOUTES les migrations Alembic sur cette base vide
#      (ce qui teste les migrations elles-memes) ;
#   4. lance pytest ;
#   5. detruit la base et le reseau, quoi qu'il arrive (trap).
#
# POURQUOI UN VRAI POSTGRES ET PAS SQLITE
# ---------------------------------------
# Le code utilise du PostgreSQL pur : INSERT ... ON CONFLICT,
# colonnes JSONB, UUID natifs, contraintes CHECK. SQLite accepterait
# une partie de ces tests et en ferait echouer d'autres pour de
# mauvaises raisons ; surtout, il ne prouverait rien sur la base de
# production.
#
# Usage (depuis ok_trialgo_backend/) :
#   ./scripts/tests.sh                  toute la suite
#   ./scripts/tests.sh tests/test_site.py -x    arguments passes a pytest
#
# Plusieurs executions en parallele ne se genent pas : chaque
# lancement nomme ses ressources avec son propre identifiant.
# =============================================================

set -euo pipefail
cd "$(dirname "$0")/.."

ID="trialgo-tests-$$"
PG="${ID}-pg"

nettoyer() {
  docker rm -f "$PG" >/dev/null 2>&1 || true
  docker network rm "$ID" >/dev/null 2>&1 || true
}
trap nettoyer EXIT

# TRIALGO_TESTS_SANS_BUILD=1 reutilise les images deja construites.
# Le code etant MONTE au lancement (voir plus bas), une image ne
# vieillit que si requirements.lock.txt change. Utile quand PyPI ne
# repond pas : la reconstruction attendrait un telechargement sans
# fin, alors que rien de ce qu'elle produirait n'a change.
if [ "${TRIALGO_TESTS_SANS_BUILD:-0}" = "1" ] && docker image inspect trialgo-api:tests >/dev/null 2>&1; then
  echo "==> Images existantes reutilisees (TRIALGO_TESTS_SANS_BUILD=1)"
else
  echo "==> Images"
  docker build -q -t trialgo-api:tests-base . >/dev/null
  docker build -q -t trialgo-api:tests -f tests/Dockerfile . >/dev/null
fi

echo "==> Base PostgreSQL jetable"
docker network create "$ID" >/dev/null
docker run -d --name "$PG" --network "$ID" \
  -e POSTGRES_USER=trialgo -e POSTGRES_PASSWORD=tests -e POSTGRES_DB=trialgo_tests \
  postgres:16-alpine >/dev/null

for _ in $(seq 1 60); do
  if docker exec "$PG" pg_isready -q -U trialgo -d trialgo_tests 2>/dev/null; then break; fi
  sleep 0.5
done

# Les valeurs ci-dessous sont des valeurs de TEST, sans aucun lien
# avec un environnement reel. Le nom de la base finit par "_tests" :
# tests/conftest.py refuse de vider une base qui ne le porte pas.
echo "==> Migrations puis tests"
docker run --rm --network "$ID" \
  -e DATABASE_URL="postgresql+asyncpg://trialgo:tests@${PG}:5432/trialgo_tests" \
  -e ALEMBIC_DATABASE_URL="postgresql+psycopg2://trialgo:tests@${PG}:5432/trialgo_tests" \
  -e JWT_SECRET="secret-de-test-uniquement-0123456789abcdef" \
  -e STORAGE_BACKEND=local \
  -e LOCAL_STORAGE_DIR=/tmp/cartes \
  -e RATE_LIMIT_ENABLED=false \
  -e BREVO_API_KEY= \
  -v "$PWD/app:/app/app:ro" \
  -v "$PWD/alembic:/app/alembic:ro" \
  -v "$PWD/tests:/app/tests:ro" \
  -v "$PWD/pyproject.toml:/app/pyproject.toml:ro" \
  trialgo-api:tests \
  sh -c 'alembic upgrade head >/dev/null && python -m pytest -p no:cacheprovider "$@"' pytest "$@"
