# Captures d'écran — à produire

La Play Console refuse de publier sans captures. **Aucune n'est encore faite** : elles
doivent montrer le vrai jeu, avec un vrai deck, et ne se fabriquent pas.

## Ce qui est exigé

| Appareil | Nombre | Format | Obligatoire |
|---|---|---|---|
| Téléphone | **2 à 8** (4 recommandées) | PNG ou JPEG, 1080 × 1920 (portrait) conseillé ; côté entre 320 et 3840 px, rapport ≤ 2:1 | **Oui** |
| Android TV | **1 au moins** | **1920 × 1080** (paysage) | **Oui pour être proposé sur les TV** |
| Tablette 7" et 10" | 0 à 8 | | Non (recommandé) |

## Les écrans à capturer, dans cet ordre

1. **Une question en cours** : les deux cartes et les choix. C'est l'image qui vend le jeu.
2. **La carte de quête** (niveaux D1 → D5).
3. **Le résultat d'une partie** (étoiles, score).
4. **Le mode collectif** (saisie d'un numéro de trio, trio validé).
5. TV : **une question en paysage**, trio à gauche, grille à droite, anneau de focus visible.

## Comment les prendre

- **Téléphone** : sur un vrai Android (bouton marche + volume bas), ou
  `adb exec-out screencap -p > question.png` avec un émulateur 1080 × 1920.
- **TV** : émulateur « Television (1080p) » d'Android Studio, avec l'APK installé :
  `adb exec-out screencap -p > tv-question.png`.
- **Masquer** la barre de notifications avec ses heures et ses icônes personnelles
  (mode démo d'Android : `adb shell settings put global sysui_demo_allowed 1`).
- Pas de faux contenu, pas de texte ajouté qui promettrait ce que l'app ne fait pas :
  Google refuse les captures trompeuses.

Ranger les fichiers ici : `telephone-1-question.png`, `telephone-2-quete.png`…,
`tv-1-question.png`.
