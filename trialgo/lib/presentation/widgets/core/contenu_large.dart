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

/// Largeur maximale des ecrans qui ont une mise en page paysage.
const double kLargeurMaxPaysage = 1280;

/// Marge d'un ecran large : certains televiseurs rognent les bords de
/// l'image (« overscan »). 2,5 % de chaque cote, sans effet genant sur
/// un ordinateur.
const EdgeInsets kMargeTele = EdgeInsets.symmetric(horizontal: 24, vertical: 12);

/// Vrai sur une TV, un ordinateur ou une tablette couchee.
bool estEcranPaysage(BoxConstraints c) =>
    c.maxWidth >= 840 && c.maxWidth > c.maxHeight * 1.15;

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
        final paysage = contraintes.hasBoundedHeight &&
            estEcranPaysage(contraintes);
        if (contraintes.maxWidth <= largeurMax && !paysage) return child;
        final marge = paysage ? kMargeTele : EdgeInsets.zero;
        return Padding(
          padding: marge,
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: math.min(
                  contraintes.maxWidth - marge.horizontal, largeurMax),
              height: contraintes.hasBoundedHeight
                  ? contraintes.maxHeight - marge.vertical
                  : null,
              child: child,
            ),
          ),
        );
      },
    );
  }
}
