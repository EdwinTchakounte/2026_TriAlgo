// =============================================================
// FICHIER : lib/presentation/wireframes/widgets/home/home_vitrine_cartes.dart
// ROLE   : Rendre l'accueil vivant avec les VRAIES cartes du jeu :
//          un trio qui change tout seul, et un ruban de cartes
// COUCHE : Presentation > Wireframes > Widgets
// =============================================================
//
// L'accueil ne montrait aucune carte : des chiffres, des boutons,
// un motif de fond. Or MIXALGO est un jeu d'images. Deux elements
// les mettent en scene, avec les cartes du jeu active (celles que le
// graphe a deja telechargees : aucun appel reseau en plus) :
//
//   1. VitrineTrios : une vraie fusion E + C = R, avec le cadre et
//      les etiquettes du jeu. Toutes les 3,2 secondes les trois
//      cartes se retournent l'une apres l'autre et laissent place a
//      la fusion suivante. C'est la regle du jeu, montree au lieu
//      d'etre expliquee.
//
//   2. RubanCartes : une rangee de petites cartes qui glisse
//      lentement de droite a gauche, en boucle. Le joueur voit
//      defiler le deck qu'il va decouvrir.
//
// SANS SATURER
// ------------
// Mouvement lent, une seule animation « forte » (le retournement)
// toutes les trois secondes, et tout s'arrete sous le reglage
// d'accessibilite « animations reduites » : le trio reste fixe et
// le ruban immobile.
// =============================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:trialgo/domain/entities/graph_card_entity.dart';
import 'package:trialgo/presentation/wireframes/widgets/game/carte_mixalgo.dart';
import 'package:trialgo/presentation/wireframes/widgets/game/game_card_widgets.dart';

// =============================================================
// 1. LE TRIO QUI DEFILE
// =============================================================

class VitrineTrios extends StatefulWidget {
  /// Les fusions a montrer, chacune [emettrice, cable, receptrice].
  final List<List<GraphCardEntity>> trios;

  /// Libelles traduits des trois roles.
  final List<String> libellesRoles;

  const VitrineTrios({
    super.key,
    required this.trios,
    required this.libellesRoles,
  });

  @override
  State<VitrineTrios> createState() => _VitrineTriosState();
}

class _VitrineTriosState extends State<VitrineTrios>
    with SingleTickerProviderStateMixin {
  /// Trio affiche par chacune des trois places. Les places changent
  /// l'une apres l'autre (150 ms d'ecart) : un « domino » de cartes
  /// qui se retournent, plus vivant qu'un changement d'un bloc.
  final List<int> _indexParPlace = [0, 0, 0];
  Timer? _cadence;
  final List<Timer> _decales = [];
  late final AnimationController _flottement;

  @override
  void initState() {
    super.initState();
    _flottement = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
    _cadence = Timer.periodic(const Duration(milliseconds: 3200), (_) {
      if (!mounted || widget.trios.length < 2) return;
      if (MediaQuery.of(context).disableAnimations) return;
      final suivant = (_indexParPlace[2] + 1) % widget.trios.length;
      for (var place = 0; place < 3; place++) {
        _decales.add(Timer(Duration(milliseconds: 150 * place), () {
          if (mounted) setState(() => _indexParPlace[place] = suivant);
        }));
      }
      _decales.removeWhere((t) => !t.isActive);
    });
  }

  @override
  void dispose() {
    _cadence?.cancel();
    for (final t in _decales) {
      t.cancel();
    }
    _flottement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.trios.isEmpty) return const SizedBox.shrink();
    final immobile = MediaQuery.of(context).disableAnimations;

    return LayoutBuilder(builder: (context, c) {
      final largeur = math.min((c.maxWidth - 8) / 3.7, 130.0);
      Widget place(int i) {
        final trio = widget.trios[_indexParPlace[i] % widget.trios.length];
        final carte = trio[i];
        final role = RoleCarte.values[i];
        final contenu = RetournementCarte(
          child: CarteMixalgo(
            key: ValueKey('vitrine-$i-${_indexParPlace[i]}-${carte.id}'),
            largeur: largeur,
            nom: carte.label,
            imageUrl: largeur <= 130 ? carte.thumbUrl : carte.imageUrl,
            role: role,
            libelleRole: widget.libellesRoles[i],
          ),
        );
        if (immobile) return contenu;
        // Flottement : chaque carte ondule avec un dephasage, comme
        // posee sur l'eau. Amplitude 4 points : a peine visible,
        // mais la page ne semble plus figee.
        return AnimatedBuilder(
          animation: _flottement,
          child: contenu,
          builder: (context, enfant) {
            final t = _flottement.value * 2 * math.pi + i * 2.1;
            return Transform.translate(
              offset: Offset(0, math.sin(t) * 4),
              child: enfant,
            );
          },
        );
      }

      Widget signe(String s) => SizedBox(
            width: largeur * 0.32,
            child: Center(
              child: GameOperatorBadge(
                symbol: s,
                taille: (largeur * 0.22).clamp(22.0, 30.0),
              ),
            ),
          );

      return Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [place(0), signe('+'), place(1), signe('='), place(2)],
        ),
      );
    });
  }
}

// =============================================================
// 2. LE RUBAN DE CARTES
// =============================================================

class RubanCartes extends StatefulWidget {
  final List<GraphCardEntity> cartes;

  /// Largeur d'une petite carte.
  final double largeurCarte;

  const RubanCartes({
    super.key,
    required this.cartes,
    this.largeurCarte = 64,
  });

  @override
  State<RubanCartes> createState() => _RubanCartesState();
}

class _RubanCartesState extends State<RubanCartes>
    with SingleTickerProviderStateMixin {
  late final AnimationController _defilement;

  @override
  void initState() {
    super.initState();
    // Une carte toutes les 2 secondes environ : lent, presque
    // contemplatif. La duree d'un tour suit le nombre de cartes.
    _defilement = AnimationController(
      vsync: this,
      duration: Duration(seconds: math.max(20, widget.cartes.length * 2)),
    )..repeat();
  }

  @override
  void dispose() {
    _defilement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.cartes.isEmpty) return const SizedBox.shrink();
    final l = widget.largeurCarte;
    const ecart = 10.0;
    final pas = l + ecart;
    final longueurTour = pas * widget.cartes.length;
    final hauteur = l / kRapportCarte + 8;
    final immobile = MediaQuery.of(context).disableAnimations;

    return SizedBox(
      height: hauteur,
      child: ShaderMask(
        // Les bords s'estompent : les cartes apparaissent et
        // disparaissent en fondu au lieu d'etre coupees net.
        shaderCallback: (r) => const LinearGradient(
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0, 0.08, 0.92, 1],
        ).createShader(r),
        blendMode: BlendMode.dstIn,
        child: LayoutBuilder(builder: (context, c) {
          // Assez de cartes pour couvrir la largeur plus un tour.
          final nombre =
              ((c.maxWidth + longueurTour) / pas).ceil() + 1;
          return AnimatedBuilder(
            animation: _defilement,
            builder: (context, _) {
              final decalage =
                  immobile ? 0.0 : _defilement.value * longueurTour;
              return Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  for (var i = 0; i < nombre; i++)
                    Positioned(
                      left: i * pas - decalage,
                      top: 4,
                      child: CarteMixalgo(
                        // Cle stable par carte : l'image n'est pas
                        // re-decodee a chaque image d'animation.
                        key: ValueKey('ruban-$i'),
                        largeur: l,
                        nom: widget.cartes[i % widget.cartes.length].label,
                        imageUrl:
                            widget.cartes[i % widget.cartes.length].thumbUrl,
                      ),
                    ),
                ],
              );
            },
          );
        }),
      ),
    );
  }
}
