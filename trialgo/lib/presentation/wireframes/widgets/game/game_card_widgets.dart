// =============================================================
// FICHIER : lib/presentation/wireframes/widgets/game/game_card_widgets.dart
// ROLE   : Operateur losange (+, =) du trio
// COUCHE : Presentation > Wireframes > Widgets
// =============================================================
//
// GameOperatorBadge : losange dore avec un symbole (+ ou =), pose
// entre les cartes du trio (page de jeu, accueil).
//
// Les cartes elles-memes (trio et choix) sont dans carte_mixalgo.dart
// depuis decembre 2026 : GameTrioCard et GameChoiceCard, qui les
// dessinaient avant, ont ete retires.
// =============================================================

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';


// =============================================================
// GameOperatorBadge
// =============================================================

/// Losange dore affichant un operateur (+, =) entre les cartes.
class GameOperatorBadge extends StatelessWidget {
  final String symbol;

  /// Cote du losange : 28 par defaut, plus grand quand les cartes du
  /// plateau grandissent (grand ecran).
  final double taille;

  const GameOperatorBadge({super.key, required this.symbol, this.taille = 28});

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: pi / 4,
      child: Container(
        width: taille,
        height: taille,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              const Color(0xFFFF6B35).withValues(alpha: 0.25),
              const Color(0xFFF7C948).withValues(alpha: 0.25),
            ],
          ),
          borderRadius: BorderRadius.circular(taille * 0.15),
          border: Border.all(
            color: const Color(0xFFF7C948).withValues(alpha: 0.4),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFF7C948).withValues(alpha: 0.2),
              blurRadius: 10,
            ),
          ],
        ),
        child: Center(
          child: Transform.rotate(
            angle: -pi / 4,
            child: Text(
              symbol,
              style: GoogleFonts.rajdhani(
                fontSize: taille * 0.6,
                fontWeight: FontWeight.w800,
                color: const Color(0xFFF7C948).withValues(alpha: 0.9),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
