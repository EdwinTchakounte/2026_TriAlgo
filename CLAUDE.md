# CLAUDE.md — TRIALGO

Guide de travail pour toute session sur ce dépôt. À lire avant de modifier quoi que ce soit.

---

## 1. Ce qu'est TRIALGO

Jeu d'observation visuelle. Relation atomique entre trois cartes-images :

```
Émettrice  +  Câble  =  Réceptrice        (E + C = R)
```

- **E** donne la forme dominante, **C** applique une transformation visuelle, **R** est le résultat.
- Une carte est **neutre** : son rôle dépend de sa position dans un nœud, jamais d'un type figé.
- Un **nœud** = un trio validé par l'admin. C'est l'unité atomique du jeu.
- **Chaînage** : la réceptrice d'un nœud peut être l'émettrice du suivant (`N2.E = N1.R`).

### Distances D1 → D5

Pour une chaîne de `k` nœuds, les éléments disponibles sont `{E1} ∪ {C1..Ck} ∪ {R1..Rk}`, soit `2k+1`.

Un trio `T` est **valide en D_k** ssi :
1. `T ⊂ Elements(C_k)`
2. `|T| = 3`
3. `R_k ∈ T` — il contient toujours la réceptrice finale
4. `T` n'est un nœud natif d'aucun `N_j` de la chaîne

D'où `MaxTrios(D_k) = C(2k,2) − 1` : **D2→5, D3→14, D4→27, D5→44**.

Documents de référence (ne pas les dupliquer, les lire) :
- `trialgo/docs/TRIALGO_CORE.md` — la source de vérité fonctionnelle et mathématique
- `architecture_recap.md`, `diagramme_classes.md`, `workflow_cartes.md`
- `LIVRE_TRIALGO_CHAPITRE_*.md` — la version narrative/pédagogique

---

## 2. Les quatre briques du dépôt

| Dossier | Rôle | Statut |
|---|---|---|
| `ok_trialgo_backend/` | API FastAPI + Postgres + MinIO | **Brique centrale actuelle** |
| `ok_trialgo_admin/` | Studio admin Flutter (création des jeux/cartes/trios) | Actif, branché FastAPI |
| `trialgo/` | App joueur Flutter | Actif, **migration Supabase → FastAPI en cours** |
| `vitrine/` | Site public `mixalgo.com` (HTML/JS statique, sans build) | Actif, voir `vitrine/README.md` |

Le dossier `trialgo/supabase/migrations/` est l'ancien schéma Supabase — historique, remplacé par Alembic côté backend.

---

## 3. Backend — `ok_trialgo_backend/`

FastAPI 0.115 · SQLAlchemy 2.0 async + asyncpg · Postgres 16 · Alembic · JWT (python-jose + bcrypt) · MinIO/S3 · Brevo (emails) · Pydantic v2.

### Lancer en dev

```bash
cd ok_trialgo_backend
cp .env.example .env          # puis éditer JWT_SECRET et les mots de passe
docker compose up -d --build
docker compose exec api alembic upgrade head
curl http://localhost:8000/healthz     # {"status":"ok"}
```

OpenAPI : `http://localhost:8000/docs`. Console MinIO : `http://localhost:9001`.

⚠️ **Ports par défaut : 8000, 9000, 9001, 5432.** Sur cette machine ils sont souvent déjà pris
par d'autres stacks. Vérifier avec `ss -ltn` avant de lancer, et décaler via un
`docker-compose.override.yml` en utilisant `ports: !override [...]` (une simple redéfinition de
`ports:` **fusionne** les listes au lieu de les remplacer, et le bind échoue).

### Bootstrap admin

Le **premier** `POST /api/auth/register` crée un admin. Les suivants sont des users normaux.
La réponse de `register` imbrique les jetons sous `tokens` (`{user, tokens:{access_token, refresh_token}}`)
alors que `login` et `refresh` les renvoient **à plat**. Ne pas confondre les deux formes.

### Modules `app/`

`auth` · `games` · `cards` (+`image`) · `nodes` (+`analyzer`) · `public` · `admin_users` ·
`codes` · `duels` · `user_games` (+`refill` vies) · `sessions_history` · `unlocked_cards` ·
`played_nodes` · `stars` (+`regen`) · `collective` · `leaderboard` · `mail` · `storage` ·
`site` (contenu éditable de la vitrine : `GET /api/public/site/accueil`, `GET|PUT /api/admin/site/accueil`,
`POST /api/admin/site/images` ; document JSONB unique validé par Pydantic, clés inconnues refusées).

Il n'y a **pas** de module `app/play/` : la migration `0004_reset_play_extend_users` a supprimé
`game_sessions`/`session_attempts` (modèle de gameplay abandonné). Le vrai gameplay passe par
`user_games` + `sessions_history` (`/api/me/sessions`). La section « Play » du README backend
est obsolète sur ce point.

### Dependances figees

`requirements.lock.txt` fige les versions installees dans l'image ; le Dockerfile
n'installe que lui. `pyproject.toml` declare, le lock fige. L'ancien `pip-compile`
au build rendait chaque image differente et, le 2026-10-18, ne terminait plus
(99 % CPU) : le deploiement etait bloque par un calcul. Mise a jour volontaire :
`pip-compile --upgrade --output-file requirements.lock.txt pyproject.toml`.

### Stockage des cartes

L'abstraction `CardStorage` (`app/storage/base.py`) a deux implémentations, choisies par
`STORAGE_BACKEND` :

- `local` → filesystem, servi par `GET /api/cards/file/{key}` (protégé contre le path traversal)
- `s3` → MinIO/AWS/R2 via aioboto3, URL directe vers le bucket

Le reste du code ne manipule qu'un `object_key` opaque. Layout : `<game_id>/<uuid>.jpg`.

Pipeline d'upload (`POST /api/games/{gid}/cards`, multipart) :
1. lecture bornée à `MAX_UPLOAD_BYTES` → 413 au-delà
2. `validate_and_process` : MIME réel par **magic bytes** (le `Content-Type` client n'est pas
   cru), conversion RGB, EXIF supprimé, resize `IMAGE_MAX_DIMENSION`, ré-encodage JPEG q85 → 400 si invalide
3. upload storage
4. INSERT DB ; **si l'INSERT échoue, le fichier est supprimé** (transaction logique)

Au DELETE, l'ordre est inverse : DB d'abord, puis fichier (un orphelin vaut mieux qu'une carte fantôme).

### Contrainte structurante en base

Sur `nodes` : `(emettrice_id IS NULL) = (parent_node_id IS NOT NULL)`.
Un nœud est **soit** une racine avec émettrice explicite, **soit** un enfant qui hérite
l'émettrice de son parent. Jamais les deux, jamais aucun.

---

## 4. Apps Flutter

Même architecture dans les deux : `core/` · `domain/` (entities, repositories, usecases) ·
`data/` (models, datasources, repositories impl) · `presentation/`. État via **Riverpod**.

### Le commutateur de backend

Les deux apps ont un `lib/core/api/api_config.dart` :

```dart
enum ApiMode { fake, supabase, fastapi }   // 'fake' seulement côté admin
static const ApiMode mode = ApiMode.fastapi;
static const String baseUrl = String.fromEnvironment(
  'API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');
```

`ApiConfig.baseUrl` est la **source unique de vérité** : aucun datasource ne doit contenir
d'URL en dur. Le code est en dual-mode (`if (ApiConfig.isFastApi) … else …`) pour garder le
chemin Supabase comme repli tant que la bascule n'est pas validée.

`DioClient` (les deux apps) : intercepteur qui injecte `Authorization: Bearer`, et sur 401
tente un `/api/auth/refresh` puis rejoue la requête. `extra: {'noAuth': true}` pour les
endpoints publics, `{'noRetry': true}` pour couper la boucle de refresh.

### Lancer

```bash
# App joueur — entrypoint NON standard
cd trialgo && flutter run -t lib/main_wireframe.dart

# Studio admin
cd ok_trialgo_admin && flutter run

# Avec un backend distant
flutter run --dart-define=API_BASE_URL=https://api.trialgo.io
```

`flutter analyze` doit rester propre (seuls des `info` de lint sont tolérés).

### App joueur — points d'attention

- Le gameplay est **côté client** : `graph_sync_service` télécharge cartes + nœuds, puis
  `GenerateGameQuestionUseCase` fabrique les questions localement à partir de `GraphCardEntity`.
  Conséquence assumée : `GET /api/games/{gid}/nodes` est ouvert à tout utilisateur authentifié
  (il révèle les réponses). Ne pas le « corriger » en admin-only sans repenser le gameplay.
- `GraphCardEntity.imageUrl` accepte déjà une URL absolue (`startsWith('http')`) et ne
  reconstruit un préfixe Supabase que pour un chemin relatif.
- **Supabase n'est plus initialisé au démarrage** en mode `fastapi` : `main()` appelle
  `initSupabaseSiNecessaire()`, qui ne fait rien hors du mode `supabase`. Le getter global
  `supabase` lève alors une `StateError` explicite — l'atteindre signale un chemin non migré,
  pas une situation normale. `test/demarrage_sans_supabase_test.dart` verrouille ce contrat.
- L'identité de l'utilisateur connecté passe par `SessionUtilisateur` (`lib/core/session/`),
  qui répond dans les deux modes : cache mémoire alimenté par `TAuthGate` et `TAuthPage` en
  `fastapi`, délégation au SDK en `supabase`. Tout besoin **synchrone** d'identité
  (`AdminConstants.isAdmin()`, clé d'onboarding) doit passer par lui, jamais par
  `supabase.auth.currentUser`.
- `t_mock_data.dart` sert de jeu de données de démonstration (`picsum.photos`) — ce n'est pas
  du code mort, plusieurs écrans wireframe s'appuient dessus.

---

## 5. Conventions du projet

- **Tout est commenté en détail, en français, style livre pédagogique.** Chaque fichier commence
  par un bandeau `FICHIER / ROLE`, et les blocs non triviaux expliquent le *pourquoi*, pas
  seulement le *quoi*. Respecter cette densité : c'est une contrainte explicite du projet, pas
  du bruit.
- Le code Python et les commentaires Dart sont écrits **sans accents** (héritage de contraintes
  d'encodage). Les chaînes destinées à l'utilisateur final, elles, sont accentuées normalement.
- Vérifier soi-même dans le code/la config avant de poser une question à l'utilisateur.

---

## 6. Déploiement

**`DEPLOIEMENT_COMPLET.md` (racine) est le guide de référence** : du serveur nu à l'APK
téléchargeable, en passant par l'utilisateur système, Docker, le pare-feu, le DNS, les
trois vhosts nginx, le TLS, le contenu du jeu et les trois façades. Les deux documents du
backend restent utiles : `RESSOURCES_MUTUALISEES.md` argumente ce qu'on partage avec le
serveur hôte, `DEPLOIEMENT.md` couvre la variante sur machine dédiée.

### Topologie retenue

Domaine `mixalgo.com` :

| Hôte | Sert | Servi par |
|---|---|---|
| `mixalgo.com` | vitrine | `vitrine/`, fichiers statiques |
| `api.mixalgo.com` | API FastAPI | Caddy → `api:8000` |
| `api.mixalgo.com/files/*` | images des cartes | Caddy → `minio:9000` (préfixe retiré) |
| `dashboard.mixalgo.com` | studio admin (Flutter web) | Caddy → `/srv/dashboard` |

Les images passent par un **chemin** du domaine API plutôt que par un sous-domaine dédié :
un enregistrement DNS et un certificat de moins. Aucune collision possible, l'API n'expose que
`/api/*`, `/healthz`, `/docs` et `/openapi.json`. Pour basculer plus tard vers
`files.mixalgo.com`, une seule variable change (`S3_PUBLIC_ENDPOINT_URL`) plus le bloc Caddy.

### Fichiers concernés

- `ok_trialgo_backend/docker-compose.prod.yml` — Postgres et MinIO **sans port publié**,
  Caddy seul exposé sur 80/443
- `ok_trialgo_backend/docker/Caddyfile` — TLS automatique, routage, en-têtes de sécurité
- `ok_trialgo_backend/.env.production.example` — gabarit renseigné pour `mixalgo.com`
- `ok_trialgo_backend/app/core/startup_checks.py` — contrôles au boot

### Séquence

```bash
# 1. DNS : api.mixalgo.com et dashboard.mixalgo.com → IP du serveur, ports 80/443 ouverts

# 2. Backend
cd ok_trialgo_backend
cp .env.production.example .env        # renseigner les <chevrons> restants
docker compose -f docker-compose.prod.yml up -d --build
docker compose -f docker-compose.prod.yml exec api alembic upgrade head
docker compose -f docker-compose.prod.yml logs api | grep -A20 'CONFIGURATION INCOMPLETE'
#    ^ doit ne rien renvoyer. Sinon, corriger le .env et redémarrer.

# 3. Premier admin (le tout premier register devient admin)
curl -X POST https://api.mixalgo.com/api/auth/register \
  -H 'Content-Type: application/json' \
  -d '{"email":"...","password":"..."}'

# 4. Studio admin en web
cd ok_trialgo_admin && flutter build web --release
cp -r build/web/* ../ok_trialgo_backend/docker/dashboard/

# 5. APK release. Le -t est OBLIGATOIRE : l'app joueur n'a pas de lib/main.dart,
#    et sans lui la compilation echoue sur "Target file not found".
#    L'URL de prod est le defaut en release, --dart-define facultatif.
cd trialgo && flutter build appbundle --release -t lib/main_wireframe.dart
cd ok_trialgo_admin && flutter build apk --release

# 6. Sauvegardes : premiere execution manuelle, puis cron quotidien
cd ok_trialgo_backend && ./scripts/backup.sh
crontab -e   # 15 3 * * * cd /srv/trialgo/ok_trialgo_backend && ./scripts/backup.sh >> /var/log/trialgo-backup.log 2>&1
```

### Variante nginx — quand le serveur en héberge déjà d'autres

**La procédure complète depuis un serveur vierge est dans `ok_trialgo_backend/DEPLOIEMENT.md`** :
accès SSH, Docker, pare-feu, génération des secrets, TLS, premier admin, sauvegardes et
vérifications finales. Ce qui suit n'en explique que les choix d'architecture.


`docker-compose.prod.yml` embarque Caddy, qui prend 80/443 et gère seul ses certificats.
C'est le chemin le plus court **sur une machine dédiée**. Le serveur retenu (`169.58.139.73`)
n'en est pas une : nginx 1.24 y sert déjà d'autres sites en Let's Encrypt. Deux serveurs ne
peuvent pas écouter sur les mêmes ports, et on ne débranche pas de la production pour installer
le nouveau.

TRIALGO se met donc **derrière** le nginx existant :

```
Internet ─ nginx (hôte, 443, TLS)
             ├─ api.mixalgo.com        → 127.0.0.1:8000   API
             ├─ api.mixalgo.com/files/ → 127.0.0.1:9000   MinIO
             └─ dashboard.mixalgo.com  → /srv/dashboard   fichiers
```

```bash
docker compose -f docker-compose.prod.yml -f docker-compose.nginx.yml up -d --build
```

La surcouche ne redéfinit que ce qui change : elle neutralise Caddy (via un `profiles` jamais
activé — on ne peut pas *supprimer* un service hérité) et publie les ports **sur la boucle
locale uniquement**.

**`127.0.0.1:` n'est pas décoratif.** Sans ce préfixe, Docker ouvre le port sur toutes les
interfaces *et* écrit une règle iptables qui court-circuite ufw : le pare-feu affiche
`8000 DENY` pendant que le port répond au monde entier. L'API serait joignable en clair sur
`http://<ip>:8000` hors de tout contrôle de nginx, et MinIO avec elle sur 9000, console
comprise. Docker ne prévient pas.

Vhosts dans `docker/nginx/`, à copier dans `/etc/nginx/sites-available/`, lier dans
`sites-enabled/`, puis `certbot --nginx -d api.mixalgo.com -d dashboard.mixalgo.com`
(certbot écrit lui-même les directives `ssl_*` et la redirection 80→443 ; ne pas les poser à
la main, il les réécrirait au renouvellement).

Trois traductions du Caddyfile qui ne vont pas de soi :

| Point | Caddy | nginx |
|---|---|---|
| Retrait du préfixe `/files` | `uri strip_prefix /files` | **barre finale** de `proxy_pass http://127.0.0.1:9000/;` |
| Lecture seule sur `/files` | `method GET HEAD` + `respond 405` | `if ($request_method !~ ^(GET\|HEAD)$) { return 405; }` |
| Taille des téléversements | illimitée par défaut | **`client_max_body_size 6m;`** |

Le troisième est le piège coûteux : **nginx plafonne par défaut à 1 Mo** alors que l'API accepte
5 Mo. Sans cette directive, toute carte entre 1 et 5 Mo est rejetée par un 413 que l'API n'a
jamais émis, absent de ses journaux, affiché tel quel par le studio. La valeur est au-dessus de
`MAX_UPLOAD_BYTES` pour que ce soit l'API qui refuse, avec son message.

**`TRUST_PROXY_HEADERS=true` est obligatoire dans le `.env` de production.** `startup_checks.py`
le signale déjà (contrôle 8). `$proxy_add_x_forwarded_for` **ajoute** l'IP du client à la valeur
reçue au lieu de la remplacer : le dernier maillon est celui écrit par nginx, le seul digne de
confiance — même sémantique que Caddy, contre laquelle `app/core/rate_limit.py` a été écrit.
Sans ce réglage l'API voit tout venir de `127.0.0.1` et compte dans un unique seau partagé : le
premier utilisateur actif bloque tous les autres.

Piège nginx dans le vhost du studio : **un `add_header` dans un `location` annule ceux du niveau
serveur** — ils se remplacent, ils ne s'ajoutent pas. HSTS et `nosniff` sont donc répétés dans
les blocs qui posent un `Cache-Control`, sans quoi `index.html` — la toute première réponse reçue
par un visiteur — serait servi sans protection pendant que le reste du site les porte.

**Vérifié** en montant un nginx réel devant la stack : `/healthz` relayé, image servie en 200
`image/jpeg` via `/files/` (préfixe retiré), `POST` et `DELETE` sur `/files/` en 405, inventaire
du bucket en 403, route API inconnue en 404 de FastAPI, HSTS et `nosniff` présents, 2 Mo
téléversés sans encombre et 8 Mo refusés en 413 — et surtout **14 tentatives de connexion
annonçant chacune une IP différente bloquées dès la 11ᵉ** : l'usurpation de `X-Forwarded-For` ne
contourne pas le limiteur.

### Contrôles au démarrage

`app/core/startup_checks.py` inspecte la configuration au boot et journalise un bloc
`CRITICAL` par valeur restée en mode développement : secrets d'exemple, URL locales,
CORS purement local, Brevo absent. **Ces contrôles avertissent, ils ne bloquent pas** —
bloquer casserait le dev local et la CI. Lire les logs du premier démarrage.

Le piège que ces contrôles adressent : `S3_PUBLIC_ENDPOINT_URL` est recopiée telle quelle dans
chaque `image_url` renvoyée aux clients. Restée sur `localhost`, l'API répond 200 partout,
les logs serveur sont vides, et toutes les cartes s'affichent cassées sur mobile.

### Sauvegardes — `scripts/backup.sh` et `scripts/restore.sh`

Un `docker compose down -v` malheureux efface comptes, codes vendus, parties et images.
Le code se reconstruit depuis git ; une carte photographiée et découpée à la main, non.

```bash
cd ok_trialgo_backend
./scripts/backup.sh                       # base + images
./scripts/restore.sh                      # liste les sauvegardes disponibles
./scripts/restore.sh <dump>               # restaure (demande confirmation)
```

Destination par défaut `/var/backups/trialgo`, surchargeable par `TRIALGO_BACKUP_DIR`.
En dev, ajouter `TRIALGO_COMPOSE_FILE=docker-compose.yml`.

En cron :

```
15 3 * * * cd /srv/trialgo/ok_trialgo_backend && ./scripts/backup.sh >> /var/log/trialgo-backup.log 2>&1
```

**Ni l'un ni l'autre ne copie les volumes Docker.** Copier `pg_data` pendant que Postgres écrit
donne une archive incohérente qui se restaure sans erreur visible — `pg_dump -Fc` prend un
instantané transactionnel. Et `minio_data` contient l'inventaire interne du serveur, lié à sa
version : on sauvegarde le **contenu** du bucket (`mc mirror`), qui se remet dans n'importe
quel S3.

**L'ordre est base d'abord, images ensuite.** Les deux moitiés ne sont pas prises au même
instant ; une carte téléversée entre les deux tombe forcément d'un côté. Dans ce sens elle est
un fichier orphelin — invisible, inoffensif. Dans l'autre, la base référencerait un fichier
absent et la carte s'afficherait cassée. C'est le même arbitrage qu'à la suppression d'une carte
dans l'API, appliqué à l'envers du temps.

**Les images sont cumulatives, pas datées.** Un dump horodaté par exécution, mais un seul
dossier `objects/` où rien n'est jamais supprimé (`mc mirror` sans `--remove`). Les clés sont des
UUID et le contenu est immuable : une copie par jour dupliquerait des gigaoctets à l'identique.
Et ne rien supprimer rend récupérable une carte effacée par erreur dans le studio, des mois
après. Seuls les dumps sont purgés (`TRIALGO_BACKUP_RETENTION`, 30 jours).

Le script relit la table des matières de chaque dump avec `pg_restore --list` avant de le
déclarer bon : un dump tronqué par un disque plein ne provoque **aucune** erreur — la
redirection réussit, `pg_dump` meurt en silence de l'autre côté du tube. Un manifeste `.txt`
accompagne chaque dump (date, tailles, nombre d'images, version Alembic) pour choisir quoi
restaurer sans ouvrir les archives.

`restore.sh` est le seul script du dépôt capable de détruire des données de production :
`pg_restore --clean` supprime les tables avant de les recréer, tout ce qui est postérieur au
dump disparaît. D'où la confirmation à taper en toutes lettres, et `--single-transaction` —
une restauration à moitié appliquée est pire que pas de restauration.

Après restauration, réaligner le schéma : le dump porte la version Alembic de son époque, plus
ancienne que le code déployé.

```bash
docker compose -f docker-compose.prod.yml exec api alembic upgrade head
```

**Deux choses que ces scripts ne font pas, et qui restent à faire à la main :**

1. **Sortir les sauvegardes de la machine.** Un dossier sur le serveur meurt avec le serveur.
   `rclone sync /var/backups/trialgo distant:trialgo-backups` après le cron, ou un montage NAS.
2. **Sauvegarder le `.env`,** hors dépôt et chiffré. Il n'est pas dans le miroir : c'est un
   fichier de secrets, il n'a rien à faire à côté d'un dump en clair. Le perdre ne détruit pas
   les données mais rend le volume Postgres inutilisable (mot de passe) et invalide tous les
   jetons émis (`JWT_SECRET`). Même règle que le keystore Android.

**Vérifié sur la stack de dev** : dump relu, restauration dans une base jetable (comptes, jeux,
cartes, nœuds et codes retrouvés à l'identique, une ligne insérée après la sauvegarde bien
absente), `object_key` de chaque carte confronté au miroir — zéro fichier manquant — et second
passage à 0 octet retransféré. Le chemin destructeur de `restore.sh` sur une base **vivante**
n'a volontairement pas été exercé.

### Signature Android

Les deux apps lisent `android/key.properties` (hors dépôt, voir `key.properties.example`).
Si le fichier est absent, le build retombe sur la clé de debug **avec un avertissement Gradle** —
pratique pour un `flutter run --release` local, mais ce binaire n'est pas publiable.
Perdre le keystore ou son mot de passe interdit définitivement toute mise à jour Play Store :
en garder une sauvegarde chiffrée hors du poste de développement.

---

## 7. Alignement des flux (fait)

Les endpoints suivants existaient sans aucun appelant. Ils sont maintenant branchés :

| Endpoint | Consommateur | Détail |
|---|---|---|
| `POST/GET /api/me/played-nodes` | app joueur | `PlayedNodesTracker` (data/services). Amorçage dans `TGraphLoadingPage` via `seedPlayedKeys`, notification via le callback `onNodePlayed` du usecase |
| `POST /api/games/{gid}/verify-collective` | app joueur | `CollectiveVerifier` (data/services). Serveur d'abord, repli local en cas de panne |
| `GET/POST/PATCH/DELETE /api/admin/codes` | studio admin | `CodesPage` + génération par lot |
| `GET/POST/PATCH /api/admin/users` | studio admin | `UsersPage` |

**Le tracking anti-doublon est devenu une préférence, plus une condition d'arrêt.**
Avant, une table épuisée faisait renvoyer `null` à `GenerateGameQuestionUseCase`, ce que
`t_game_page` traduit par une fin de partie sèche. Les clés étant désormais persistées et
relues au démarrage, l'épuisement serait devenu définitif — le niveau ne serait plus jamais
jouable. Une table épuisée repioche donc dans la table complète. `null` n'est renvoyé que
pour une table réellement vide.

**Les deux couches restent séparées.** `GenerateGameQuestionUseCase` et
`VerifyTrioCardsUseCase` sont dans `domain/` : ils ne connaissent ni Dio ni `ApiConfig`. Le
branchement passe par un callback injecté depuis `graph_provider`. C'est aussi ce qui rend
ces usecases testables sans faux client HTTP.

**Deep-link : `ApiConfig.linkDomain`.** Le host accepté pour un lien `https` est une
constante (`mixalgo.com`, surchargeable par `--dart-define=APP_LINK_DOMAIN`), pas une
dérivation de `baseUrl` — `baseUrl` vaut `10.0.2.2` en debug, d'où aucun domaine
exploitable. L'ancien test `host.contains('trialgo')` rejetait silencieusement tous les
liens de production.

**Manifeste Android.** Un `--` dans un commentaire XML est interdit par la spécification et
rendait `android/app/src/main/AndroidManifest.xml` impossible à parser : le build release
échouait sur `processReleaseMainManifest`. Corrigé, et la présence de `INTERNET` dans le
manifeste fusionné de release est vérifiée.

---

### Bugs trouves en integration et corriges

Le passage sur stack reelle a mis au jour trois defauts qu'aucune relecture n'avait vus.

**`POST /api/me/played-nodes` et `POST /api/me/unlocked-cards` repondaient 500 au rejeu**,
alors que les deux sont documentes comme idempotents. La cause n'etait pas le conflit UNIQUE,
correctement rattrape, mais le `await db.rollback()` du bloc `except` : il **expire tous les
objets de la session**, y compris le `user` injecte par la dependance. La ligne suivante lisait
`user.id`, declenchant un rechargement paresseux depuis un acces d'attribut synchrone, d'ou un
`MissingGreenlet` transforme en 500. Les deux routes utilisent desormais
`INSERT ... ON CONFLICT DO NOTHING` (PostgreSQL), ce que leur documentation promettait deja :
plus de commit en echec, donc plus de rollback, donc plus d'objet expire. Le mode de
defaillance disparait au lieu d'etre rattrape. Motif a surveiller ailleurs : **ne jamais lire
un attribut ORM apres un rollback** — capturer les valeurs avant.

**Le bucket MinIO exposait son inventaire a tout le monde.** `mc anonymous set download`, malgre
son nom, installe `s3:ListBucket` en plus de `s3:GetObject`. Un simple
`curl https://api.mixalgo.com/files/trialgo-cards/` renvoyait le XML de toutes les cles, de tous
les jeux — soit le catalogue complet des cartes, aspirable sans authentification. Remplace par
`docker/init-bucket.sh`, qui pose une politique explicite limitee a `s3:GetObject`. Les URL
connues fonctionnent toujours, l'inventaire repond 403. Les cles etant des UUID v4, elles ne se
devinent pas.

**Le manifeste Android etait invalide.** Un `--` dans un commentaire XML, interdit par la
specification : `flutter build apk --release` echouait sur `processReleaseMainManifest`.

**Un cable reutilise produisait des trios a deux cartes.** La combinatoire D1->D5 n'avait
jamais tourne au-dela de D2, faute de contenu en base. Un test sur une chaine de 5 noeuds
synthetiques confirme les comptes (1/5/14/27/44 tables), l'appartenance de R_k a tout trio et
l'exclusion des noeuds natifs — mais **la regle |T| = 3 n'etait pas implementee**. Une carte
etant neutre, rien n'interdit qu'un meme cable serve dans deux noeuds d'une chaine, et un vrai
jeu en contiendra forcement. Deux slots pointaient alors la meme carte, et
`generate_logical_nodes_usecase` emettait un trio de deux images : le joueur voyait la meme
carte deux fois parmi les trois — ou devait deviner une carte deja visible a l'ecran. Une
chaine qui reutilise une carte produit desormais moins de `MaxTrios(Dk)` trios ; la
distribution en tables l'absorbait deja. Verrouille par `test/combinatoire_distances_test.dart`.

### Durcissements

- Caddy ne transmet plus que `GET` et `HEAD` sur `/files/*` ; les autres methodes recoivent 405
  sans atteindre MinIO. La politique du bucket les refuse deja, mais elle se change par
  inadvertance.
- `startup_checks.py` detecte une barre oblique finale sur `S3_PUBLIC_ENDPOINT_URL` :
  `public_url()` concatene sans normaliser, et un double separateur donne des images en 404
  pendant que tout le reste fonctionne.

### Pages de rebond des courriels

`app/links/` sert deux pages HTML **hors du prefixe `/api`** (elles n'apparaissent donc pas
dans OpenAPI) :

| Page | Comportement |
|---|---|
| `GET /reset-password?token=` | Bascule vers `trialgo://reset-password?token=`, avec bouton manuel de repli. **Ne consomme pas le jeton** : un aspirateur de liens le brulerait avant le clic |
| `GET /confirm-email?token=` | **Consomme** le jeton et affiche le resultat. Confirmer ne demande aucune saisie, le clic *est* l'action |

Les deux liens des courriels sont desormais batis sur **`PUBLIC_BASE_URL`** et non plus sur
`APP_FRONTEND_URL` : ces pages sont servies par l'API, seule brique de la topologie capable
d'executer du code. Le studio est un binaire Flutter web sans routes serveur — y pointer menait
a sa page de connexion, et **la reinitialisation de mot de passe etait donc inutilisable sans
qu'aucune erreur ne le signale.** `APP_FRONTEND_URL` continue de servir aux liens de navigation
(classement, jeu), ce qui reste correct.

Le schema applicatif vient de `APP_DEEP_LINK_SCHEME` (defaut `trialgo`), a garder aligne avec
`deep_link_service.dart` et les manifestes.

En mode DRY-RUN (`BREVO_API_KEY` vide), `app/mail/client.py` journalise aussi les liens porteurs
de jeton — sans quoi ces deux parcours sont **intestables en local** : le courriel ne part pas et
la base ne stocke que le condensat du jeton. Ce branchement ne s'execute jamais en production.

### Stockage des jetons cote studio : pas de `flutter_secure_storage` sur le web

`TokenStorage` utilise `flutter_secure_storage` sur mobile (Keystore / Keychain, protection
reelle) et **`SharedPreferences` sur le web**. Deux raisons :

1. **Fiabilite** — les operations du plugin sur le web ne se terminaient pas toujours : ni
   resultat, ni erreur, la `Future` restait en attente. Le studio se figeait sur « Chargement de
   votre session », indefiniment, sans message et sans autre recours que vider le stockage du
   navigateur. **Constate sur le build web destine a `dashboard.mixalgo.com` : apres la premiere
   connexion, toute reprise de session etait impossible.**
2. **Fond** — sur le web ce chiffrement ne protege de rien : la cle est rangee dans le meme
   `localStorage`, a cote des valeurs. Toute faille XSS lit les deux. On payait en fiabilite une
   securite qui n'existait pas.

Toutes les operations sont bornees par un delai : lire un jeton est une commodite, jamais une
raison de figer l'application. `HttpAuthRepository` a par ailleurs recu un `catch` general —
sans lui, toute exception hors `DioException` laissait l'etat sur `loading` pour toujours.

### Piege d'exploitation : `docker compose restart` ne relit pas le `.env`

`restart` redemarre le processus dans le conteneur existant, avec la configuration deja
resolue. Modifier `.env` puis `restart` ne change **rien** : il faut recreer le conteneur.

```bash
docker compose up -d api      # relit env_file
docker compose restart api    # NE le relit PAS
```

Le symptome est deroutant : le fichier contient la bonne valeur, l'API se comporte comme si
elle n'existait pas. Verifier avec
`docker compose exec api python -c "from app.config import settings; print(settings.X)"`.

### Defauts trouves en pilotant l'app joueur

**Le nom du deck et le nombre de cartes etaient ecrits en dur** dans `t_game_mode_page.dart` :
"Deck Savane" et "50 cartes", reliquats de maquette restes visibles en production. Un joueur
ayant active un autre jeu lisait le mauvais nom. Ils viennent desormais de la liste des jeux
actives du joueur et du catalogue reellement telecharge.

**Le bouton retour de cette meme page menait a un ecran blanc definitif.**
`TGraphLoadingPage` y navigue par `pushReplacement` : la page devient la SEULE route de la
pile, et `pop()` la vidait. L'application se retrouvait entierement blanche, sans aucun moyen
d'en sortir autrement qu'en la relancant. Le bouton n'est affiche que si `Navigator.canPop()`
— quand cette page est le point d'entree, une fleche retour n'a de toute facon aucun sens.

**`TokenStorage` de l'app joueur** a recu le meme traitement que celui du studio : chemin web
distinct, et surtout un delai maximal sur toutes les operations, y compris sur mobile. Lire un
jeton est une commodite, jamais une raison de figer un jeu.

### Ce qui a ete valide sur stack reelle

Auth (premier inscrit admin, jetons imbriques au register et a plat au login, refresh) ·
CRUD jeux · upload d'images (magic bytes, 413, 401, 403, EXIF retire, resize 1024, cache
immutable) · graphe (racine, chainage, XOR emettrice/parent) · analyzer · codes d'activation
(creation, doublon 409, activation joueur, reset SAV) · comptes (promotion, garde-fous dernier
admin) · played-nodes · verify-collective (emettrice heritee du parent) · sessions (vies
decrementees par le serveur) · etoiles · classement · endpoints publics ·
**routage Caddy complet, topologie de production**.

Et **le studio web pilote dans un navigateur reel** contre cette stack : connexion, reprise de
session apres rechargement, liste des jeux, ecran des codes (generation par lot de 5 codes
verifies en base), ecran des comptes (garde-fou « dernier admin actif » remonte tel quel par le
serveur), wizard, et affichage des images de cartes servies par MinIO.

Et **l'app joueur pilotee dans un navigateur reel**, parcours complet : connexion, activation
d'un code cree depuis le studio, chargement du graphe, onboarding, choix du mode, carte de
quete, **une partie entiere jouee** (questions generees en local depuis le graphe, images
servies par MinIO, `played-nodes` persistes en cours de partie, `POST /me/sessions` a la fin,
vies decrementees par le serveur), ecran de resultat, retour a l'accueil avec l'historique, et
**mode collectif verifie contre `/verify-collective`** (« Trio D1 valide ! Lion · Miroir ·
Reflet », libelles resolus par le serveur).

Non exerce : **l'import de cartes par lot**. Le declencher ouvre le selecteur de fichiers natif,
qui bloque l'automatisation du navigateur. La chaine d'upload sous-jacente est prouvee par
ailleurs, et la deduction de libelle a ses tests unitaires.

---

### Vitrine « l'image d'abord » et contenu editable (octobre 2026)

- `vitrine/` refondue : illustrations ORIGINALES sans cadre (`assets/originaux/`,
  rapatriees par `vitrine/outils/recuperer_originaux.py` depuis le jeu « MixAlgo
  Puzzle 1 » en production), partie de demonstration jouable sur dix vrais trios du
  referentiel, curseur neon, tiroir, visionneuse. Styles sortis dans
  `styles/vitrine.css` (le vhost nginx a un bloc `/styles/`). Voir `vitrine/README.md`.
- Module backend `site` + migration `0011` : `GET /api/public/site/accueil`,
  `GET|PUT /api/admin/site/accueil`, `POST /api/admin/site/images`. Document JSON
  unique, `extra="forbid"`, images http(s) seulement.
- Studio : ecran « Vitrine du site » (icone vitrine dans la barre du hub) pour
  editer textes et galerie. Les 3 premieres images = eventail du hero.

### Studio : deux defauts corriges

- Les bandeaux horizontaux de cartes (etape Fusions) ne defilaient ni a la souris
  ni a la molette sur le web : les cartes au-dela de l'ecran etaient inatteignables.
  Widget `HorizontalStrip` (barre visible, glisser souris, molette).
- L'apercu de l'arbre n'affichait que la premiere racine : `graphview`
  (BuchheimWalker) ne part que du premier noeud sans parent. Une racine virtuelle
  rattache toutes les D1, et le graphe est cadre en entier a l'ouverture.

### Vitrine : trios defilants et images zone par zone ; app joueur sur TV (novembre 2026)

Demandes du client (voir `MixAlgo/NOTES.md`).

- **Document `site/accueil` etendu** : `trios` (vraies fusions, 30 max),
  `defilement_ms` (500..20000), `bandeau` (40 max), `collectif` (3 max), en plus
  de `galerie`. Pas de migration (JSONB). **Deployer le backend AVANT le studio** :
  `extra="forbid"` refuserait en 422 les nouvelles cles envoyees a un ancien API.
- **Studio** : section « Trios du haut de page » qui propose les **noeuds** d'un jeu
  (emettrice d'un enfant = receptrice du parent), reglage de cadence, et une section
  par zone d'images. Teste par `test/contenu_vitrine_test.dart`.
- **Vitrine** : les trios defilent dans l'eventail (1 s par defaut), alimentent la
  regle et la partie de demo. Bloc « Installer sur une television » + `/tv` et `/apk`
  dans le vhost nginx. Voir `vitrine/README.md`.
- **App joueur sur Android TV** :
  - manifeste : `LEANBACK_LAUNCHER` (sans lui l'app installee n'apparait PAS sur
    l'accueil de la TV), `android:banner` (`res/drawable-xhdpi/tv_banner.png`,
    genere par `outils/generer_banniere_tv.py`), `touchscreen` et `leanback`
    non requis (sinon le Play Store exclut toutes les TV) ;
  - `widgets/core/tv_focusable.dart` : focus + OK/Entree/select + anneau cyan
    (visible seulement en mode clavier/telecommande, jamais au doigt). Branche dans
    `AppButton`, `AppChip`, `AppCard` et les zones `GestureDetector` des ecrans ;
  - page de jeu : cartes de choix focusables (autofocus de la premiere a chaque
    question), `PopScope` (Retour = dialogue de sortie, plus de partie perdue),
    mise en page **paysage** (trio a gauche, grille a droite) au-dela de 720 points ;
  - `widgets/core/contenu_large.dart` : colonne centree a 720 points max sur les
    ecrans larges, via `PageScaffold`. Sans effet sur telephone.
  - Verrouille par `test/telecommande_tv_test.dart`.
  - Non fait : vue plein ecran d'une carte a la telecommande (double tap seulement),
    scan QR du mode collectif (pas de camera : la saisie du numero reste).

### Jouer sur ordinateur : `mixalgo.com/jouer` (décembre 2026)

- L'app joueur est **aussi** servie en Flutter web sur `https://mixalgo.com/jouer/`
  (bloc `/jouer/` du vhost `docker/nginx/mixalgo.com.conf`, fichiers dans
  `/srv/vitrine/jouer/`). Sous `mixalgo.com` et non sur un sous-domaine : l'API
  (`CORS_ALLOWED_ORIGINS`) et le bucket acceptent déjà cette origine.
- Construction : `cd trialgo && flutter build web --release -t lib/main_wireframe.dart
  --base-href /jouer/ --dart-define=API_BASE_URL=https://api.mixalgo.com`, puis
  `rsync -a --delete build/web/ <serveur>:/srv/vitrine/jouer/`. Le `--base-href` est
  obligatoire : sans lui, l'app cherche ses fichiers à la racine de la vitrine.
- **Sur le web, le jeu suit le compte, pas l'appareil** (décision Algomaat, option 3) :
  une activation dont le `device_id` commence par `web-` (repli de `getDeviceId()`) ne lie
  aucun appareil et ne consomme aucun changement (`app/codes/routes.py`). Rappel : un
  joueur déjà connecté n'a de toute façon jamais à ressaisir son code, `TAuthGate` ouvre
  directement le jeu sélectionné du compte.
- Vitrine : bouton « Jouer dans le navigateur », passé en bouton principal sur ordinateur.
- Icônes web et visuels Play Store : `python3 outils/generer_visuels.py`.
- **Dossier `playstore/`** : fiche, visuels, sécurité des données, classification, projet de
  politique de confidentialité, `construire-aab.sh`. Voir son README : **trois points
  bloquent la publication** (suppression de compte inexistante, politique à compléter et
  publier, captures à faire).
- Tests backend sans réseau vers PyPI : `TRIALGO_TESTS_SANS_BUILD=1 ./scripts/tests.sh`
  réutilise les images déjà construites (le code est monté, pas copié).

### Conformité Google Play et cohérence (décembre 2026)

- **Suppression de compte** (exigée par Google) : `POST /api/auth/delete-account` (mot de
  passe redemandé), page web `GET|POST /supprimer-mon-compte` (servie par l'API,
  `mixalgo.com/supprimer-mon-compte` y redirige), bouton dans les Paramètres de l'app. Logique
  unique dans `app/auth/suppression.py` : cascades SQL, **code d'activation remis à neuf**
  (l'acheteur peut le réutiliser), refus pour le dernier admin actif.
- **Désabonnement** : les récapitulatifs de partie et annonces de jeu partaient sans aucun
  moyen de les arrêter (pas d'écran de préférences). Lien signé HMAC en pied de ces
  courriels → `GET /desabonnement` (affiche) puis `POST` (désabonne), voir
  `app/mail/desabonnement.py`.
- **Liens des courriels joueurs** : ils menaient au STUDIO (`APP_FRONTEND_URL`). Nouveau
  réglage `JOUER_URL` (défaut `https://mixalgo.com/jouer/`) ; `APP_FRONTEND_URL` ne sert plus
  qu'au courriel « administrateur ». `CONTACT_EMAIL` (défaut `contact@mixalgo.com`) remplace
  les « répondez à ce courriel » envoyés depuis un noreply.
- Courriels et pages de l'API : nom **MIXALGO** et accents (ils portaient encore TRIALGO).
- Réinitialisation sur PC : la page propose « continuer dans le navigateur »
  (`/jouer/reset-password?token=`). `DeepLinkService` attend désormais que le Navigator
  existe : au démarrage à froid, le lien était perdu sans bruit (vrai aussi sur Android).
- Page légale de l'app réécrite : elle annonçait une « société TRIALGO », des adresses
  `@trialgo.com`, Supabase, et un public « dès 6 ans » (politique Familles). Éditeur
  **Algomaat**, contact **contact@mixalgo.com**, hébergeur **Contabo (Allemagne)**, public
  **13 ans et plus**. Même contenu dans `vitrine/confidentialite.html`
  (`mixalgo.com/confidentialite`), source unique de la politique.
- Compteurs du limiteur (adresses IP) purgés au démarrage **et toutes les 6 h**
  (`app/main.py`), pour tenir la promesse de la politique.
- Logo de l'app : l'ancien « TriAlgo » remplacé par MIXALGO (voir plus bas, `LogoMixalgo`).
- Version **1.0.1+2** (puis **1.0.2+3** avec la refonte visuelle).

### Refonte visuelle du jeu et vitrine en base (décembre 2026)

- **Cartes au cadre MIXALGO** (`widgets/game/carte_mixalgo.dart`), d'après les maquettes du
  dossier `cartes/` (non versionné) : cadre orange peint à pans coupés, bandeau du nom, dos de
  carte `statics/dos_carte.webp`. Même carte en jeu, sur l'accueil et dans la galerie.
- **Étiquettes de rôle** ÉMETTRICE / CÂBLE / RÉCEPTRICE portées par la PLACE dans le trio.
- **Le « ? » à sa place** : `GameQuestion.placeMasquee` / `trioOrdonne`. Avant, la carte masquée
  était toujours rangée en 3ᵉ position : en config B, le câble manquant s'affichait après le
  « = » sous l'étiquette « Réceptrice ». Verrouillé par `test/plateau_et_cartes_test.dart`.
- **Grand écran (PC, TV)** : deux compartiments `PanneauJeu` (plateau | main de six cartes), tailles
  de cartes calculées pour remplir la place sans défilement. La table de jeu est **toujours
  sombre** (textes blancs en dur, illisibles sur le fond du thème clair).
- **Logo** : `LogoMixalgo` (`widgets/core/logo_mixalgo.dart`), image `statics/logo_mixalgo.webp`
  détourée depuis `ok_logo.jpeg` par `outils/generer_visuels.py` (fond retiré, cartes et titre
  opaques ; le logo de la vitrine, semi-transparent, paraissait délavé). Liseré blanc lumineux en
  thème sombre. Les mascottes `img1`/`img2` et l'ancien `statics/logo.png` sont supprimés.
- **Sons** : 23 effets Mixkit embarqués dans `assets/sons/` (liste et licence :
  `assets/LISEZMOI_sons.md`), quatre lecteurs en rotation pour que les sons se chevauchent.
- **Accueil** : fusion E + C = R qui se retourne toute seule et ruban de cartes
  (`widgets/home/home_vitrine_cartes.dart`), avec les cartes du jeu actif.
- **Vitrine en base** : `vitrine/outils/generer_document_accueil.py` produit, depuis le HTML/JS,
  le document `site/accueil` identique à la page ; `python -m app.site.amorcer <json> [--forcer]`
  l'écrit (refuse d'écraser un document existant). `galerie` passe à 40 éléments (backend et
  studio). Le vhost sert `/assets/` avec `Access-Control-Allow-Origin: https://dashboard.mixalgo.com`
  (sinon le studio, Flutter web, ne peut pas afficher ces images).
- `flutter pub get` peut rester bloqué sans réseau : `flutter pub get --offline` puis
  `flutter build web --no-pub ...`.

### Niveaux, variété des cartes, vies (décembre 2026, version 1.0.3)

- **Constat du client** : « les mêmes cartes reviennent ». Mesuré sur le jeu de production :
  une partie ne piochait que dans une table, soit cinq trios en D3 pour douze questions.
  `GenerateGameQuestionUseCase._choisirTrio` choisit désormais parmi tous les trios de la
  distance en pénalisant ce qui a déjà été vu. Verrouillé par `test/variete_et_niveaux_test.dart`
  sur la structure réelle du jeu (`test/fixtures/mixalgo_puzzle_1.json`).
- **Plan de niveaux** (`core/constants/plan_niveaux.dart`) : calculé depuis le contenu du jeu.
  Ne jamais réécrire un numéro de niveau en dur : `MixAlgo Puzzle 1` donne 15 niveaux puis
  le mode Maître, un autre jeu en donnera d'autres.
- **Une partie perdue = une vie, rien d'autre.** L'écran en retirait en cours de partie et
  arrêtait le jeu à zéro alors que le serveur n'en décomptait qu'une à la fin : avec une vie
  restante, deux erreurs faisaient perdre le niveau. L'en-tête montre à la place les erreurs
  commises / permises.
- **Lancer une partie passe par `lancerPartie()`** (`widgets/home/echange_etoiles.dart`), jamais
  par un `push` direct de `TGamePage` : à zéro vie elle relit le serveur puis ouvre l'échange.
  Avant, un bandeau conseillait d'« échanger des étoiles » sans en donner le moyen.
- Serveur : la recharge due est appliquée **avant** de décompter une défaite et avant un échange ;
  l'horloge des étoiles repart quand on dépense depuis un portefeuille plein (sinon les étoiles
  dépensées revenaient aussitôt). L'échange renvoie `stars_after`, et non `stars`.
- Comptes à rebours : ils suivent `seconds_to_next_life` / `_star`, pas l'horloge de l'appareil.
- **Flèches sur le web** : Flutter les réserve au défilement ; `kRaccourcisApplication`
  (`tv_focusable.dart`, branché sur `MaterialApp.shortcuts`) leur rend le déplacement du focus.
- **Jamais `couleur.r.round()`** : depuis Flutter 3.27 les composantes vont de 0 à 1, le résultat
  est noir. Utiliser `couleur.withValues(alpha: ...)`.
- **Build web : CanvasKit reste servi par `gstatic.com`** (défaut Flutter, compressé). Essayé avec
  `--no-web-resources-cdn` : notre nginx ne compresse pas `application/wasm`, soit 5,7 Mo au lieu de
  2,2 et une minute d'écran vide sur connexion lente. Pour l'héberger chez nous, ajouter d'abord
  `application/wasm` à `gzip_types` du vhost. `web/index.html` affiche « Chargement du jeu… »
  jusqu'à l'événement `flutter-first-frame`.

### Cartes en double et connexion sur PC (version 1.0.4)

- **« MixAlgo Puzzle 1 » contient dix images saisies deux fois** (deux fiches, un seul nom :
  D9, E5, F1, H4, K4, M3, T3, V6, Z8 et une paire de W9) et quatre noms portés par des images
  différentes (H3, R5, W6, W9). Le jeu raisonnait en identifiants : un double de la bonne réponse
  servait de piège, et le joueur qui touchait la bonne image était compté faux (262 questions sur
  4 890 simulées). `GenerateGameQuestionUseCase` raisonne désormais par **nom** (`_nom`) pour les
  pièges, les réponses acceptées et la variété. Verrouillé par « une image en double ne sert
  jamais de piege ». Le nettoyage des fiches dans le studio reste souhaitable.
- **Connexion sur le web** : elle redemandait toujours le code de la boîte, même à un joueur qui
  possédait le jeu. `TAuthPage` passe par `TAuthGate` sur le web ; sur mobile le code reste demandé
  (c'est lui qui lie l'appareil). `TAuthGate` sélectionne aussi le jeu possédé quand l'activation
  a été coupée entre ses deux requêtes.

### Mode Coop (version 1.0.5)

- « COOP → LANCER LE SCAN » ouvrait l'accueil : `TGameModePage` empile désormais
  `TCollectiveModePage` par-dessus.
- `VerifyTrioCardsUseCase` compare les cartes par `GraphCardEntity.nomVisible` (partagé avec
  `GenerateGameQuestionUseCase`) : une image saisie deux fois a deux fiches, donc deux QR possibles.
  Verrouillé par `test/mode_collectif_scan_test.dart`.
- Sans caméra (TV, PC), le scanner affiche un message au lieu d'un écran noir.
- **Les QR attendus contiennent l'UUID de la carte, et aucun outil du dépôt ne les produit.** Sans
  QR sur les cartes imprimées, seul le numéro du trio est utilisable.
- Sur le web, `mobile_scanner` charge ZXing depuis `unpkg.com`.

### Duel en réseau, 2 à 3 joueurs (version 1.1.0)

- Une salle, un code de 4 signes, dix questions : même trio au même instant, le plus rapide marque
  le plus (100 points + jusqu'à 100 selon la vitesse). **Les invités n'ont pas besoin de la boîte**
  (décision Algomaat) : seul le créateur doit posséder le jeu. Entrées : tuile « Duel » de
  l'accueil, et « Rejoindre un duel sans la boîte » sur l'écran d'activation.
- Serveur : `app/duels/` + migration `0012`. **Déployer backend + migration AVANT l'app.** Ni
  WebSocket ni tâche de fond : les clients demandent l'état chaque seconde et `service.avancer`
  déduit la phase de l'horodatage, sous verrou. Les questions sont fabriquées par l'app du créateur
  (`PreparerDuelUseCase`) ; la bonne réponse et les points de la question en cours ne sortent de
  l'API qu'à la révélation. Aucun effet sur vies, niveaux ni étoiles.
- **Ordre des verrous : salle, PUIS joueur**, partout. L'inverse dans `GET` a produit des
  interblocages (500) quand un joueur répondait pendant son propre sondage. Verrouillé par
  `test_sonder_et_repondre_en_meme_temps`. Les scores se calculent depuis `duel_answers`, aucune
  colonne ne les recopie.
- App : `DuelSession` (sondage, reprise après coupure, chrono indépendant de l'heure de
  l'appareil), `TDuelPage` (un écran pour toutes les phases), `DuelPlateau`.
- **Télécommande** : Haut/Bas restaient coincés dans les champs de saisie. `ChampTele` et
  `RetourTele` (`tv_focusable.dart`) ; tout nouveau `TextField` d'une ligne doit passer par
  `AppTextField` ou être enveloppé. Le bouton retour de `PageScaffold` utilise `maybePop`, sinon il
  ignorait `PopScope`.

### Saisie dans le navigateur d'une television (version 1.1.1)

- **Constat (Samsung Tizen 5.5, 2026-12-20)** : le formulaire de connexion s'affichait mais on ne
  pouvait rien y écrire. Aucune tentative n'a atteint le serveur. Le navigateur se présente comme
  « Linux » : Flutter web le prend pour un PC et n'ouvre jamais le clavier du téléviseur. (Une
  Samsung n'installe pas l'APK : elle passe forcément par `mixalgo.com/jouer`.)
- `core/platform/ecran_tele.dart` reconnaît ces navigateurs à leur agent utilisateur (Tizen, webOS,
  HbbTV…) ; `?tele=1` force le mode. Dans ce cas `ChampTele` ne laisse plus le focus entrer dans le
  `TextField` : OK ouvre `ClavierTele` (`widgets/core/clavier_tele.dart`), un clavier dessiné par le
  jeu, piloté aux flèches. Le texte validé passe par les `inputFormatters` et `maxLength` du champ et
  déclenche `onChanged`, **jamais `onSubmitted`** (il enverrait le formulaire depuis l'email).
- Tout champ doit donc rester enveloppé dans `ChampTele` (ou passer par `AppTextField`) **avec un
  `controller`**, sinon il redevient impossible à remplir sur TV. Verrouillé par
  `test/clavier_tele_test.dart`. Sans effet sur téléphone, PC et l'app Android.

## 8. Points ouverts

- Le paquet `supabase_flutter` reste une dépendance de `pubspec.yaml` : le mode `supabase`
  demeure disponible en repli. Il n'est simplement plus activé au démarrage. À retirer le jour
  où ce repli est abandonné.
- Écrans et méthodes **sans équivalent FastAPI**, neutralisés proprement plutôt que laissés à
  planter : `TAdminPage` (remplacé par le studio `ok_trialgo_admin` — son entrée est masquée
  dans `THomePage`) et `ProfileService.buyLives()` (aucun endpoint « score → vies » côté
  serveur ; retourne `false`, ce que l'appelant traite déjà comme un refus).
- Les 5 méthodes d'écriture de `GraphRepositoryImpl` (`insertCard`, `insertRootNode`,
  `insertChildNode`, `deleteNode`, `deleteCard`) sont **purement Supabase et sans aucun
  appelant** — `TAdminPage` écrivait en direct, pas via le repository. Elles restent
  uniquement parce qu'elles font partie du contrat `GraphRepository`. Les rebrancher exige
  de passer par les endpoints `/api/games/{id}/nodes`, qui valident les invariants du graphe.
- **La confirmation d'adresse n'est pas exigée** : `login` ne teste pas `email_confirmed_at`.
  À rendre explicite via un `REQUIRE_EMAIL_CONFIRMATION` plutôt que de le laisser implicite.
- **`POST /api/games/{gid}/nodes/analyze` est doublé** par `FusionAnalyzer` (Dart), utilisé
  par `fusion_analyzer_sheet`. Deux implémentations de la même règle métier, qui peuvent
  diverger.
- En mode `fastapi`, les filtres `distance_level`, `cable_category` et `is_active` sur les cartes
  sont **ignorés** : ces colonnes n'existent pas côté backend. `CardModel.fromJson` retombe sur
  `distanceLevel = 1`. La distance se déduit désormais du graphe de nœuds, pas de la carte.
- `GET /api/games/{id}/nodes` est ouvert à tout utilisateur authentifié et révèle les réponses.
  Conséquence assumée du gameplay client-side (voir §4). Ne pas « corriger » isolément.
- **Suite de tests backend : `ok_trialgo_backend/scripts/tests.sh`** (Docker seul requis :
  Postgres 16 jetable, migrations Alembic, 239 tests, ~4 à 8 min). Elle a trouvé 9 défauts,
  **corrigés le 2026-11-30**, chacun verrouillé par son test : XSS réfléchie sur
  `GET /reset-password` (`repr()` dans un `<script>`, exploitable en production) ; cartes
  d'un brouillon lisibles par un anonyme ; vie perdue rendue à la lecture suivante ;
  `max_device_changes` bloquait un changement trop tôt (3 = trois changements autorisés,
  le 4ᵉ bloque) ; quatre 500 devenus 409/404/422 (carte utilisée, code activé, jeu
  inexistant, compteurs incohérents) ; path traversal vers un dossier voisin.
  Quatre points de comportement, traités ensuite le même jour : une racine doit être en D1
  (400 sinon) ; `chained_link` exige la réceptrice finale R_k (serveur **et**
  `FusionAnalyzer` Dart, `test/fusion_analyzer_test.dart`) ; supprimer un jeu efface ses
  images **sauf** celles que le document de la vitrine référence encore ; **un code = un
  compte** (décision Algomaat) : après un reset SAV, si un AUTRE compte active le code,
  l'ancien perd le jeu, alors que le même joueur qui réactive garde sa progression.
- L'app joueur en Flutter web : `device_info_plus` n'y fournit pas d'identifiant stable, donc le
  binding « un code d'activation = un appareil » ne tient pas. Le studio admin en web, lui, est
  sans problème.
- **MinIO tourne sur le fork `pgsty/minio`** (depuis le 2026-10-18) : MinIO ne publie
  plus d'images, ni sur le Docker Hub ni sur quay.io (toutes les étiquettes y répondent
  401). Vérifié en dev sur le volume existant : 166 clés de la base toutes présentes,
  politique du bucket reposée (objet 200, inventaire 403), `backup.sh` fonctionnel.
  **En production**, faire `./scripts/backup.sh` AVANT le premier
  `docker compose ... up -d` qui changera l'image.
- **`card_type` n'est plus qu'une aide de tri dans le studio** (2026-10-18) : l'étape
  Fusions montre toutes les cartes à chaque place (celles du rôle attendu d'abord) et
  l'étape Cartes demande 3 cartes au lieu d'« une de chaque rôle ». Un jeu importé
  par `referentiel.py` (tout en `emettrice`) redevient éditable. Corollaire : la règle
  des trois cartes distinctes est vérifiée explicitement par `POST .../nodes`, y
  compris contre l'ingrédient A hérité du parent.
- `README.md` du backend : la section « Play » décrit des endpoints (`/api/sessions/...`) qui
  n'existent plus depuis la migration `0004`.

---

## 9. Git

Branche principale : `main`. Ne jamais committer les `*.apk` de la racine ni les gros
binaires (`.pdf`, `.jpeg` de travail) — ajouter un `.gitignore` avant tout commit large.
