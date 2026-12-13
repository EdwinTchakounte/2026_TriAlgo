# MIXALGO sur Google Play — le dossier de publication

Tout ce qu'il faut pour publier l'app joueur (`trialgo/`, identifiant
**`com.mixalgo.app`**) sur Google Play, sur téléphone **et** Android TV.

## Ce que contient ce dossier

| Fichier | Contenu | État |
|---|---|---|
| `fiche/fr-FR/titre.txt` | Nom de l'app (30 car. max) | ✅ prêt |
| `fiche/fr-FR/description-courte.txt` | Accroche (80 car. max) | ✅ prêt |
| `fiche/fr-FR/description-complete.txt` | Description (4000 car. max) | ✅ prêt, à relire par Algomaat |
| `fiche/fr-FR/notes-de-version.txt` | « Nouveautés » de la 1ʳᵉ version | ✅ prêt |
| `visuels/icone-512.png` | Icône 512 × 512, PNG 32 bits | ✅ prêt |
| `visuels/banniere-1024x500.png` | Image de présentation (obligatoire) | ✅ prêt |
| `visuels/banniere-tv-1280x720.png` | Bannière TV (obligatoire pour les TV) | ✅ prêt |
| `captures/` | Captures téléphone et TV | ❌ **à produire**, voir `captures/README.md` |
| `securite-des-donnees.md` | Réponses de la section « Sécurité des données » | ✅ prêt |
| `classification-et-public.md` | Questionnaire IARC, public cible, accès pour l'examen | ✅ prêt |
| `politique-de-confidentialite.md` | Où est publiée la politique (`mixalgo.com/confidentialite`) | ✅ publiée |
| `construire-aab.sh` | Construit et vérifie le paquet `.aab` | ✅ prêt |

Les visuels se régénèrent depuis les sources de la marque :
`python3 outils/generer_visuels.py` (racine du dépôt).

## Les informations de la fiche

| Champ de la Play Console | Valeur |
|---|---|
| Nom du développeur | **Algomaat** |
| E-mail de contact | **contact@mixalgo.com** (doit exister et être relevée) |
| Site web | `https://mixalgo.com` |
| Règles de confidentialité | `https://mixalgo.com/confidentialite` |
| Suppression du compte (URL) | `https://mixalgo.com/supprimer-mon-compte` |
| Catégorie | Jeu → Puzzle |
| Public cible | 13 ans et plus |
| Annonces | Non |

## Ce qui reste avant de publier

| Point | État |
|---|---|
| Suppression de compte dans l'app et sur le web | ✅ fait (Paramètres → Supprimer mon compte ; `mixalgo.com/supprimer-mon-compte`) |
| Politique de confidentialité publiée | ✅ fait (`mixalgo.com/confidentialite`) |
| Boîte `contact@mixalgo.com` | ⚠️ **à vérifier** : le domaine reçoit le courrier (MX chez LWS), mais l'existence de la boîte n'a pas pu être vérifiée d'ici |
| APK 1.0.1 sur mixalgo.com | ⚠️ **à mettre en ligne** : l'APK du site est encore la 1.0.0, sans suppression de compte |
| Captures d'écran | ❌ **à produire**, voir `captures/README.md` |
| Compte de test pour l'examen Google | ❌ **à créer**, voir `classification-et-public.md` §3 |
| Compte Play Console | ❌ à ouvrir (compte **personnel**) |

## Le compte développeur : compte PERSONNEL

Décision du 2026-12-13 : compte Google Play **personnel**, au nom de la personne qui publie.

- Frais uniques de 25 $ et **vérification d'identité** (pièce d'identité, adresse,
  numéro de téléphone). Compter quelques jours.
- **Test fermé obligatoire** pour un compte personnel créé après novembre 2023 :
  **au moins 12 testeurs**, inscrits au test fermé **pendant 14 jours consécutifs**, avant
  de pouvoir demander l'accès à la production. Préparer la liste des 12 adresses Gmail
  (famille, amis, premiers joueurs) **avant** d'envoyer le premier paquet.
- Google affiche publiquement le nom du développeur (« Algomaat »). Pour une app gratuite
  sans achats intégrés, l'adresse postale n'est pas publiée.

## La signature : une décision qu'on ne peut pas défaire

L'APK distribué aujourd'hui sur mixalgo.com est signé avec la clé de
`trialgo/android/key.properties` (empreinte SHA-256 `891f60ea…`, versionCode 1).

Google Play signe lui-même les apps (« Play App Signing ») avec une **clé de signature**.
Deux choix au moment du premier envoi :

| Choix | Conséquence |
|---|---|
| **Fournir notre clé actuelle** comme clé de signature (outil PEPK de la Play Console) | Les APK installés depuis mixalgo.com et ceux de Play portent **la même signature** : un joueur passe de l'un à l'autre, et Play met à jour l'app installée depuis le site. **Recommandé.** |
| Laisser Google générer une nouvelle clé | Signatures différentes : un joueur ayant installé l'APK du site devra **désinstaller** (et perdre ses données locales) avant d'installer depuis Play, et inversement. |

Dans les deux cas, garder le keystore et son mot de passe en **sauvegarde chiffrée hors du
poste** : les perdre interdit toute mise à jour (voir `CLAUDE.md`, « Signature Android »).

**Le versionCode** (le nombre après `+` dans `trialgo/pubspec.yaml`) est passé à
**`1.0.1+2`** le 2026-12-13. **Mettre en ligne sur mixalgo.com un APK de cette version**
(`flutter build apk --release -t lib/main_wireframe.dart`) : c'est elle qui contient la
suppression de compte et la page légale à jour. Chaque nouvel envoi à Play doit augmenter
le versionCode (`1.0.2+3`, etc.).

## La marche à suivre

1. Régler les points encore ouverts du tableau « Ce qui reste avant de publier ».
2. Monter la version dans `trialgo/pubspec.yaml` si un paquet a déjà été envoyé.
3. `./playstore/construire-aab.sh` → `trialgo/build/app/outputs/bundle/release/app-release.aab`.
4. Play Console → **Créer une application** : nom « MIXALGO », langue par défaut français,
   « Jeu », « Gratuit ».
5. **Contenu de l'application** : politique de confidentialité (URL), accès à l'app
   (`classification-et-public.md` §3), annonces (« Non, pas de publicité »), classification
   du contenu (§1), public cible (§2), sécurité des données (`securite-des-donnees.md`),
   suppression de compte (URL de la page web).
6. **Fiche principale** : textes de `fiche/fr-FR/`, visuels de `visuels/`, captures de
   `captures/`. Catégorie **Puzzle**. Coordonnées : e-mail de contact, site
   `https://mixalgo.com`.
7. **Paramètres avancés → Formats d'appareils** : ajouter **Android TV** (la bannière et
   la capture TV sont alors exigées ; Google examine séparément la qualité TV).
8. **Tests → Test interne** : téléverser l'`.aab`, choisir la signature (voir plus haut),
   installer sur un téléphone et une TV réels depuis le lien de test.
9. **Test fermé : 12 testeurs pendant 14 jours** (obligatoire, compte personnel), puis
   demander l'accès à la **Production**.
   Premier examen : de quelques jours à une semaine.

## Ce qui est déjà en règle

- **SDK cible 36** (Flutter 3.41), au-dessus du minimum exigé par Google ; minimum Android 7 (API 24).
- Manifeste TV conforme : `LEANBACK_LAUNCHER`, bannière, `touchscreen` et `leanback`
  non requis (sinon les TV seraient exclues).
- Navigation complète à la télécommande (focus visible, touche Retour gérée).
- Aucune publicité, aucun achat intégré, aucun SDK de suivi.
- Permission caméra déclarée **non obligatoire** (`required="false"`) : les appareils sans
  caméra (les TV) restent compatibles.
