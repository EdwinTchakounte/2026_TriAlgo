// =============================================================
// FICHIER : lib/presentation/wireframes/t_settings_page.dart
// ROLE   : Parametres de l'app (theme, audio, langue, a propos)
// COUCHE : Presentation > Wireframes
// =============================================================
//
// REFONTE :
// ---------
//   - PageScaffold + design system tokens
//   - Sections ordonnees : Apparence, Audio, Langue, Info, Compte
//   - Segmented control pour le theme (Clair / Sombre / Systeme)
//   - Segmented control pour la langue (FR / EN)
//   - Switches reactifs pour musique/SFX (via AudioService streams)
//   - Actions du compte : deconnexion (bouton rouge ghost)
// =============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:trialgo/presentation/widgets/core/tv_focusable.dart';
import 'package:trialgo/core/api/api_config.dart';
import 'package:trialgo/data/datasources/http/http_auth_datasource.dart';
import 'package:trialgo/core/design_system/tokens/colors.dart';
import 'package:trialgo/core/design_system/tokens/motion.dart';
import 'package:trialgo/core/design_system/tokens/radius.dart';
import 'package:trialgo/core/design_system/tokens/spacing.dart';
import 'package:trialgo/core/design_system/tokens/typography.dart';
import 'package:trialgo/presentation/providers/audio_provider.dart';
import 'package:trialgo/presentation/providers/profile_provider.dart';
import 'package:trialgo/presentation/widgets/core/app_card.dart';
import 'package:trialgo/presentation/widgets/core/page_scaffold.dart';
import 'package:trialgo/presentation/widgets/core/section_header.dart';
import 'package:trialgo/presentation/wireframes/t_app_state.dart';
import 'package:trialgo/presentation/wireframes/t_auth_gate.dart';
import 'package:trialgo/presentation/wireframes/t_collective_mode_page.dart';
import 'package:trialgo/presentation/wireframes/t_help_page.dart';
import 'package:trialgo/presentation/wireframes/t_legal_page.dart';
import 'package:trialgo/presentation/wireframes/t_locale.dart';
import 'package:trialgo/presentation/wireframes/t_tutorial_page.dart';

class TSettingsPage extends ConsumerStatefulWidget {
  const TSettingsPage({super.key});

  @override
  ConsumerState<TSettingsPage> createState() => _TSettingsPageState();
}

class _TSettingsPageState extends ConsumerState<TSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final tr = TLocale.of(context);
    final colors = TColors.of(context);

    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        return PageScaffold(
          title: tr('settings.title'),
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: TSpacing.xxl,
              vertical: TSpacing.lg,
            ),
            children: [
              // --- APPARENCE ---
              SectionHeader(title: tr('settings.section_appearance')),
              AppCard.glass(
                padding: const EdgeInsets.all(TSpacing.sm),
                child: _buildThemeToggle(colors, tr),
              ),
              const SizedBox(height: TSpacing.lg),

              // --- AUDIO ---
              SectionHeader(title: tr('settings.section_audio')),
              _buildAudioToggles(tr),
              const SizedBox(height: TSpacing.lg),

              // --- LANGUE ---
              SectionHeader(title: tr('settings.section_language')),
              AppCard.glass(
                padding: const EdgeInsets.all(TSpacing.sm),
                child: _buildLanguageToggle(colors),
              ),
              const SizedBox(height: TSpacing.lg),

              // --- OUTILS (mode collectif) ---
              // Le mode collectif est un verificateur de trios
              // (scan 3 cartes ou saisie numero), independant des
              // sessions de jeu. Accessible depuis ici pour la
              // decouverte + depuis la home.
              SectionHeader(title: tr('settings.section_tools')),
              AppCard.glass(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const TCollectiveModePage(),
                  ),
                ),
                child: _row(
                  icon: Icons.groups_rounded,
                  label: tr('settings.collective_mode'),
                  color: TColors.success,
                ),
              ),
              const SizedBox(height: TSpacing.lg),

              // --- INFORMATIONS ---
              SectionHeader(title: tr('settings.section_info')),
              AppCard.glass(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const TTutorialPage()),
                ),
                child: _row(
                  icon: Icons.school_outlined,
                  label: tr('settings.how_to_play'),
                  color: TColors.info,
                ),
              ),
              const SizedBox(height: TSpacing.sm),
              AppCard.glass(
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const THelpPage())),
                child: _row(
                  icon: Icons.help_outline_rounded,
                  label: tr('settings.help'),
                  color: TColors.primary,
                ),
              ),
              const SizedBox(height: TSpacing.sm),
              AppCard.glass(
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const TLegalPage())),
                child: _row(
                  icon: Icons.description_outlined,
                  label: tr('settings.legal'),
                  color: TColors.success,
                ),
              ),
              const SizedBox(height: TSpacing.lg),

              // --- COMPTE ---
              SectionHeader(title: tr('settings.section_account')),
              AppCard.glass(
                onTap: () => _confirmSignOut(context, tr),
                child: _row(
                  icon: Icons.logout_rounded,
                  label: tr('settings.sign_out'),
                  color: TColors.error,
                ),
              ),
              // Suppression du compte : exigence Google Play pour toute
              // app qui cree des comptes. Seulement en mode FastAPI,
              // le seul a disposer de la route serveur.
              if (ApiConfig.isFastApi) ...[
                const SizedBox(height: TSpacing.sm),
                AppCard.glass(
                  onTap: () => _confirmerSuppression(context, tr),
                  child: _row(
                    icon: Icons.delete_forever_rounded,
                    label: tr('settings.delete_account'),
                    color: TColors.error,
                  ),
                ),
              ],
              const SizedBox(height: TSpacing.xxl),

              // Version + marque.
              Text(
                'MIXALGO · v1.0.1',
                textAlign: TextAlign.center,
                style: TTypography.labelSm(color: colors.textTertiary),
              ),
              const SizedBox(height: TSpacing.xxl),
            ],
          ),
        );
      },
    );
  }

  // =============================================================
  // THEME TOGGLE (Clair / Sombre / Systeme)
  // =============================================================

  Widget _buildThemeToggle(TSurfaceColors colors, String Function(String) tr) {
    final current = appState.themeMode;
    return Row(
      children: [
        _segmentButton(
          label: tr('settings.theme_light'),
          icon: Icons.light_mode_outlined,
          selected: current == ThemeMode.light,
          onTap: () => appState.setThemeMode(ThemeMode.light),
        ),
        _segmentButton(
          label: tr('settings.theme_dark'),
          icon: Icons.dark_mode_outlined,
          selected: current == ThemeMode.dark,
          onTap: () => appState.setThemeMode(ThemeMode.dark),
        ),
        _segmentButton(
          label: tr('settings.theme_system'),
          icon: Icons.brightness_auto_outlined,
          selected: current == ThemeMode.system,
          onTap: () => appState.setThemeMode(ThemeMode.system),
        ),
      ],
    );
  }

  // =============================================================
  // LANGUE (FR / EN)
  // =============================================================

  Widget _buildLanguageToggle(TSurfaceColors colors) {
    final current = appState.language;
    return Row(
      children: [
        _segmentButton(
          label: 'Francais',
          icon: Icons.language,
          selected: current == AppLanguage.fr,
          onTap: () => appState.setLanguage(AppLanguage.fr),
        ),
        _segmentButton(
          label: 'English',
          icon: Icons.language,
          selected: current == AppLanguage.en,
          onTap: () => appState.setLanguage(AppLanguage.en),
        ),
      ],
    );
  }

  // =============================================================
  // AUDIO (music + SFX)
  // =============================================================

  Widget _buildAudioToggles(String Function(String) tr) {
    final audio = ref.read(audioServiceProvider);

    // StreamBuilder pour rester reactif aux changements.
    return Column(
      children: [
        StreamBuilder<bool>(
          stream: audio.musicEnabledStream,
          initialData: audio.musicEnabled,
          builder: (context, snap) {
            final enabled = snap.data ?? true;
            return _buildSwitchRow(
              icon: Icons.music_note_rounded,
              label: tr('settings.music'),
              color: TColors.info,
              value: enabled,
              onChanged: (v) {
                HapticFeedback.lightImpact();
                audio.setMusicEnabled(v);
              },
            );
          },
        ),
        const SizedBox(height: TSpacing.sm),
        StreamBuilder<bool>(
          stream: audio.sfxEnabledStream,
          initialData: audio.sfxEnabled,
          builder: (context, snap) {
            final enabled = snap.data ?? true;
            return _buildSwitchRow(
              icon: Icons.volume_up_rounded,
              label: tr('settings.sfx'),
              color: TColors.primary,
              value: enabled,
              onChanged: (v) {
                HapticFeedback.lightImpact();
                audio.setSfxEnabled(v);
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildSwitchRow({
    required IconData icon,
    required String label,
    required Color color,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final colors = TColors.of(context);
    return AppCard.glass(
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Color.fromARGB(
                0x26,
                color.r.round(),
                color.g.round(),
                color.b.round(),
              ),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: TSpacing.md),
          Expanded(
            child: Text(
              label,
              style: TTypography.titleMd(color: colors.textPrimary),
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: TColors.primary,
          ),
        ],
      ),
    );
  }

  // =============================================================
  // SEGMENT BUTTON (pour theme / langue)
  // =============================================================

  Widget _segmentButton({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = TColors.of(context);
    return Expanded(
      child: TvFocusable(
        onActivate: () => _activerOption(onTap),
        borderRadius: TRadius.mdAll,
        child: GestureDetector(
          onTap: () => _activerOption(onTap),
          child: AnimatedContainer(
            duration: TDuration.quick,
            height: 56,
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: selected ? TColors.primary : Colors.transparent,
              borderRadius: TRadius.mdAll,
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected ? colors.textOnBrand : colors.textSecondary,
                ),
                const SizedBox(height: TSpacing.xxs),
                Text(
                  label,
                  style: TTypography.labelMd(
                    color: selected ? colors.textOnBrand : colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =============================================================
  // ROW GENERIQUE (pour cartes de navigation)
  // =============================================================

  Widget _row({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    final colors = TColors.of(context);
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color.fromARGB(
              0x26,
              color.r.round(),
              color.g.round(),
              color.b.round(),
            ),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: TSpacing.md),
        Expanded(
          child: Text(
            label,
            style: TTypography.titleMd(color: colors.textPrimary),
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: colors.textTertiary),
      ],
    );
  }

  // =============================================================
  // SIGN OUT
  // =============================================================

  Future<void> _confirmSignOut(
    BuildContext context,
    String Function(String) tr,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: TRadius.xlAll),
        title: Text(tr('settings.sign_out_confirm_title')),
        content: Text(tr('settings.sign_out_confirm_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              tr('settings.sign_out'),
              style: const TextStyle(color: TColors.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await ref.read(profileProvider.notifier).signOut();
      if (!context.mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const TAuthGate()),
        (_) => false,
      );
    }
  }

  // =============================================================
  // SUPPRIMER LE COMPTE
  // =============================================================
  // Dialogue avec saisie du mot de passe (le serveur le redemande),
  // puis retour a l'ecran d'accueil non connecte. L'erreur du serveur
  // (mot de passe faux, dernier admin) s'affiche dans le dialogue,
  // qui reste ouvert pour corriger.
  Future<void> _confirmerSuppression(
    BuildContext context,
    String Function(String) tr,
  ) async {
    final supprime = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogueSuppression(tr: tr),
    );
    if (supprime != true || !context.mounted) return;
    await ref.read(profileProvider.notifier).signOut();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('settings.delete_account_done'))),
    );
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const TAuthGate()),
      (_) => false,
    );
  }
}

// Retour haptique puis action : partage par le toucher et par le
// bouton OK de la telecommande.
void _activerOption(VoidCallback onTap) {
  HapticFeedback.selectionClick();
  onTap();
}


// =============================================================
// Dialogue de suppression du compte
// =============================================================
// Widget a etat : il garde la saisie, l'indicateur d'envoi et le
// message d'erreur du serveur. Renvoie true par Navigator.pop
// quand le compte est supprime.
class _DialogueSuppression extends StatefulWidget {
  const _DialogueSuppression({required this.tr});
  final String Function(String) tr;

  @override
  State<_DialogueSuppression> createState() => _DialogueSuppressionState();
}

class _DialogueSuppressionState extends State<_DialogueSuppression> {
  final _motDePasse = TextEditingController();
  bool _envoi = false;
  String? _erreur;

  @override
  void dispose() {
    _motDePasse.dispose();
    super.dispose();
  }

  Future<void> _supprimer() async {
    if (_motDePasse.text.isEmpty || _envoi) return;
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      await HttpAuthDatasource().deleteAccount(password: _motDePasse.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _envoi = false;
        _erreur = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    return AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: TRadius.xlAll),
      title: Text(tr('settings.delete_account_title')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('settings.delete_account_body')),
          const SizedBox(height: TSpacing.md),
          TextField(
            controller: _motDePasse,
            obscureText: true,
            autofocus: true,
            enabled: !_envoi,
            decoration: InputDecoration(
              labelText: tr('settings.delete_account_password'),
              errorText: _erreur,
              errorMaxLines: 3,
            ),
            onSubmitted: (_) => _supprimer(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _envoi ? null : () => Navigator.of(context).pop(false),
          child: Text(tr('common.cancel')),
        ),
        TextButton(
          onPressed: _envoi ? null : _supprimer,
          child: _envoi
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  tr('settings.delete_account_confirm'),
                  style: const TextStyle(color: TColors.error),
                ),
        ),
      ],
    );
  }
}
