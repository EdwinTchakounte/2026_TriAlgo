// =============================================================
// FICHIER : lib/presentation/wireframes/widgets/home/echange_etoiles.dart
// ROLE   : Vies et etoiles — l'echange, et le passage oblige avant
//          toute partie
// COUCHE : Presentation > Wireframes > Widgets
// =============================================================
//
// Sans vie, l'application affichait « Plus de vies ! Attends ou
// echange des etoiles » dans un bandeau fugitif, sans ouvrir l'echange.
// Il etait cache derriere les coeurs de l'accueil : personne ne l'a
// jamais trouve. [lancerPartie] ouvre desormais l'echange lui-meme.
// =============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:trialgo/core/design_system/tokens/colors.dart';
import 'package:trialgo/core/design_system/tokens/spacing.dart';
import 'package:trialgo/core/design_system/tokens/typography.dart';
import 'package:trialgo/presentation/providers/profile_provider.dart';
import 'package:trialgo/presentation/widgets/core/app_button.dart';
import 'package:trialgo/presentation/widgets/lives_refill_timer.dart';
import 'package:trialgo/presentation/wireframes/t_game_page.dart';
import 'package:trialgo/presentation/wireframes/t_locale.dart';

/// Ouvre l'echange. Vrai si une vie a ete achetee.
Future<bool> ouvrirEchange(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => const EchangeEtoilesDialog(),
    ) ??
    false;

/// Lance le niveau [level], apres avoir verifie qu'il reste une vie.
///
/// A zero, le serveur est relu avant de refuser : une vie a pu se
/// recharger depuis la derniere lecture. S'il n'y en a toujours pas,
/// l'echange s'ouvre, et la partie demarre des qu'une vie est achetee.
Future<void> lancerPartie(
  BuildContext context,
  WidgetRef ref,
  int level, {
  bool remplacer = false,
}) async {
  if (ref.read(profileProvider).lives <= 0) {
    final profil = ref.read(profileProvider.notifier);
    await profil.reload();
    await profil.refreshStars();
    if (!context.mounted) return;
    if (ref.read(profileProvider).lives <= 0) {
      final achetee = await ouvrirEchange(context);
      if (!context.mounted) return;
      // Le compte a rebours a pu offrir une vie, boite ouverte.
      if (!achetee && ref.read(profileProvider).lives <= 0) return;
    }
  }
  final route = MaterialPageRoute<void>(builder: (_) => TGamePage(level: level));
  final navigateur = Navigator.of(context);
  if (remplacer) {
    navigateur.pushReplacement(route);
  } else {
    navigateur.push(route);
  }
}

/// Cout d'une vie, fixe par le serveur (EXCHANGE_COST).
const int coutVie = 10;

class EchangeEtoilesDialog extends ConsumerStatefulWidget {
  const EchangeEtoilesDialog({super.key});

  @override
  ConsumerState<EchangeEtoilesDialog> createState() =>
      _EchangeEtoilesDialogState();
}

class _EchangeEtoilesDialogState extends ConsumerState<EchangeEtoilesDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _exchange() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(profileProvider.notifier)
        .exchangeStarsForLife(cost: coutVie);
    if (!mounted) return;
    if (result == null) {
      setState(() {
        _busy = false;
        _error = 'network';
      });
      return;
    }
    final success = result['success'] as bool? ?? false;
    if (success) {
      // true : une vie vient d'etre achetee, l'appelant peut lancer
      // la partie.
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = (result['reason'] as String?) ?? 'unknown';
    });
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final colors = TColors.of(context);
    final tr = TLocale.of(context);
    final canExchange =
        profile.stars >= coutVie && profile.lives < profile.maxLives;

    return AlertDialog(
      // Fond OPAQUE : `surface` est un voile a 5 %, la page se lisait
      // au travers du texte.
      backgroundColor: colors.bgRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      title: Row(
        children: [
          const Icon(
            Icons.auto_awesome_rounded,
            color: TColors.primary,
            size: 22,
          ),
          const SizedBox(width: TSpacing.sm),
          Expanded(
            child: Text(
              profile.lives <= 0
                  ? tr('home.no_lives_title')
                  : tr('home.exchange_title'),
              style: TTypography.titleLg(color: colors.textPrimary),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('home.exchange_ratio'),
            style: TTypography.bodyMd(color: colors.textSecondary),
          ),
          const SizedBox(height: TSpacing.md),
          Row(
            children: [
              const Icon(Icons.star_rounded, color: TColors.primary, size: 18),
              const SizedBox(width: TSpacing.xs),
              Text(
                '${profile.stars}/${profile.starsMax}',
                style: TTypography.numericMd(color: colors.textPrimary),
              ),
              const SizedBox(width: TSpacing.lg),
              const Icon(
                Icons.favorite_rounded,
                color: TColors.error,
                size: 18,
              ),
              const SizedBox(width: TSpacing.xs),
              Text(
                '${profile.lives}/${profile.maxLives}',
                style: TTypography.numericMd(color: colors.textPrimary),
              ),
            ],
          ),
          // Vie offerte par le temps, si l'on prefere attendre.
          if (profile.lives < profile.maxLives) ...[
            const SizedBox(height: TSpacing.md),
            Row(
              children: [
                Text(
                  tr('home.next_free_life'),
                  style: TTypography.bodySm(color: colors.textSecondary),
                ),
                const SizedBox(width: TSpacing.sm),
                const LivesRefillTimer(fontSize: 13, iconSize: 14),
              ],
            ),
          ],
          // Dire pourquoi le bouton est eteint.
          if (profile.stars < coutVie && _error == null) ...[
            const SizedBox(height: TSpacing.md),
            Text(
              tr('home.exchange_err_stars'),
              style: TTypography.bodySm(color: TColors.error),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: TSpacing.md),
            Text(
              _errorMessage(_error!, tr),
              style: TTypography.bodySm(color: TColors.error),
            ),
          ],
        ],
      ),
      actions: [
        AppButton.ghost(
          label: tr('home.exchange_cancel'),
          // Telecommande : le focus va au bouton utilisable.
          autofocus: !canExchange,
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
        ),
        AppButton.primary(
          label: tr('home.exchange_cta'),
          icon: Icons.check_rounded,
          isLoading: _busy,
          autofocus: canExchange,
          onPressed: canExchange && !_busy ? _exchange : null,
        ),
      ],
    );
  }

  String _errorMessage(String reason, String Function(String) tr) {
    switch (reason) {
      case 'not_enough_stars':
        return tr('home.exchange_err_stars');
      case 'lives_already_max':
        return tr('home.exchange_err_lives_max');
      case 'no_game_selected':
        return tr('home.exchange_err_no_game');
      case 'network':
        return tr('home.exchange_err_network');
      default:
        return tr('home.exchange_err_unknown');
    }
  }
}
