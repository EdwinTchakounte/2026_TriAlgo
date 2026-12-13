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
| `politique-de-confidentialite.md` | Politique de confidentialité | ⚠️ **projet** : identité de l'éditeur à compléter, puis à publier en ligne |
| `construire-aab.sh` | Construit et vérifie le paquet `.aab` | ✅ prêt |

Les visuels se régénèrent depuis les sources de la marque :
`python3 outils/generer_visuels.py` (racine du dépôt).

## ⛔ Les trois points qui bloquent la publication

Google refusera l'app tant qu'ils ne sont pas réglés. Aucun n'est un détail de forme.

### 1. Supprimer son compte (obligatoire depuis 2024)

Toute app qui permet de **créer un compte** doit permettre de le **supprimer**, à la fois
**dans l'app** et par une **page web** accessible sans l'app (dont l'URL est saisie dans la
Play Console). **Rien de cela n'existe aujourd'hui** : l'API n'a aucune route de
suppression de compte.

À développer :
- API : `DELETE /api/me` (mot de passe redemandé), qui efface le compte et, par cascade,
  progression, sessions, étoiles, jetons ; et **libère le code d'activation** (ou le garde
  attaché, à décider : un code acheté puis compte supprimé = code perdu ?) ;
- app joueur : « Supprimer mon compte » dans le profil, avec confirmation ;
- page web `mixalgo.com/supprimer-mon-compte` (connexion puis suppression, ou formulaire
  de demande).

### 2. Politique de confidentialité publiée

Compléter `politique-de-confidentialite.md` (raison sociale, adresse, contact, hébergeur,
durées), la faire valider, puis la publier à une URL publique, par exemple
`https://mixalgo.com/confidentialite`. L'URL va dans la Play Console **et** dans la fiche.

### 3. Captures d'écran

Voir `captures/README.md` : 2 captures téléphone au minimum, 1 capture TV pour être
proposé sur Android TV.

## Le compte développeur

- Un **compte Google Play Console** au nom de l'éditeur : frais uniques de 25 $, et
  **vérification d'identité** (pièce d'identité ; pour une organisation, numéro D-U-N-S).
  Compter quelques jours.
- **Compte personnel créé après novembre 2023** : Google impose un **test fermé avec au
  moins 12 testeurs pendant 14 jours consécutifs** avant d'autoriser la production. Un
  compte d'**organisation** en est dispensé. À décider avant d'ouvrir le compte.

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

**Le versionCode** (le nombre après `+` dans `trialgo/pubspec.yaml`, aujourd'hui `1.0.0+1`)
doit être **supérieur** à celui de l'APK du site pour que Play puisse le mettre à jour :
passer à `1.0.1+2` au moins avant le premier envoi.

## La marche à suivre

1. Régler les trois points bloquants ci-dessus.
2. Monter la version dans `trialgo/pubspec.yaml` (`1.0.1+2`).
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
9. Test fermé (12 testeurs × 14 jours si compte personnel récent), puis **Production**.
   Premier examen : de quelques jours à une semaine.

## Ce qui est déjà en règle

- **SDK cible 36** (Flutter 3.41), au-dessus du minimum exigé par Google ; minimum Android 7 (API 24).
- Manifeste TV conforme : `LEANBACK_LAUNCHER`, bannière, `touchscreen` et `leanback`
  non requis (sinon les TV seraient exclues).
- Navigation complète à la télécommande (focus visible, touche Retour gérée).
- Aucune publicité, aucun achat intégré, aucun SDK de suivi.
- Permission caméra déclarée **non obligatoire** (`required="false"`) : les appareils sans
  caméra (les TV) restent compatibles.
