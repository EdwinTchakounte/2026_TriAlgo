// =============================================================
// FICHIER : lib/presentation/wireframes/widgets/duel/duel_plateau.dart
// ROLE    : Le plateau d'un duel : scores, chrono, trio, choix
// =============================================================
// Memes cartes, memes panneaux et meme table sombre que le jeu solo.
// Ce widget ne decide de rien : il dessine l'etat qu'on lui donne.
// =============================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:trialgo/core/design_system/tokens/brand.dart';
import 'package:trialgo/core/design_system/tokens/colors.dart';
import 'package:trialgo/domain/entities/duel_state.dart';
import 'package:trialgo/presentation/widgets/core/contenu_large.dart';
import 'package:trialgo/presentation/widgets/core/tv_focusable.dart';
import 'package:trialgo/presentation/wireframes/t_locale.dart';
import 'package:trialgo/presentation/wireframes/widgets/game/carte_mixalgo.dart';
import 'package:trialgo/presentation/wireframes/widgets/game/game_card_widgets.dart';
import 'package:trialgo/presentation/wireframes/widgets/game/panneau_jeu.dart';

class DuelPlateau extends StatelessWidget {
  final DuelState etat;
  final Duration restant;
  final String? monChoix;
  final bool connexionPerdue;
  final ValueChanged<String> onChoisir;
  final VoidCallback onQuitter;

  const DuelPlateau({
    super.key,
    required this.etat,
    required this.restant,
    required this.monChoix,
    required this.connexionPerdue,
    required this.onChoisir,
    required this.onQuitter,
  });

  /// Une couleur par place, la meme du salon au podium.
  static const List<Color> couleurs = [
    Color(0xFFFFB020),
    Color(0xFF35C2F2),
    Color(0xFFAB7CFF),
  ];

  /// Au-dela, les cartes sont trop grandes pour des vignettes.
  static bool imagesEntieres(Size ecran) => ecran.shortestSide >= 600;

  @override
  Widget build(BuildContext context) {
    final tr = TLocale.of(context);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: TBrand.bgDark),
        child: SafeArea(
          child: LayoutBuilder(builder: (context, c) {
            final large = estEcranPaysage(c);
            return Padding(
              padding: large
                  ? kMargeTele
                  : const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                children: [
                  _enTete(tr),
                  const SizedBox(height: 8),
                  _scores(tr),
                  const SizedBox(height: 8),
                  Expanded(
                    child: etat.question == null
                        ? _compteARebours(tr)
                        : LayoutBuilder(
                            builder: (context, z) => large
                                ? _large(context, tr, z)
                                : _telephone(context, tr, z),
                          ),
                  ),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }

  // -----------------------------------------------------------
  // En-tete et scores
  // -----------------------------------------------------------
  Widget _enTete(String Function(String) tr) {
    final q = etat.question;
    final secondes = (restant.inMilliseconds / 1000).ceil();
    final part = etat.phase == DuelPhase.question
        ? (restant.inMilliseconds / (etat.secondes * 1000)).clamp(0.0, 1.0)
        : 0.0;
    final couleur = part > 0.5
        ? TColors.success
        : part > 0.25
            ? TColors.warning
            : TColors.error;
    return Row(
      children: [
        TvFocusable(
          onActivate: onQuitter,
          child: GestureDetector(
            onTap: onQuitter,
            behavior: HitTestBehavior.opaque,
            child: Semantics(
              button: true,
              label: tr('duel.leave'),
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.close_rounded, color: Colors.white70),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (q != null)
          Text('${q.numero} / ${q.total}', style: _style(18)),
        const SizedBox(width: 12),
        Expanded(
          child: connexionPerdue
              ? Text(tr('duel.reconnecting'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _style(14, couleur: TColors.warning))
              : etat.phase == DuelPhase.question
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: part,
                        minHeight: 8,
                        backgroundColor: Colors.white12,
                        valueColor: AlwaysStoppedAnimation(couleur),
                      ),
                    )
                  : const SizedBox.shrink(),
        ),
        SizedBox(
          width: 44,
          child: etat.phase == DuelPhase.question
              ? Text('$secondes',
                  textAlign: TextAlign.right,
                  style: _style(22, couleur: couleur))
              : null,
        ),
      ],
    );
  }

  Widget _scores(String Function(String) tr) {
    return Row(
      children: [
        for (final (i, j) in etat.joueurs.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _score(tr, j)),
        ],
      ],
    );
  }

  Widget _score(String Function(String) tr, DuelJoueur j) {
    final couleur = couleurs[j.place - 1];
    final revele = etat.phase == DuelPhase.reveal;
    return Opacity(
      opacity: j.enLigne ? 1 : 0.45,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: couleur.withValues(alpha: j.moi ? 0.22 : 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: couleur.withValues(alpha: j.moi ? 0.9 : 0.35)),
        ),
        child: LayoutBuilder(builder: (context, c) {
          final icone = SizedBox(
          width: 20,
          child: !j.enLigne
              ? const Icon(Icons.wifi_off_rounded,
                  size: 16, color: Colors.white54)
              : revele
                  ? Icon(
                      j.aJuste == true
                          ? Icons.check_circle_rounded
                          : Icons.cancel_rounded,
                      size: 18,
                      color: j.aJuste == true
                          ? TColors.success
                          : TColors.error)
                  : Icon(
                      j.aRepondu
                          ? Icons.how_to_reg_rounded
                          : Icons.person_rounded,
                      size: 18,
                      color: couleur),
        );
          final nom = Text(j.nom,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: _style(14));
          final points = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (revele && (j.gagnes ?? 0) > 0) ...[
                Text('+${j.gagnes}',
                    style: _style(13, couleur: TColors.success)),
                const SizedBox(width: 6),
              ],
              Text('${j.score}', style: _style(17, couleur: couleur)),
            ],
          );
          // A trois sur un telephone, le nom et les points ne tiennent
          // pas sur une seule ligne.
          if (c.maxWidth < 150) {
            return Column(
              children: [
                Row(children: [
                  icone,
                  const SizedBox(width: 4),
                  Expanded(child: nom),
                ]),
                FittedBox(fit: BoxFit.scaleDown, child: points),
              ],
            );
          }
          return Row(children: [
            icone,
            const SizedBox(width: 6),
            Expanded(child: nom),
            points,
          ]);
        }),
      ),
    );
  }

  Widget _compteARebours(String Function(String) tr) {
    final s = math.max(1, (restant.inMilliseconds / 1000).ceil());
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('duel.ready'), style: _style(26)),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: Text('$s',
                key: ValueKey(s), style: _style(120, couleur: kOrCadre)),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------
  // Question
  // -----------------------------------------------------------
  Widget _large(BuildContext context, String Function(String) tr, BoxConstraints z) {
    const ecart = 12.0;
    final gauche = (z.maxWidth - ecart) * 0.54;
    final droite = z.maxWidth - ecart - gauche;
    final haut = z.maxHeight - kEnTetePanneau - kMargePanneau - 10;
    final carteTrio = math
        .min((gauche - 2 * kMargePanneau) / 3.7,
            (haut - 100) * kRapportCarte / 1.08)
        .clamp(60.0, 260.0);
    final carteChoix = math
        .min((droite - 2 * kMargePanneau - 32) / 3,
            (haut - 14) / 2 * kRapportCarte)
        .clamp(50.0, 230.0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: gauche,
          child: PanneauJeu(
            titre: tr('game.board'),
            accent: const Color(0xFF42A5F5),
            child: _trio(context, tr, carteTrio),
          ),
        ),
        const SizedBox(width: ecart),
        Expanded(
          child: PanneauJeu(
            titre: _titreChoix(tr),
            accent: _roleMasque.couleur,
            child: _choix(context, carteChoix, 14),
          ),
        ),
      ],
    );
  }

  Widget _telephone(BuildContext context, String Function(String) tr, BoxConstraints z) {
    // Les 4 points : la bordure du panneau, et un peu d air.
    final largeur = z.maxWidth - 2 * kMargePanneau - 4;
    final carteTrio = (largeur / 3.7).clamp(56.0, 150.0);
    final hautTrio =
        CarteMixalgo.hauteurTotale(carteTrio, avecEtiquette: true) + 100;
    final carteChoix = math
        .min((largeur - 20) / 3,
            (z.maxHeight - hautTrio - 70) / 2 * kRapportCarte)
        .clamp(66.0, 170.0);
    return SingleChildScrollView(
      child: Column(
        children: [
          PanneauJeu(
            titre: tr('game.board'),
            accent: const Color(0xFF42A5F5),
            ajuster: false,
            child: _trio(context, tr, carteTrio),
          ),
          const SizedBox(height: 8),
          PanneauJeu(
            titre: _titreChoix(tr),
            accent: _roleMasque.couleur,
            ajuster: false,
            child: Center(child: _choix(context, carteChoix, 10)),
          ),
        ],
      ),
    );
  }

  RoleCarte get _roleMasque =>
      RoleCarte.values[etat.question!.roles[etat.question!.masquee]];

  String _titreChoix(String Function(String) tr) => tr('game.find_${_roleMasque.index}');

  Widget _trio(BuildContext context, String Function(String) tr, double carte) {
    final q = etat.question!;
    Widget place(int i) {
      final c = q.trio[i];
      final role = RoleCarte.values[q.roles[i]];
      return CarteMixalgo(
        key: ValueKey('${etat.manche}-${q.numero}-$i-${c == null}'),
        largeur: carte,
        nom: c?.nom ?? '?',
        imageUrl: c == null ? null : _image(context, c),
        role: role,
        libelleRole: tr(role.cleLibelle),
        deDos: c == null,
        etat: i == q.masquee && c != null ? EtatCarte.juste : EtatCarte.normale,
      );
    }

    Widget signe(String s) => SizedBox(
          width: carte * 0.32,
          child: Center(
            child: GameOperatorBadge(
                symbol: s, taille: (carte * 0.22).clamp(20.0, 44.0)),
          ),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [place(0), signe('+'), place(1), signe('='), place(2)],
        ),
        const SizedBox(height: 10),
        SizedBox(height: 26, width: carte * 3.6, child: _verdict(tr)),
      ],
    );
  }

  Widget _verdict(String Function(String) tr) {
    final moi = etat.moi;
    final (texte, couleur) = switch (etat.phase) {
      DuelPhase.reveal when moi.aJuste == true => (
          '${tr('duel.right')} +${moi.gagnes ?? 0}',
          TColors.success
        ),
      DuelPhase.reveal when moi.aRepondu => (tr('duel.wrong'), TColors.error),
      DuelPhase.reveal => (tr('duel.too_late'), TColors.warning),
      _ when monChoix != null => (tr('duel.waiting_others'), Colors.white70),
      _ => (tr('game.question'), Colors.white70),
    };
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(texte, style: _style(18, couleur: couleur)),
    );
  }

  Widget _choix(BuildContext context, double carte, double ecart) {
    final q = etat.question!;
    final revele = q.justes != null;
    Widget tuile(int i) {
      final c = q.choix[i];
      final choisie = monChoix == c.id;
      return CarteMixalgo(
        key: ValueKey('${etat.manche}-${q.numero}-choix-${c.id}'),
        largeur: carte,
        nom: c.nom,
        imageUrl: _image(context, c),
        autofocus: i == 0,
        etat: revele
            ? q.justes!.contains(c.id)
                ? EtatCarte.juste
                : choisie
                    ? EtatCarte.fausse
                    : EtatCarte.eteinte
            : monChoix == null
                ? EtatCarte.normale
                : choisie
                    ? EtatCarte.choisie
                    : EtatCarte.eteinte,
        onTap: !revele && monChoix == null ? () => onChoisir(c.id) : null,
      );
    }

    Widget rangee(int debut) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = debut; i < math.min(debut + 3, q.choix.length); i++)
              Padding(
                padding: EdgeInsets.only(left: i > debut ? ecart : 0),
                child: tuile(i),
              ),
          ],
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        rangee(0),
        if (q.choix.length > 3) ...[SizedBox(height: ecart), rangee(3)],
      ],
    );
  }

  // Meme taille que celle prechargee au compte a rebours.
  String _image(BuildContext context, DuelCarte c) =>
      imagesEntieres(MediaQuery.sizeOf(context)) ? c.image : c.vignette;

  static TextStyle _style(double taille, {Color couleur = Colors.white}) =>
      GoogleFonts.rajdhani(
          fontSize: taille,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
          color: couleur);
}
