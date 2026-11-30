// =============================================================
// FICHIER : lib/presentation/widgets/core/contenu_large.dart
// ROLE   : Garder une colonne lisible sur un ecran large (TV)
// COUCHE : Presentation > Widgets > Core
// =============================================================
//
// LE PROBLEME
// -----------
// Tous les ecrans de l'app ont ete dessines pour un telephone en
// portrait : une colonne d'environ 400 points de large. Sur une TV
// 1080p (environ 960 x 540 points logiques), cette colonne s'etirait
// sur toute la largeur : boutons de 900 points, lignes de texte
// interminables, cartes ecrasees en bandeaux.
//
// LA SOLUTION
// -----------
// Au-dela de [largeurMax], le contenu garde cette largeur et se
// centre ; le fond (degrade, particules) continue d'occuper tout
// l'ecran. En dessous - tous les telephones - ce widget ne change
// strictement rien : la largeur disponible est rendue telle quelle.
//
// La page de jeu n'en a pas besoin : elle a sa propre mise en page
// paysage (trio a gauche, choix a droite), qui exploite la largeur.
// =============================================================

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Largeur maximale du contenu d'un ecran, en points logiques.
const double kLargeurMaxContenu = 720;

class ContenuLarge extends StatelessWidget {
  final Widget child;
  final double largeurMax;

  const ContenuLarge({
    super.key,
    required this.child,
    this.largeurMax = kLargeurMaxContenu,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, contraintes) {
        if (contraintes.maxWidth <= largeurMax) return child;
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: math.min(contraintes.maxWidth, largeurMax),
            // Hauteur : toute celle du parent, comme sans ce widget.
            height: contraintes.hasBoundedHeight ? contraintes.maxHeight : null,
            child: child,
          ),
        );
      },
    );
  }
}
