// =============================================================
// FICHIER : lib/presentation/widgets/core/tv_focusable.dart
// ROLE   : Rendre une zone tactile utilisable a la telecommande
// COUCHE : Presentation > Widgets > Core
// =============================================================
//
// LE PROBLEME
// -----------
// Sur une TV, il n'y a pas de doigt : il y a une telecommande, avec
// quatre fleches, un bouton OK et un bouton Retour. Flutter sait
// deplacer le focus aux fleches (raccourcis par defaut de WidgetsApp)
// et le rendre visible... mais seulement sur les widgets qui
// PEUVENT recevoir le focus : InkWell, boutons Material, champs.
//
// Un GestureDetector, lui, n'est qu'un detecteur de gestes. Il ne
// prend jamais le focus : une zone construite avec lui est
// INATTEIGNABLE a la telecommande. C'etait le cas d'AppButton,
// d'AppChip et des cartes du jeu - donc de presque toute l'app.
//
// LA SOLUTION
// -----------
// TvFocusable enveloppe une zone deja tactile et lui ajoute :
//   1. un noeud de focus (les fleches peuvent l'atteindre) ;
//   2. l'activation au clavier : OK / Entree / Espace / bouton A
//      d'une manette declenchent le meme callback que le toucher ;
//   3. un ANNEAU DE FOCUS bien visible a trois metres : bordure
//      cyan epaisse, halo, legere mise en avant.
//
// Le toucher n'est pas modifie : TvFocusable ne capte aucun geste,
// il laisse passer les taps vers l'enfant.
//
// L'ANNEAU N'APPARAIT PAS SUR TELEPHONE
// -------------------------------------
// FocusableActionDetector distingue deux modes : "touch" et
// "traditional" (clavier, telecommande). onShowFocusHighlight ne
// signale le focus qu'en mode traditionnel. Un joueur au doigt ne
// voit donc jamais d'anneau parasite ; il apparait des la premiere
// pression sur une fleche.
// =============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:trialgo/core/design_system/tokens/colors.dart';

/// Les touches qui valent "OK". Enter et Espace sont deja dans les
/// raccourcis par defaut ; `select` (le bouton central du D-pad sur
/// Android TV) et le bouton A d'une manette n'y sont pas partout.
const Map<ShortcutActivator, Intent> kRaccourcisActivation = {
  SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
  SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
};

/// Raccourcis de toute l'application (MaterialApp.shortcuts).
///
/// Sur le WEB, Flutter reserve les fleches au defilement : dans le
/// navigateur d'une television ou au clavier d'un PC, on ne passait
/// jamais d'un bouton a l'autre. On leur rend le deplacement du focus,
/// comme sur Android. La page suit d'elle-meme l'element choisi.
final Map<ShortcutActivator, Intent> kRaccourcisApplication = {
  ...WidgetsApp.defaultShortcuts,
  const SingleActivator(LogicalKeyboardKey.arrowUp):
      const DirectionalFocusIntent(TraversalDirection.up),
  const SingleActivator(LogicalKeyboardKey.arrowDown):
      const DirectionalFocusIntent(TraversalDirection.down),
  const SingleActivator(LogicalKeyboardKey.arrowLeft):
      const DirectionalFocusIntent(TraversalDirection.left),
  const SingleActivator(LogicalKeyboardKey.arrowRight):
      const DirectionalFocusIntent(TraversalDirection.right),
  const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
};

class TvFocusable extends StatefulWidget {
  /// La zone a rendre focusable (garde ses propres gestes).
  final Widget child;

  /// Action declenchee par OK. Null = zone desactivee : elle ne
  /// prend plus le focus, comme un bouton grise.
  final VoidCallback? onActivate;

  /// Arrondi de l'anneau, aligne sur celui de la zone.
  final BorderRadius borderRadius;

  /// Prend le focus a l'ouverture de l'ecran : sur TV, un ecran sans
  /// element focalise oblige a appuyer une fois "dans le vide".
  final bool autofocus;

  /// Agrandissement quand la zone a le focus. 1.0 = aucun.
  final double echelleFocus;

  final FocusNode? focusNode;

  /// Notifie les changements de focus (pour un affichage annexe).
  final ValueChanged<bool>? onFocusChange;

  const TvFocusable({
    super.key,
    required this.child,
    required this.onActivate,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.autofocus = false,
    this.echelleFocus = 1.04,
    this.focusNode,
    this.onFocusChange,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _anneau = false;

  @override
  Widget build(BuildContext context) {
    final actif = widget.onActivate != null;
    return FocusableActionDetector(
      enabled: actif,
      autofocus: widget.autofocus && actif,
      focusNode: widget.focusNode,
      shortcuts: kRaccourcisActivation,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onActivate?.call();
            return null;
          },
        ),
      },
      onShowFocusHighlight: (v) {
        if (v != _anneau) setState(() => _anneau = v);
      },
      onFocusChange: widget.onFocusChange,
      child: AnimatedScale(
        scale: _anneau ? widget.echelleFocus : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          // foregroundDecoration : l'anneau se dessine PAR-DESSUS
          // l'enfant, sans changer sa taille ni sa mise en page.
          foregroundDecoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            border: Border.all(
              color: _anneau ? TColors.info : Colors.transparent,
              width: 3,
            ),
          ),
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            boxShadow: _anneau
                ? const [
                    BoxShadow(
                      color: Color(0x8800D8F0),
                      blurRadius: 22,
                      spreadRadius: 1,
                    ),
                  ]
                : const [],
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

// =============================================================
// WIDGET : ChampTele
// =============================================================
// Un champ de saisie garde les fleches pour deplacer son curseur. Sur
// une seule ligne, Haut et Bas n'y servent a rien... mais ils ne
// sortaient pas du champ pour autant : a la telecommande ou au
// clavier, on y restait coince. On les rend ici au deplacement.
// Gauche et Droite restent au curseur.
// =============================================================

/// Permet de quitter un champ d'une ligne avec les fleches Haut / Bas.
class ChampTele extends StatelessWidget {
  final Widget child;
  const ChampTele({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) {
        final sens = switch (e.logicalKey) {
          LogicalKeyboardKey.arrowUp => TraversalDirection.up,
          LogicalKeyboardKey.arrowDown => TraversalDirection.down,
          _ => null,
        };
        if (sens == null) return KeyEventResult.ignored;
        if (e is! KeyUpEvent) {
          FocusManager.instance.primaryFocus?.focusInDirection(sens);
        }
        return KeyEventResult.handled;
      },
      child: child,
    );
  }
}

// =============================================================
// WIDGET : RetourTele
// =============================================================
// La fleche de retour est etroite et collee au bord gauche. "Bas"
// cherche d'abord a la verticale exacte : il sautait par-dessus les
// champs de saisie, dont le texte commence plus a droite, jusqu'au
// premier bouton pleine largeur. On suit ici l'ordre de lecture.
// =============================================================

/// Depuis le bouton retour, Bas mene au premier element de la page.
class RetourTele extends StatelessWidget {
  final Widget child;
  const RetourTele({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) {
        if (e.logicalKey != LogicalKeyboardKey.arrowDown) {
          return KeyEventResult.ignored;
        }
        if (e is! KeyUpEvent) FocusManager.instance.primaryFocus?.nextFocus();
        return KeyEventResult.handled;
      },
      child: child,
    );
  }
}
