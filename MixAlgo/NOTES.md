# MixAlgo — Notes d'update (point du 29/11/2026)

Source : discussion WhatsApp Algomaat, 29/11/2026 05:03.
Captures : aucune capture fournie pour MixAlgo (`captures/` vide, à compléter avec les écrans actuels si besoin).

## Demandes d'Algomaat (texte original)
1. Donner la possibilité de choisir les images qui apparaîtront à la page d'accueil.
2. Les 3 premières images (trio) de la page d'accueil doivent défiler chaque seconde. Donner la possibilité de choisir tous les trios de cartes à ce niveau.
3. Téléchargement de l'APK : ça ne fonctionne pas sur la télévision. Il faut une version téléchargeable sur l'application, aussi via la télévision.

## Plan d'update

### Lot 1 — Page d'accueil administrable
- [x] Back-office : images de l'accueil choisies zone par zone (deck, bandeau, collectif), ordre réglable.
- [x] Trio de cartes : carrousel auto (1 s par défaut, réglable) ; l'admin choisit les trios parmi les vraies fusions d'un jeu.

### Lot 2 — APK sur TV
- [x] Cause : le navigateur TV ne télécharge pas ; l'app n'avait ni LEANBACK_LAUNCHER ni bannière ; aucun écran n'était pilotable à la télécommande.
- [x] Vitrine : parcours « Downloader » + mixalgo.com/tv. App : manifeste TV, bannière, navigation télécommande, mise en page paysage.
- [ ] Tester sur une vraie TV (modèle d'Algomaat), puis publier sur le Play Store pour une installation « naturelle ».

## Questions à poser à Algomaat
- Modèle/marque de la TV et ce qui se passe exactement (lien ne s'ouvre pas, téléchargement bloqué, app ne s'installe pas, app ne marche pas) ?
- Combien de trios de cartes au total, et défilement : 1 s par trio confirmé (c'est rapide) ?
