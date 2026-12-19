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
