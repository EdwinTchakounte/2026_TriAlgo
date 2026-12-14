// =============================================================
// FICHIER : test/plateau_et_cartes_test.dart
// ROLE   : Verrouiller la refonte visuelle du jeu (decembre 2026)
// =============================================================
//
// 1. Le « ? » est pose A SA PLACE dans E + C = R. Avant, la carte
//    masquee etait toujours rangee en troisieme : un cable manquant
//    s'affichait apres le « = » sous l'etiquette « Receptrice ».
// 2. Chaque effet sonore a son fichier embarque (assets/sons/).
// 3. La carte MIXALGO porte l'etiquette de son role, montre le dos
//    quand elle est a trouver, et repond au tap.
// 4. Le logo MIXALGO se construit dans les deux themes.
// =============================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trialgo/data/services/audio_service.dart';
import 'package:trialgo/domain/entities/graph_card_entity.dart';
import 'package:trialgo/domain/entities/logical_node_entity.dart';
import 'package:trialgo/domain/usecases/generate_game_question_usecase.dart';
import 'package:trialgo/presentation/widgets/core/logo_mixalgo.dart';
import 'package:trialgo/presentation/wireframes/widgets/game/carte_mixalgo.dart';

GraphCardEntity _carte(String id) => GraphCardEntity(
      id: id,
      label: id,
      imagePath: 'https://exemple.test/$id.jpg',
    );

GameQuestion _question(String config) {
  final e = _carte('E');
  final c = _carte('C');
  final r = _carte('R');
  final noeud = LogicalNodeEntity(
    trackingKey: 'D1#N1',
    distance: 1,
    cardA: e,
    cardB: c,
    cardC: r,
    sourceNodes: const [],
  );
  final (visibles, masquee) = switch (config) {
    'B' => ([e, r], c),
    'C' => ([c, r], e),
    _ => ([e, c], r),
  };
  return GameQuestion(
    visibleCards: visibles,
    maskedCard: masquee,
    choices: [masquee],
    correctCardId: masquee.id,
    validAnswerIds: {masquee.id},
    sourceLogicalNode: noeud,
    config: config,
  );
}

void main() {
  group('Le « ? » est a sa place dans E + C = R', () {
    test('config A : la receptrice manque, place 2', () {
      expect(_question('A').placeMasquee, 2);
    });
    test('config B : le cable manque, place 1 (entre + et =)', () {
      expect(_question('B').placeMasquee, 1);
    });
    test('config C : l emettrice manque, place 0', () {
      expect(_question('C').placeMasquee, 0);
    });
    test('l ordre du trio est toujours E, C, R quelle que soit la config', () {
      for (final config in ['A', 'B', 'C']) {
        final q = _question(config);
        expect(q.trioOrdonne.map((c) => c.id).toList(), ['E', 'C', 'R']);
        // La carte a la place masquee est bien la carte masquee.
        expect(q.trioOrdonne[q.placeMasquee].id, q.maskedCard.id);
      }
    });
  });

  test('chaque effet sonore a son fichier dans assets/sons/', () {
    for (final effet in SoundEffect.values) {
      final chemin = AudioService.fichierDe(effet);
      expect(chemin, isNotNull, reason: '$effet sans fichier');
      expect(File('assets/$chemin').existsSync(), isTrue,
          reason: 'assets/$chemin absent');
    }
  });

  testWidgets('la carte porte l etiquette de son role et repond au tap',
      (t) async {
    var taps = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: CarteMixalgo(
            largeur: 140,
            nom: 'KEZEU',
            imageUrl: null,
            role: RoleCarte.cable,
            libelleRole: 'Câble',
            onTap: () => taps++,
          ),
        ),
      ),
    ));
    expect(find.text('CÂBLE'), findsOneWidget);
    expect(find.text('KEZEU'), findsWidgets);
    await t.tap(find.byType(CarteMixalgo));
    expect(taps, 1);
  });

  testWidgets('la carte a trouver se montre de dos avec un « ? »', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: CarteMixalgo(
            largeur: 140,
            nom: 'SECRET',
            role: RoleCarte.receptrice,
            libelleRole: 'Réceptrice',
            deDos: true,
          ),
        ),
      ),
    ));
    expect(find.text('?'), findsOneWidget);
    // Le nom de la carte cachee ne doit jamais apparaitre.
    expect(find.text('SECRET'), findsNothing);
  });

  for (final sombre in [true, false]) {
    testWidgets('le logo se construit en theme ${sombre ? 'sombre' : 'clair'}',
        (t) async {
      await t.pumpWidget(MaterialApp(
        theme: sombre ? ThemeData.dark() : ThemeData.light(),
        home: const Scaffold(body: Center(child: LogoMixalgo(height: 120))),
      ));
      expect(find.byType(LogoMixalgo), findsOneWidget);
      expect(find.bySemanticsLabel('MIXALGO'), findsOneWidget);
    });
  }
}
