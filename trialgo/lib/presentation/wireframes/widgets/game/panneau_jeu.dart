// =============================================================
// FICHIER : lib/presentation/wireframes/widgets/game/panneau_jeu.dart
// ROLE   : Les deux compartiments de la page de jeu (le plateau du
//          trio, la main de six cartes)
// COUCHE : Presentation > Wireframes > Widgets
// =============================================================
//
// Sur un grand ecran (PC, TV, tablette couchee), la page se divise en
// deux compartiments cote a cote. Chacun est un panneau en verre
// fume, titre en haut, dont les coins reprennent les pans coupes du
// cadre des cartes (coin haut gauche et coin bas droit soulignes en
// orange) : les panneaux et les cartes parlent la meme langue.
//
// Le contenu est pose dans un FittedBox(scaleDown) : les tailles de
// cartes sont calculees pour remplir le panneau, mais si un calcul
// deborde de quelques points (police systeme agrandie, fenetre
// redimensionnee), le contenu se reduit au lieu de produire la bande
// jaune et noire de debordement.
// =============================================================

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:trialgo/presentation/wireframes/widgets/game/carte_mixalgo.dart';

/// Hauteur de l'en-tete d'un panneau (titre + marge).
const double kEnTetePanneau = 38;

/// Marge interieure d'un panneau.
const double kMargePanneau = 14;

class PanneauJeu extends StatelessWidget {
  final String titre;

  /// Couleur de l'accent du titre (par defaut l'orange du cadre).
  final Color accent;

  /// Element a droite du titre (pastille de distance, etc.).
  final Widget? aDroite;

  final Widget child;

  /// Pose le contenu dans un FittedBox (grands ecrans). Sur telephone
  /// la page defile : on laisse le contenu a sa taille.
  final bool ajuster;

  const PanneauJeu({
    super.key,
    required this.titre,
    required this.child,
    this.accent = kOrangeCadre,
    this.aDroite,
    this.ajuster = true,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _CoinsPanneau(accent),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
            kMargePanneau, 10, kMargePanneau, kMargePanneau),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.07),
              Colors.white.withValues(alpha: 0.02),
              accent.withValues(alpha: 0.04),
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: ajuster ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: kEnTetePanneau - 10,
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 16,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [accent, kOrCadre],
                      ),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      transitionBuilder: (c, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, 0.4),
                            end: Offset.zero,
                          ).animate(a),
                          child: c,
                        ),
                      ),
                      layoutBuilder: (actuel, precedents) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...precedents, ?actuel],
                      ),
                      child: Text(
                        titre.toUpperCase(),
                        key: ValueKey(titre),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.rajdhani(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2.5,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ),
                  ?aDroite,
                ],
              ),
            ),
            if (ajuster)
              Expanded(
                child: Center(
                  child: FittedBox(fit: BoxFit.scaleDown, child: child),
                ),
              )
            else
              child,
          ],
        ),
      ),
    );
  }
}

/// Soulignement orange des coins haut gauche et bas droit.
class _CoinsPanneau extends CustomPainter {
  final Color couleur;
  const _CoinsPanneau(this.couleur);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = couleur.withValues(alpha: 0.85);
    const l = 34.0;
    const r = 22.0;
    // Haut gauche : un arc qui suit l'arrondi, prolonge sur les bords.
    final hautGauche = Path()
      ..moveTo(0.5, r + l * 0.6)
      ..lineTo(0.5, r)
      ..arcToPoint(const Offset(r, 0.5), radius: const Radius.circular(r - 0.5))
      ..lineTo(r + l, 0.5);
    canvas.drawPath(hautGauche, p);
    final w = size.width - 0.5;
    final h = size.height - 0.5;
    final basDroite = Path()
      ..moveTo(w, h - r - l * 0.6)
      ..lineTo(w, h - r)
      ..arcToPoint(Offset(w - r, h), radius: const Radius.circular(r - 0.5))
      ..lineTo(w - r - l, h);
    canvas.drawPath(basDroite, p);
  }

  @override
  bool shouldRepaint(_CoinsPanneau old) => old.couleur != couleur;
}
