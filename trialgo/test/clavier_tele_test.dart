// =============================================================
// FICHIER : test/clavier_tele_test.dart
// ROLE    : Verrouiller la saisie dans le navigateur d'une television
// =============================================================
//
// Le 2026-12-20, sur une Samsung (Tizen 5.5), le formulaire de
// connexion s'affichait mais on ne pouvait rien y ecrire : Flutter
// web prenait la TV pour un PC et n'ouvrait jamais son clavier.
// Aucune tentative de connexion n'a atteint le serveur.
//
// Ces tests fixent : la reconnaissance des televisions, et une
// saisie complete a la telecommande seule (fleches + OK) avec le
// clavier du jeu, filtres des champs compris.
// =============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trialgo/core/platform/ecran_tele.dart';
import 'package:trialgo/presentation/widgets/core/app_button.dart';
import 'package:trialgo/presentation/widgets/core/app_text_field.dart';
import 'package:trialgo/presentation/widgets/core/clavier_tele.dart';
import 'package:trialgo/presentation/widgets/core/tv_focusable.dart';

/// Les agents utilisateurs reels releves dans les journaux du serveur.
const _samsung = 'Mozilla/5.0 (SMART-TV; Linux; Tizen 5.5) AppleWebKit/537.36 '
    '(KHTML, like Gecko) SamsungBrowser/3.0 Chrome/94.0.4606.31 TV Safari/537.36';
const _lg = 'Mozilla/5.0 (Web0S; Linux/SmartTV) AppleWebKit/537.36 (KHTML, '
    'like Gecko) Chrome/79.0.3945.79 Safari/537.36 WebAppManager';
const _pc = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like '
    'Gecko) Chrome/131.0.0.0 Safari/537.36';
const _telephone = 'Mozilla/5.0 (Linux; Android 14; SM-S911B) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

Widget _app(Widget enfant) => MaterialApp(
      shortcuts: kRaccourcisApplication,
      home: Scaffold(body: SingleChildScrollView(child: enfant)),
    );

/// Appuie sur OK avec le focus courant, puis laisse le dialogue s'ouvrir.
Future<void> _ok(WidgetTester t) async {
  await t.sendKeyEvent(LogicalKeyboardKey.select);
  await t.pumpAndSettle();
}

/// Tape [texte] au clavier du jeu en touchant ses touches.
Future<void> _taper(WidgetTester t, String texte) async {
  for (final c in texte.split('')) {
    await t.tap(find.descendant(
      of: find.byType(ClavierTele),
      matching: find.text(c),
    ));
    await t.pump();
  }
}

void main() {
  test('les televisions sont reconnues, pas les PC ni les telephones', () {
    expect(agentEstTele(_samsung), isTrue);
    expect(agentEstTele(_lg), isTrue);
    expect(agentEstTele(_pc), isFalse);
    expect(agentEstTele(_telephone), isFalse);
  });

  group('dans le navigateur d\'une television', () {
    setUp(() => estNavigateurTelePourTest = true);
    tearDown(() => estNavigateurTelePourTest = null);

    testWidgets('connexion complete a la telecommande', (t) async {
      final email = TextEditingController();
      final mdp = TextEditingController();
      var envois = 0;
      await t.pumpWidget(_app(Column(children: [
        AppTextField(controller: email, label: 'Email', hint: 'tu@exemple.com'),
        AppTextField(controller: mdp, label: 'Mot de passe', obscure: true,
            onSubmitted: (_) => envois++),
        AppButton(label: 'Se connecter', onPressed: () => envois++),
      ])));

      // Le champ ne prend jamais le focus du navigateur : c'est lui
      // qui, sur la TV, n'ouvrait aucun clavier.
      expect(find.byType(EditableText), findsNWidgets(2));
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(FocusManager.instance.primaryFocus?.context?.widget,
          isNot(isA<EditableText>()));

      // Email : OK ouvre le clavier du jeu, titre du champ rappele.
      await _ok(t);
      expect(find.byType(ClavierTele), findsOneWidget);
      expect(find.descendant(of: find.byType(ClavierTele), matching: find.text('Email')),
          findsOneWidget);
      await _taper(t, 'ab');
      await t.tap(find.text('@'));
      await t.tap(find.text('.com'));
      await t.pump();
      await t.tap(find.byKey(const Key('clavier_valider')));
      await t.pumpAndSettle();
      expect(find.byType(ClavierTele), findsNothing);
      expect(email.text, 'ab@.com');
      expect(envois, 0, reason: "valider l'email n'envoie pas le formulaire");

      // Le focus est passe au mot de passe : OK, et il s'affiche masque.
      await _ok(t);
      expect(find.byType(ClavierTele), findsOneWidget);
      await _taper(t, 'x1');
      expect(find.text('••|'), findsOneWidget);
      await t.tap(find.text('Afficher'));
      await t.pump();
      expect(find.text('x1|'), findsOneWidget);
      // Validation aux fleches et a OK seulement : depuis le "a" qui a
      // le focus, Bas descend jusqu'a la rangee Annuler / Valider.
      for (var i = 0; i < 5; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pump();
      }
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      await _ok(t);
      expect(find.byType(ClavierTele), findsNothing);
      expect(mdp.text, 'x1');

      // Puis le bouton de connexion.
      await t.pump();
      await _ok(t);
      expect(envois, 1);
    });

    testWidgets('le code de duel passe par les filtres du champ', (t) async {
      final code = TextEditingController();
      final vus = <String>[];
      await t.pumpWidget(_app(AppTextField(
        controller: code,
        maxLength: 4,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
          TextInputFormatter.withFunction(
              (_, n) => n.copyWith(text: n.text.toUpperCase())),
        ],
        onChanged: vus.add,
      )));
      await t.tap(find.byKey(const Key('champ_tele')));
      await t.pumpAndSettle();
      await _taper(t, 'k7-x9z');
      await t.tap(find.byKey(const Key('clavier_valider')));
      await t.pumpAndSettle();
      expect(code.text, 'K7X9', reason: 'tiret retire, majuscules, 4 signes');
      expect(vus, ['K7X9']);
    });

    testWidgets('Annuler garde le texte d\'avant ; un clavier branche tape', (t) async {
      final c = TextEditingController(text: 'abc');
      await t.pumpWidget(_app(AppTextField(controller: c)));
      await t.tap(find.byKey(const Key('champ_tele')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('clavier_effacer')));
      await t.tap(find.text('Annuler'));
      await t.pumpAndSettle();
      expect(c.text, 'abc');

      await t.tap(find.byKey(const Key('champ_tele')));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.sendKeyEvent(LogicalKeyboardKey.digit4);
      await t.pump();
      await t.tap(find.byKey(const Key('clavier_valider')));
      await t.pumpAndSettle();
      expect(c.text, 'abc4');
    });

    testWidgets('un champ desactive n\'ouvre rien', (t) async {
      final c = TextEditingController();
      await t.pumpWidget(_app(AppTextField(controller: c, enabled: false)));
      await t.tap(find.byKey(const Key('champ_tele')));
      await t.pumpAndSettle();
      expect(find.byType(ClavierTele), findsNothing);
    });
  });

  testWidgets('hors television, le champ reste un champ normal', (t) async {
    estNavigateurTelePourTest = false;
    addTearDown(() => estNavigateurTelePourTest = null);
    final c = TextEditingController();
    await t.pumpWidget(_app(AppTextField(controller: c)));
    expect(find.byKey(const Key('champ_tele')), findsNothing);
    await t.enterText(find.byType(TextField), 'normal');
    expect(c.text, 'normal');
  });
}
