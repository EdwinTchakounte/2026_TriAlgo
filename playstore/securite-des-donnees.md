# Section « Sécurité des données » de la Play Console

Réponses à reporter dans **Play Console → Contenu de l'application → Sécurité des données**.
Elles décrivent ce que fait le code au 2026-12-13 (app joueur `trialgo/`, API
`ok_trialgo_backend/`) et concordent avec la politique publiée
(`https://mixalgo.com/confidentialite`, source `vitrine/confidentialite.html`).
**Si le code change, ces réponses doivent changer avec lui** :
une déclaration fausse est un motif de retrait de l'app.

## Questions générales

| Question | Réponse | Pourquoi |
|---|---|---|
| L'app collecte-t-elle ou partage-t-elle des données utilisateur ? | **Oui** | Compte, progression, identifiant d'appareil |
| Toutes les données sont-elles chiffrées en transit ? | **Oui** | API et images uniquement en HTTPS (`api.mixalgo.com`, HSTS) |
| L'utilisateur peut-il demander la suppression de ses données ? | **Oui** | Dans l'app (Paramètres → Supprimer mon compte) et sans l'app : `https://mixalgo.com/supprimer-mon-compte` |

## Données collectées

« Partagées » au sens de Google = transmises à un tiers. Les sous-traitants qui agissent
pour notre compte (hébergeur, Brevo pour les courriels) **ne comptent pas** comme un partage.

| Catégorie Google | Donnée | Collectée | Partagée | Facultative | Finalité |
|---|---|---|---|---|---|
| Infos personnelles → Adresse e-mail | e-mail du compte | Oui | Non | Non | Gestion du compte, courriels de service |
| Infos personnelles → Nom | pseudo (`username`) et nom saisi pour un duel (effacé avec la salle) | Oui | Non | Oui (modifiable) | Fonctionnalités de l'app (classement) |
| Infos personnelles → Autres infos | avatar choisi (identifiant d'une image fournie par l'app) | Oui | Non | Oui | Fonctionnalités de l'app |
| Activité dans les applis → Autres actions | parties jouées, scores, niveaux, étoiles, fusions vues, cartes débloquées | Oui | Non | Non | Fonctionnalités de l'app |
| Identifiants d'appareil ou autres | Android ID, transmis à l'activation d'un code | Oui | Non | Non | Prévention de la fraude (liaison code ↔ appareil) |
| Infos et performances de l'appli → Diagnostics | infos techniques sur l'appareil, l'app et les performances, **envoyées à Google par ML Kit** (lecture de QR code, `mobile_scanner`) | Oui | Voir ci-dessous | Non | Fonctionnalités de l'app |

**Google ML Kit** (bibliothèque de lecture de QR code embarquée par `mobile_scanner`) transmet
à Google des données techniques (modèle d'appareil, version de l'app, mesures de
performance, identifiant d'installation). Google le documente sur
<https://developers.google.com/ml-kit/android-data-disclosure> et demande aux développeurs
d'en tenir compte dans cette section. **Relire cette page au moment de remplir le
formulaire** et reporter exactement ce qu'elle indique (catégories, partage, finalité).
L'image de la caméra, elle, n'est jamais envoyée.

**Non collectés** : position, contacts, photos, fichiers, audio, données de santé ou
financières, historique de navigation. **Aucun SDK de publicité, d'analyse d'audience
ni de suivi des plantages** n'est intégré (vérifié dans `trialgo/pubspec.yaml`) ; seul ML Kit
(ci-dessus) envoie des diagnostics techniques à Google.

### Points à connaître pour répondre juste

- **Mot de passe** : stocké uniquement sous forme de condensat bcrypt. Google ne demande
  pas de le déclarer comme donnée distincte (il relève de la gestion du compte).
- **Caméra** (`android.permission.CAMERA`) : sert à lire un QR code en mode collectif.
  L'image est traitée **sur l'appareil** et n'est jamais envoyée : ce n'est **pas** une
  donnée collectée au sens de Google. La permission doit être expliquée dans la fiche
  si Google le demande.
- **Adresse IP** : l'API l'inscrit dans les compteurs du limiteur de débit
  (`rate_limit_buckets`), qui ne servent qu'à bloquer les attaques. Les compteurs de plus
  de 24 h sont effacés au démarrage de l'API puis **toutes les 6 heures**
  (`app/main.py`) : une adresse ne survit pas plus de quelques jours. Traitement de
  sécurité éphémère, que Google n'impose pas de déclarer.
- **Polices** : `google_fonts` télécharge les polices depuis les serveurs de Google au
  premier lancement. Aucune donnée de l'utilisateur n'y est envoyée, mais Google voit
  passer l'adresse IP de l'appareil. À mentionner dans la politique de confidentialité.
- **Préférences de courriel** (`email_preferences`) : rattachées au compte ; rien à déclarer
  en plus de l'e-mail. Chaque courriel de notification porte un lien de désabonnement
  (`/desabonnement`).
