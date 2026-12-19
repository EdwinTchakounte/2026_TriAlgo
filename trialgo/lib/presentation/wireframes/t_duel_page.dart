// =============================================================
// FICHIER : lib/presentation/wireframes/t_duel_page.dart
// ROLE    : Une salle de duel, de l'attente au podium
// =============================================================
// Un seul ecran pour toute la vie de la salle : il affiche la phase
// annoncee par le serveur (attente, compte a rebours, question,
// revelation, podium). Personne ne peut donc se retrouver sur un
// ecran different des autres.
// =============================================================

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:trialgo/core/design_system/tokens/colors.dart';
import 'package:trialgo/core/design_system/tokens/spacing.dart';
import 'package:trialgo/core/design_system/tokens/typography.dart';
import 'package:trialgo/data/datasources/http/http_duels_datasource.dart';
import 'package:trialgo/data/datasources/http/http_providers.dart';
import 'package:trialgo/data/services/audio_service.dart';
import 'package:trialgo/data/services/duel_session.dart';
import 'package:trialgo/domain/entities/duel_state.dart';
import 'package:trialgo/domain/usecases/preparer_duel_usecase.dart';
import 'package:trialgo/presentation/providers/audio_provider.dart';
import 'package:trialgo/presentation/providers/graph_provider.dart';
import 'package:trialgo/presentation/widgets/core/app_button.dart';
import 'package:trialgo/presentation/widgets/core/app_card.dart';
import 'package:trialgo/presentation/widgets/core/page_scaffold.dart';
import 'package:trialgo/presentation/wireframes/t_locale.dart';
import 'package:trialgo/presentation/wireframes/widgets/duel/duel_plateau.dart';

class TDuelPage extends ConsumerStatefulWidget {
  final DuelState initial;
  const TDuelPage({super.key, required this.initial});

  @override
  ConsumerState<TDuelPage> createState() => _TDuelPageState();
}

class _TDuelPageState extends ConsumerState<TDuelPage> {
  late final DuelSession _session;

  // Redessine le chrono entre deux reponses du serveur.
  late final Timer _battement;

  (DuelPhase, int, int)? _vu;
  bool _lancement = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _session =
        DuelSession(ref.read(httpDuelsDatasourceProvider), widget.initial)
          ..addListener(_surChangement);
    _battement = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && _session.etat.phase != DuelPhase.lobby) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _surChangement());
  }

  @override
  void dispose() {
    _battement.cancel();
    _session.removeListener(_surChangement);
    _session.dispose();
    super.dispose();
  }

  // -----------------------------------------------------------
  // Ce qui arrive quand l'etat change : sons, images, fermeture
  // -----------------------------------------------------------
  void _surChangement() {
    if (!mounted) return;
    final e = _session.etat;

    if (_session.salleFermee) {
      _session.removeListener(_surChangement);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(TLocale.of(context)('duel.closed'))));
      // La confirmation de sortie peut etre ouverte par-dessus : on
      // la referme d'abord, sinon c'est elle que pop() retirerait.
      final ici = ModalRoute.of(context);
      Navigator.of(context)
        ..popUntil((r) => r == ici || r.isFirst)
        ..pop();
      return;
    }

    final cle = (e.phase, e.manche, e.question?.numero ?? 0);
    if (cle != _vu) {
      final premier = _vu == null;
      _vu = cle;
      if (!premier) _jouerSon(e);
      // Depart : toutes les images. Revelation : la question suivante.
      if (e.aPrecharger.isNotEmpty) unawaited(_precharger(e.aPrecharger));
    }
    setState(() {});
  }

  void _jouerSon(DuelState e) {
    final audio = ref.read(audioServiceProvider);
    switch (e.phase) {
      case DuelPhase.countdown:
        audio.playSfx(SoundEffect.start);
      case DuelPhase.question:
        audio.playSfx(SoundEffect.deal);
      case DuelPhase.reveal:
        audio.playSfx(e.moi.aJuste == true
            ? SoundEffect.correct
            : e.moi.aRepondu
                ? SoundEffect.wrong
                : SoundEffect.timeout);
      case DuelPhase.finished:
        audio.playSfx(
            e.rang(e.moi) == 1 ? SoundEffect.victory : SoundEffect.defeat);
      case DuelPhase.lobby:
        break;
    }
  }

  /// Charge des images avant qu'elles servent, quatre a la fois.
  /// Sur une connexion lente, les cartes de la premiere question
  /// passent d'abord (le serveur les envoie en tete).
  Future<void> _precharger(List<(String, String)> images) async {
    final grand = DuelPlateau.imagesEntieres(MediaQuery.sizeOf(context));
    // Une grande image decodee pese 4 Mo et Flutter n'en garde que 100
    // en memoire : en charger quatre-vingts chasserait celles de la
    // premiere question juste avant qu'on les affiche. On se limite
    // alors a la prochaine question (3 + 6 cartes) ; les suivantes
    // arrivent a chaque revelation. Les vignettes, elles, tiennent
    // toutes.
    final urls = [
      for (final (image, vignette) in grand ? images.take(9) : images)
        grand ? image : vignette,
    ];
    for (var i = 0; i < urls.length; i += 4) {
      if (!mounted) return;
      await Future.wait([
        for (final u in urls.skip(i).take(4))
          precacheImage(CachedNetworkImageProvider(u), context,
              onError: (_, _) {}),
      ]);
    }
  }

  // -----------------------------------------------------------
  // Actions
  // -----------------------------------------------------------
  Future<void> _lancer() async {
    final tr = TLocale.of(context);
    final niveau = DuelDifficulte.values.byName(_session.etat.difficulte);
    final questions =
        PreparerDuelUseCase(ref.read(graphSyncServiceProvider)).call(niveau);
    if (questions == null) {
      setState(() => _erreur = tr('duel.too_small'));
      return;
    }
    setState(() {
      _lancement = true;
      _erreur = null;
    });
    final erreur = await _session.demarrer(niveau.secondes, questions);
    if (!mounted) return;
    setState(() {
      _lancement = false;
      _erreur = erreur == null
          ? null
          : (erreur is DuelRefus ? erreur.message : null) ?? tr('duel.network');
    });
  }

  Future<void> _quitter() async {
    final phase = _session.etat.phase;
    final enJeu = phase != DuelPhase.lobby && phase != DuelPhase.finished;
    if (enJeu) {
      final tr = TLocale.of(context);
      final oui = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('duel.leave_title')),
          content: Text(tr('duel.leave_body')),
          actions: [
            TextButton(
                autofocus: true,
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(tr('duel.stay'))),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(tr('duel.leave'))),
          ],
        ),
      );
      if (oui != true) return;
    }
    if (!mounted) return;
    unawaited(_session.quitter());
    Navigator.of(context).pop();
  }

  // -----------------------------------------------------------
  // Affichage
  // -----------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final e = _session.etat;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (sorti, _) {
        if (!sorti) _quitter();
      },
      child: switch (e.phase) {
        DuelPhase.lobby => _salon(e),
        DuelPhase.finished => _podium(e),
        _ => DuelPlateau(
            etat: e,
            restant: _session.restant,
            monChoix: _session.monChoix,
            connexionPerdue: _session.connexionPerdue,
            onChoisir: _session.repondre,
            onQuitter: _quitter,
          ),
      },
    );
  }

  Widget _alerte(String Function(String) tr) {
    final texte =
        _session.connexionPerdue ? tr('duel.reconnecting') : _erreur;
    if (texte == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: TSpacing.md),
      child: Text(texte,
          textAlign: TextAlign.center,
          style: TTypography.bodyMd(color: TColors.error)),
    );
  }

  Widget _salon(DuelState e) {
    final tr = TLocale.of(context);
    final colors = TColors.of(context);
    final large = MediaQuery.sizeOf(context).width >= 720;

    final code = AppCard.glass(
      padding: const EdgeInsets.all(TSpacing.lg),
      child: Column(
        children: [
          Text(tr('duel.code_label'),
              style: TTypography.labelSm(color: colors.textTertiary)),
          FittedBox(
            child: Text(
              e.code.split('').join(' '),
              style: TTypography.displayLg(color: TColors.primary)
                  .copyWith(fontSize: 64),
            ),
          ),
          AppButton.ghost(
            label: tr('duel.copy'),
            icon: Icons.copy_rounded,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: e.code));
              ScaffoldMessenger.of(context)
                ..removeCurrentSnackBar()
                ..showSnackBar(SnackBar(
                    content: Text(tr('duel.copied')),
                    duration: const Duration(seconds: 2)));
            },
          ),
          const SizedBox(height: TSpacing.xs),
          Text(tr('duel.how'),
              textAlign: TextAlign.center,
              style: TTypography.bodySm(color: colors.textSecondary)),
        ],
      ),
    );

    final joueurs = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var place = 1; place <= e.joueursMax; place++) ...[
          _ligneSalon(
              tr, e.joueurs.where((j) => j.place == place).firstOrNull),
          const SizedBox(height: TSpacing.sm),
        ],
        const SizedBox(height: TSpacing.xs),
        _alerte(tr),
        if (e.jeSuisCreateur)
          AppButton.primary(
            label: tr('duel.start'),
            trailingIcon: Icons.play_arrow_rounded,
            fullWidth: true,
            size: AppButtonSize.lg,
            autofocus: true,
            isLoading: _lancement,
            onPressed: e.presents >= 2 && !_lancement ? _lancer : null,
          ),
        if (!e.jeSuisCreateur || e.presents < 2)
          Padding(
            padding: const EdgeInsets.only(top: TSpacing.sm),
            child: Text(
              tr(e.jeSuisCreateur ? 'duel.need_two' : 'duel.wait_host'),
              textAlign: TextAlign.center,
              style: TTypography.bodyMd(color: colors.textSecondary),
            ),
          ),
      ],
    );

    return PageScaffold(
      title: '${tr('duel.room')} · ${tr('duel.${e.difficulte}')}',
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
            horizontal: TSpacing.xxl, vertical: TSpacing.md),
        child: large
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: code),
                  const SizedBox(width: TSpacing.lg),
                  Expanded(child: joueurs),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  code,
                  const SizedBox(height: TSpacing.lg),
                  joueurs,
                ],
              ),
      ),
    );
  }

  Widget _ligneSalon(String Function(String) tr, DuelJoueur? j) {
    final colors = TColors.of(context);
    return AppCard.glass(
      padding: const EdgeInsets.symmetric(
          horizontal: TSpacing.lg, vertical: TSpacing.md),
      child: Row(
        children: [
          Icon(
            j == null ? Icons.person_add_alt_outlined : Icons.person_rounded,
            color: j == null
                ? colors.textTertiary
                : DuelPlateau.couleurs[j.place - 1],
          ),
          const SizedBox(width: TSpacing.md),
          Expanded(
            child: Text(
              j == null
                  ? tr('duel.free_seat')
                  : j.moi
                      ? '${j.nom} (${tr('duel.you')})'
                      : j.nom,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TTypography.titleMd(
                  color: j == null ? colors.textTertiary : colors.textPrimary),
            ),
          ),
          if (j != null && (j.createur || !j.enLigne))
            Text(
              tr(j.enLigne ? 'duel.host' : 'duel.offline'),
              style: TTypography.labelMd(
                  color: j.enLigne ? colors.textTertiary : TColors.error),
            ),
        ],
      ),
    );
  }

  Widget _podium(DuelState e) {
    final tr = TLocale.of(context);
    final colors = TColors.of(context);
    final tous = e.classement;
    final premiers = tous.where((j) => e.rang(j) == 1).toList();
    final titre = premiers.length > 1
        ? tr('duel.tie')
        : premiers.first.moi
            ? tr('duel.you_win')
            : '${premiers.first.nom} ${tr('duel.winner')}';

    return PageScaffold(
      title: tr('duel.finished'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
            horizontal: TSpacing.xxl, vertical: TSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.emoji_events_rounded,
                size: 56, color: TColors.primary),
            const SizedBox(height: TSpacing.sm),
            Text(titre,
                textAlign: TextAlign.center,
                style: TTypography.displaySm(color: TColors.primary)),
            const SizedBox(height: TSpacing.lg),
            for (final j in tous) ...[
              AppCard.glass(
                padding: const EdgeInsets.symmetric(
                    horizontal: TSpacing.lg, vertical: TSpacing.md),
                child: Row(
                  children: [
                    Text('${e.rang(j)}',
                        style: TTypography.headlineLg(
                            color: DuelPlateau.couleurs[j.place - 1])),
                    const SizedBox(width: TSpacing.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              j.moi ? '${j.nom} (${tr('duel.you')})' : j.nom,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TTypography.titleMd(
                                  color: colors.textPrimary)),
                          Text('${j.justes} ${tr('duel.correct_count')}',
                              style: TTypography.labelMd(
                                  color: colors.textSecondary)),
                        ],
                      ),
                    ),
                    Text('${j.score}',
                        style:
                            TTypography.headlineLg(color: colors.textPrimary)),
                  ],
                ),
              ),
              const SizedBox(height: TSpacing.sm),
            ],
            const SizedBox(height: TSpacing.sm),
            _alerte(tr),
            if (e.jeSuisCreateur)
              AppButton.primary(
                label: tr('duel.rematch'),
                icon: Icons.refresh_rounded,
                fullWidth: true,
                size: AppButtonSize.lg,
                autofocus: true,
                isLoading: _lancement,
                onPressed: e.presents >= 2 && !_lancement ? _lancer : null,
              )
            else
              Text(tr('duel.wait_rematch'),
                  textAlign: TextAlign.center,
                  style: TTypography.bodyMd(color: colors.textSecondary)),
            const SizedBox(height: TSpacing.sm),
            AppButton.ghost(
              label: tr('duel.leave'),
              icon: Icons.logout_rounded,
              fullWidth: true,
              onPressed: _quitter,
            ),
          ],
        ),
      ),
    );
  }
}
