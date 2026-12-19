// =============================================================
// FICHIER : test/vies_et_etoiles_test.dart
// ROLE   : Verrouiller le parcours « plus de vie -> echange -> jeu »
// =============================================================
//
// Constate en production : arrive a zero vie au niveau 7, le joueur
// lisait « echange des etoiles » sans aucun moyen de le faire depuis
// cet ecran. Aucun echange n'a jamais atteint le serveur.
// =============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:trialgo/data/services/profile_service.dart';
import 'package:trialgo/data/services/streak_service.dart';
import 'package:trialgo/presentation/providers/profile_provider.dart';
import 'package:trialgo/presentation/wireframes/t_locale.dart';
import 'package:trialgo/presentation/wireframes/widgets/home/echange_etoiles.dart';

/// Profil en memoire : aucun reseau.
class _Profil extends ProfileNotifier {
  int echanges = 0;
  int relectures = 0;

  _Profil(int vies, int etoiles) : super(ProfileService(), StreakService()) {
    _poser(vies, etoiles);
  }

  void _poser(int vies, int etoiles) => state = state.copyWith(
        general: {'stars': etoiles, 'stars_max': 50},
        gameStats: {'lives': vies, 'max_lives': 5},
      );

  @override
  Future<void> reload() async => relectures++;

  @override
  Future<void> refreshStars() async {}

  @override
  Future<Map<String, dynamic>?> exchangeStarsForLife({int cost = 10}) async {
    echanges++;
    _poser(state.lives + 1, state.stars - cost);
    return {'success': true};
  }
}

Future<void> _ouvrir(WidgetTester tester, _Profil profil) async {
  tester.view.physicalSize = const Size(960, 540);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [profileProvider.overrideWith((ref) => profil)],
    child: TLocale(
      language: AppLanguage.fr,
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => ref.read(profileProvider).lives > 0
                  ? ouvrirEchange(context)
                  : lancerPartie(context, ref, 7),
              child: const Text('jouer'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('jouer'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('sans vie, jouer relit le serveur puis ouvre l\'echange',
      (tester) async {
    final profil = _Profil(0, 4);
    await _ouvrir(tester, profil);

    expect(profil.relectures, 1);
    expect(find.byType(EchangeEtoilesDialog), findsOneWidget);
    expect(find.text('4/50'), findsOneWidget);
    // Dix etoiles necessaires : la raison est ecrite, rien ne part.
    expect(find.textContaining('Pas assez'), findsOneWidget);
    await tester.tap(find.text('Échanger'));
    expect(profil.echanges, 0);
  });

  testWidgets('avec assez d\'etoiles, l\'echange rend une vie',
      (tester) async {
    final profil = _Profil(1, 12);
    await _ouvrir(tester, profil);
    await tester.tap(find.text('Échanger'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(profil.echanges, 1);
    expect(profil.state.lives, 2);
    expect(profil.state.stars, 2);
    expect(find.byType(EchangeEtoilesDialog), findsNothing);
  });

  test('le compte a rebours suit le delai du serveur, pas son horloge', () {
    final heure = DateTime.now().add(const Duration(minutes: 12));
    final etat = AppProfileState(gameStats: {
      'lives': 2,
      'max_lives': 5,
      'lives_last_refill': '2020-01-01T00:00:00Z',
      'prochaine_vie': heure.toIso8601String(),
    });
    expect(etat.nextRefillAt, heure);
  });
}
