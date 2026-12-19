# Classification du contenu, public cible, accès pour l'examen

## 1. Questionnaire de classification (IARC)

**Play Console → Contenu de l'application → Classification du contenu.**
Catégorie à choisir : **Jeu → Puzzle / réflexion** (« Puzzle »).

| Thème du questionnaire | Réponse | Remarque |
|---|---|---|
| Violence | **Non** | Des personnages portent des armures futuristes, sans aucune scène de combat ni de sang. À revoir si un futur deck en montre |
| Peur, horreur | Non | |
| Sexualité, nudité | Non | |
| Langage grossier | Non | |
| Drogues, alcool, tabac | Non | |
| Jeux d'argent, simulés ou réels | **Non** | Le code d'activation est vendu **hors de l'app**, avec le jeu de cartes. Aucun achat ni mise dans l'app |
| Interaction entre utilisateurs | **Non** | Pas de messagerie ni d'échange de contenu. Le classement montre des pseudos et des scores ; le duel en réseau (2 à 3 joueurs, sur code) montre en plus le nom saisi pour la partie. **Vérifier la formulation exacte de la question au moment de remplir le formulaire** : si elle vise aussi le jeu à plusieurs, répondre Oui |
| Partage de la position | Non | |
| Achats numériques dans l'app | **Non** | |

Classification attendue : **PEGI 3 / Tout public (ESRB Everyone)**. C'est l'IARC qui la
calcule à partir des réponses : ne pas la saisir à la main.

## 2. Public cible

**Play Console → Public cible et contenu.**

- Tranches d'âge recommandées : **13 ans et plus** (cocher 13-15, 16-17, 18+).
- **Ne pas cocher les tranches de moins de 13 ans** tant que le point suivant n'est pas
  réglé : une app destinée aux enfants relève de la politique « Familles » (consentement
  parental, pas de compte sans accord, SDK certifiés). L'app crée un compte avec une
  adresse e-mail : elle n'y est pas prête.
- « L'app peut-elle attirer involontairement les enfants ? » : répondre honnêtement.
  Les illustrations sont stylisées ; si Google le juge, il exigera la conformité Familles.

## 3. Accès à l'application pour l'examen

**Play Console → Contenu de l'application → Accès à l'application.**

L'app est **inutilisable sans compte ET sans code d'activation**. Sans identifiants de
test, l'équipe d'examen de Google voit l'écran du code, ne peut pas aller plus loin, et
**refuse l'app** (« fonctionnalités inaccessibles »).

À fournir dans le formulaire (« Toutes les fonctionnalités ou certaines sont limitées ») :

1. Créer un **compte dédié à l'examen** depuis l'app, avec une adresse que vous contrôlez.
2. Créer dans le studio un **code d'activation réservé à l'examen** sur le jeu publié, puis
   l'activer **une fois** avec ce compte (le jeu reste ensuite ouvert au compte).
3. Dans la Play Console, saisir : adresse, mot de passe, et la consigne
   « Se connecter : le deck est déjà activé sur ce compte. Mode collectif : saisir le
   numéro de trio 1 ».
4. Ne **pas** réinitialiser ce code, ne pas supprimer ce compte : Google rejoue l'examen
   à chaque nouvelle version.

**Ne jamais mettre ces identifiants dans le dépôt git.** Ils vont dans la Play Console,
et dans un gestionnaire de mots de passe.
