// =============================================================
// FICHIER : lib/presentation/wireframes/t_duel_accueil_page.dart
// ROLE    : Creer une salle de duel ou en rejoindre une
// =============================================================
// Ouverte de deux endroits :
//   - l'accueil du jeu : creer OU rejoindre ;
//   - l'ecran d'activation (joueur sans boite) : rejoindre seulement.
// Seul le createur doit posseder le jeu (decision Algomaat).
// =============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:trialgo/core/design_system/tokens/colors.dart';
import 'package:trialgo/core/design_system/tokens/spacing.dart';
import 'package:trialgo/core/design_system/tokens/typography.dart';
import 'package:trialgo/data/datasources/http/http_duels_datasource.dart';
import 'package:trialgo/data/datasources/http/http_providers.dart';
import 'package:trialgo/domain/entities/duel_state.dart';
import 'package:trialgo/domain/usecases/preparer_duel_usecase.dart';
import 'package:trialgo/presentation/providers/graph_provider.dart';
import 'package:trialgo/presentation/providers/profile_provider.dart';
import 'package:trialgo/presentation/widgets/core/app_button.dart';
import 'package:trialgo/presentation/widgets/core/app_card.dart';
import 'package:trialgo/presentation/widgets/core/app_chip.dart';
import 'package:trialgo/presentation/widgets/core/app_text_field.dart';
import 'package:trialgo/presentation/widgets/core/page_scaffold.dart';
import 'package:trialgo/presentation/wireframes/t_duel_page.dart';
import 'package:trialgo/presentation/wireframes/t_locale.dart';

const String _kCleNom = 'duel_nom';

class TDuelAccueilPage extends ConsumerStatefulWidget {
  /// Faux pour un invite sans boite : il n'a que "rejoindre".
  final bool peutCreer;
  const TDuelAccueilPage({super.key, this.peutCreer = true});

  @override
  ConsumerState<TDuelAccueilPage> createState() => _TDuelAccueilPageState();
}

class _TDuelAccueilPageState extends ConsumerState<TDuelAccueilPage> {
  final _nom = TextEditingController();
  final _code = TextEditingController();
  DuelDifficulte _difficulte = DuelDifficulte.facile;
  String? _enCours; // 'creer' | 'rejoindre'
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _proposerNom();
  }

  Future<void> _proposerNom() async {
    // "Joueur" est le nom par defaut de tous les comptes : le proposer
    // donnerait trois "Joueur" au tableau des scores.
    final profil = ref.read(profileProvider).username;
    var nom = profil == 'Joueur' ? '' : profil;
    try {
      nom = (await SharedPreferences.getInstance()).getString(_kCleNom) ?? nom;
    } catch (_) {}
    if (mounted && _nom.text.isEmpty) _nom.text = nom;
  }

  @override
  void dispose() {
    _nom.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _ouvrir(
      String action, Future<DuelState> Function(String nom) demande) async {
    if (_enCours != null) return;
    final tr = TLocale.of(context);
    var nom = _nom.text.trim();
    if (nom.length > 20) nom = nom.substring(0, 20);
    if (nom.isEmpty) {
      setState(() => _erreur = tr('duel.name_missing'));
      return;
    }
    setState(() {
      _enCours = action;
      _erreur = null;
    });
    try {
      final etat = await demande(nom);
      try {
        await (await SharedPreferences.getInstance()).setString(_kCleNom, nom);
      } catch (_) {}
      if (!mounted) return;
      setState(() => _enCours = null);
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TDuelPage(initial: etat)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _enCours = null;
        _erreur =
            (e is DuelRefus ? e.message : null) ?? tr('duel.network');
      });
    }
  }

  void _creer() {
    final gameId = ref.read(profileProvider).selectedGameId;
    if (gameId == null ||
        PreparerDuelUseCase(ref.read(graphSyncServiceProvider))
                .call(_difficulte) ==
            null) {
      setState(() => _erreur = TLocale.of(context)('duel.too_small'));
      return;
    }
    _ouvrir(
      'creer',
      (nom) => ref.read(httpDuelsDatasourceProvider).creer(
          gameId: gameId, nom: nom, difficulte: _difficulte.name),
    );
  }

  void _rejoindre() {
    final code = _code.text.trim().toUpperCase();
    if (code.length != 4) {
      setState(() => _erreur = TLocale.of(context)('duel.code_missing'));
      return;
    }
    _ouvrir('rejoindre',
        (nom) => ref.read(httpDuelsDatasourceProvider).rejoindre(code, nom));
  }

  @override
  Widget build(BuildContext context) {
    final tr = TLocale.of(context);
    final colors = TColors.of(context);
    final taille = MediaQuery.sizeOf(context);
    final cote = widget.peutCreer && taille.width >= 720;

    final rejoindre = _bloc(tr('duel.join_title'), [
      AppTextField(
        controller: _code,
        hint: tr('duel.code_hint'),
        prefixIcon: Icons.vpn_key_outlined,
        maxLength: 4,
        textAlign: TextAlign.center,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
          TextInputFormatter.withFunction(
              (_, n) => n.copyWith(text: n.text.toUpperCase())),
        ],
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _rejoindre(),
      ),
      const SizedBox(height: TSpacing.md),
      _bouton(
        principal: !widget.peutCreer,
        libelle: tr('duel.join'),
        icone: Icons.login_rounded,
        action: 'rejoindre',
        onPressed: _rejoindre,
      ),
    ]);

    final creer = _bloc(tr('duel.create_title'), [
      Wrap(
        spacing: TSpacing.sm,
        runSpacing: TSpacing.sm,
        children: [
          for (final d in DuelDifficulte.values)
            AppChip(
              label: tr('duel.${d.name}'),
              selected: _difficulte == d,
              onTap: () => setState(() => _difficulte = d),
            ),
        ],
      ),
      const SizedBox(height: TSpacing.sm),
      Text(tr('duel.${_difficulte.name}_sub'),
          style: TTypography.bodySm(color: colors.textSecondary)),
      const SizedBox(height: TSpacing.md),
      _bouton(
        principal: true,
        libelle: tr('duel.create'),
        icone: Icons.add_rounded,
        action: 'creer',
        onPressed: _creer,
      ),
    ]);

    return PageScaffold(
      title: tr('duel.title'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
            horizontal: TSpacing.xxl, vertical: TSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('duel.intro'),
              textAlign: TextAlign.center,
              style: TTypography.bodyMd(color: colors.textSecondary),
            ),
            const SizedBox(height: TSpacing.lg),
            AppTextField(
              controller: _nom,
              label: tr('duel.name'),
              hint: tr('duel.name_hint'),
              prefixIcon: Icons.person_outline,
              maxLength: 20,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: TSpacing.md),
            if (_erreur != null) ...[
              Text(_erreur!,
                  textAlign: TextAlign.center,
                  style: TTypography.bodyMd(color: TColors.error)),
              const SizedBox(height: TSpacing.md),
            ],
            if (cote)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: creer),
                  const SizedBox(width: TSpacing.lg),
                  Expanded(child: rejoindre),
                ],
              )
            else ...[
              if (widget.peutCreer) ...[
                creer,
                const SizedBox(height: TSpacing.lg),
              ],
              rejoindre,
            ],
          ],
        ),
      ),
    );
  }

  Widget _bloc(String titre, List<Widget> enfants) => AppCard.glass(
        padding: const EdgeInsets.all(TSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titre,
                style: TTypography.titleMd(
                    color: TColors.of(context).textPrimary)),
            const SizedBox(height: TSpacing.md),
            ...enfants,
          ],
        ),
      );

  Widget _bouton({
    required bool principal,
    required String libelle,
    required IconData icone,
    required String action,
    required VoidCallback onPressed,
  }) {
    final fabrique = principal ? AppButton.primary : AppButton.secondary;
    return fabrique(
      label: libelle,
      icon: icone,
      fullWidth: true,
      isLoading: _enCours == action,
      onPressed: _enCours == null ? onPressed : null,
    );
  }
}
