// =============================================================
// FICHIER : lib/presentation/widgets/core/logo_mixalgo.dart
// ROLE   : Le logo MIXALGO tel que l'affichent tous les ecrans
// COUCHE : Presentation > Widgets > Core
// =============================================================
//
// POURQUOI UN WIDGET DEDIE
// ------------------------
// Les ecrans affichaient statics/logo.png, c'est-a-dire l'ICONE de
// l'application : le logo pose sur un carre arrondi presque noir.
// Sur le fond violet du theme sombre, ce carre noir se voyait comme
// une piece rapportee. Et cinq ecrans (accueil du jeu, resultat,
// carte des niveaux, mot de passe oublie, onboarding) montraient
// encore les anciennes mascottes TRIALGO a la place du logo.
//
// Desormais :
//   - l'image est le logo DETOURE (statics/logo_mixalgo.webp, fond
//     transparent, detoure depuis ok_logo.jpeg par
//     outils/generer_visuels.py : cartes et titre opaques) ;
//   - en theme sombre, un liseré blanc lumineux (halo) le detache
//     du fond, comme un neon ;
//   - en theme clair, rien : le logo (cartes et titre opaques) se
//     detache seul, et une ombre floutee dessinait un cadre gris.
//
// COMMENT EST FAIT LE LISERE
// --------------------------
// On empile, sous le logo, sa propre silhouette peinte en blanc :
//   1. huit copies decalees d'un ou deux points autour du centre :
//      leur union depasse du logo d'un trait regulier, c'est le
//      liseré net ;
//   2. une copie floutee (ImageFiltered) : c'est le halo diffus.
// La silhouette vient du canal alpha de l'image (BlendMode.srcIn),
// donc le contour suit exactement les cartes et le titre du logo.
// L'image n'est decodee qu'une fois : toutes les copies partagent
// le meme cache d'images.
// =============================================================

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Chemin du logo detoure. Source unique pour toute l'application.
const String kLogoMixalgo = 'statics/logo_mixalgo.webp';

/// Rapport largeur / hauteur du fichier (600 x 400).
const double kRapportLogo = 600 / 400;

/// Logo MIXALGO avec liseré lumineux en theme sombre.
class LogoMixalgo extends StatelessWidget {
  /// Hauteur voulue. Si nulle, deduite de [width].
  final double? height;

  /// Largeur voulue. Si nulle, deduite de [height].
  final double? width;

  /// Affiche le liseré (theme sombre). A couper pour un tout petit logo
  /// (moins de 40 points), ou le liseré mangerait le dessin.
  final bool halo;

  const LogoMixalgo({super.key, this.height, this.width, this.halo = true});

  @override
  Widget build(BuildContext context) {
    // Taille effective : on garde toujours le rapport du fichier,
    // pour que le liseré (calcule en points) reste regulier.
    final double h = height ?? (width != null ? width! / kRapportLogo : 120);
    final double w = width ?? h * kRapportLogo;
    final taille = Size(w, math.min(h, w / kRapportLogo));

    Widget brute() => Image.asset(
          kLogoMixalgo,
          width: taille.width,
          height: taille.height,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          // Pas de clignotement quand le logo est reconstruit par une
          // animation (flottement, rebond) : on garde l'image d'avant.
          gaplessPlayback: true,
        );

    // Silhouette PLEINE du logo, d'une couleur unie.
    //
    // Le logo a des zones semi-transparentes (lueurs, filaments du
    // circuit). Une silhouette tiree de l'alpha brut les remplirait
    // de blanc, et ce blanc transparaitrait SOUS le logo : tout le
    // dessin paraissait delave. La matrice ne garde que les pixels
    // presque opaques (alpha' = 6 x alpha - 4, donc 0 sous 67 %
    // d'opacite) : le liseré suit les cartes et le titre, pas la brume.
    Widget image({Color? teinte, Widget? source}) {
      if (teinte == null) return brute();
      final r = (teinte.r * 255).roundToDouble();
      final g = (teinte.g * 255).roundToDouble();
      final b = (teinte.b * 255).roundToDouble();
      // L'opacite de la teinte est appliquee APRES le seuil : dans la
      // matrice, elle se ferait ecreter par le plafond de 255.
      return Opacity(
        opacity: teinte.a,
        child: ColorFiltered(
          colorFilter: ColorFilter.matrix(<double>[
            0, 0, 0, 0, r,
            0, 0, 0, 0, g,
            0, 0, 0, 0, b,
            0, 0, 0, 6, -4 * 255,
          ]),
          child: source ?? brute(),
        ),
      );
    }

    if (!halo) return image();

    final sombre = Theme.of(context).brightness == Brightness.dark;

    // Epaisseur du liseré proportionnelle a la taille : 1,5 point pour
    // un logo de 100 de haut, plafonnee pour ne jamais faire "contour
    // de coloriage" sur les grands formats.
    final epaisseur = (taille.height * 0.015).clamp(1.0, 2.5);

    final couches = <Widget>[];
    if (sombre) {
      // Halo diffus.
      couches.add(ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: taille.height * 0.06,
          sigmaY: taille.height * 0.06,
        ),
        child: image(teinte: Colors.white.withValues(alpha: 0.45)),
      ));
      // Liseré net : huit copies decalees autour du centre, reunies
      // dans UNE seule couche avant d'etre teintes (un seul filtre et
      // une seule opacite, au lieu de huit).
      couches.add(image(
        teinte: Colors.white.withValues(alpha: 0.9),
        source: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < 8; i++)
              Transform.translate(
                offset: Offset(
                  math.cos(i * math.pi / 4) * epaisseur,
                  math.sin(i * math.pi / 4) * epaisseur,
                ),
                child: brute(),
              ),
          ],
        ),
      ));
    }
    couches.add(image());

    return Semantics(
      label: 'MIXALGO',
      image: true,
      child: SizedBox(
        width: taille.width,
        height: taille.height,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: couches,
        ),
      ),
    );
  }
}
