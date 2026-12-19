// =============================================================
// FICHIER : test/telecommande_tv_test.dart
// ROLE    : Verrouiller le pilotage a la telecommande (Android TV)
// =============================================================
//
// Sur une TV, il n'y a que les fleches, OK et Retour. Avant
// TvFocusable, AppButton et les cartes du jeu etaient batis sur un
// GestureDetector seul : inatteignables, le jeu etait injouable.
// Ces tests fixent les trois garanties dont depend le jeu sur TV.
// =============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trialgo/presentation/widgets/core/app_button.dart';
import 'package:trialgo/presentation/widgets/core/app_text_field.dart';
import 'package:trialgo/presentation/widgets/core/page_scaffold.dart';
import 'package:trialgo/presentation/widgets/core/tv_focusable.dart';

Widget _page(Widget enfant) => MaterialApp(home: Scaffold(body: Center(child: enfant)));

void main() {
  testWidgets('OK (select) declenche la zone qui a le focus', (t) async {
    var appuis = 0;
    await t.pumpWidget(_page(TvFocusable(
      autofocus: true,
      onActivate: () => appuis++,
      child: GestureDetector(onTap: () {}, child: const SizedBox(width: 80, height: 80)),
    )));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(appuis, 2);
  });

  testWidgets('les fleches passent d\'une zone a la suivante', (t) async {
    final appuis = <String>[];
    Widget zone(String nom, {bool auto = false}) => TvFocusable(
          autofocus: auto,
          onActivate: () => appuis.add(nom),
          child: const SizedBox(width: 80, height: 80),
        );
    await t.pumpWidget(_page(Row(
      mainAxisSize: MainAxisSize.min,
      children: [zone('gauche', auto: true), zone('droite')],
    )));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    expect(appuis, ['droite']);
  });

  testWidgets('une zone desactivee ne prend pas le focus', (t) async {
    final noeud = FocusNode();
    addTearDown(noeud.dispose);
    await t.pumpWidget(_page(TvFocusable(
      autofocus: true,
      focusNode: noeud,
      onActivate: null,
      child: const SizedBox(width: 80, height: 80),
    )));
    await t.pump();
    expect(noeud.hasFocus, isFalse);
  });

  testWidgets('AppButton s\'active a la telecommande', (t) async {
    var appuis = 0;
    await t.pumpWidget(_page(AppButton.primary(
      label: 'Jouer',
      autofocus: true,
      onPressed: () => appuis++,
    )));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pumpAndSettle();
    expect(appuis, 1);
  });

  testWidgets('on sort d\'un champ de saisie avec Haut et Bas', (t) async {
    final nom = TextEditingController();
    final code = TextEditingController();
    var appuis = 0;
    await t.pumpWidget(_page(Column(mainAxisSize: MainAxisSize.min, children: [
      AppTextField(controller: nom),
      AppTextField(controller: code),
      AppButton.primary(label: 'Rejoindre', onPressed: () => appuis++),
    ])));
    await t.tap(find.byType(TextField).first);
    await t.pump();
    bool dans(int i) => t
        .state<EditableTextState>(find.byType(EditableText).at(i))
        .widget
        .focusNode
        .hasFocus;
    expect(dans(0), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(dans(1), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(dans(0), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pumpAndSettle();
    expect(appuis, 1);
  });

  testWidgets('Retour : Bas mene au premier champ, OK respecte PopScope',
      (t) async {
    var demandes = 0;
    final cle = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(navigatorKey: cle, home: const SizedBox()));
    cle.currentState!.push(MaterialPageRoute(
      builder: (_) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (_, _) => demandes++,
        child: PageScaffold(
          title: 'Duel',
          child: Column(children: [
            const AppTextField(prefixIcon: Icons.person),
            AppButton.primary(
                label: 'Rejoindre', fullWidth: true, onPressed: () {}),
          ]),
        ),
      ),
    ));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byTooltip('Retour'));
    await t.pump();
    expect(demandes, 1);
    expect(find.text('Duel'), findsOneWidget);

    Focus.of(t.element(find.byIcon(Icons.arrow_back_rounded))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(
        t
            .state<EditableTextState>(find.byType(EditableText))
            .widget
            .focusNode
            .hasFocus,
        isTrue);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  test('les fleches deplacent le focus, web compris', () {
    final fleches = kRaccourcisApplication.entries.where((e) =>
        e.key is SingleActivator &&
        !(e.key as SingleActivator).control &&
        (e.key as SingleActivator).trigger == LogicalKeyboardKey.arrowDown);
    // Une seule association : une cle en double laisserait le
    // defilement du web l'emporter.
    expect(fleches.length, 1);
    expect(fleches.single.value, isA<DirectionalFocusIntent>());
  });
}
