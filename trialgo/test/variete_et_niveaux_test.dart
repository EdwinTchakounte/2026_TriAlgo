// =============================================================
// FICHIER : test/variete_et_niveaux_test.dart
// ROLE   : Garantir que les niveaux se distinguent et que les
//          cartes tournent, sur la structure des vrais jeux
// =============================================================
//
// Remarque d'un joueur (decembre 2026) : « les combinaisons issues
// des memes cartes revenaient le plus, manquant la diversite ».
//
// Mesure sur « MixAlgo Puzzle 1 » avant correction : du niveau 7 au
// niveau 20, une partie de 12 questions tournait sur 5 trios, la meme
// carte revenait jusqu'a dix fois, et 36 cartes sur 107 ne sortaient
// jamais dans un trio.
//
// mixalgo_puzzle_1.json est la STRUCTURE de ce jeu (identifiants
// remplaces, aucun nom de carte).
// =============================================================

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:trialgo/core/constants/plan_niveaux.dart';
import 'package:trialgo/data/services/graph_sync_service.dart';
import 'package:trialgo/domain/entities/graph_card_entity.dart';
import 'package:trialgo/domain/entities/graph_node_entity.dart';
import 'package:trialgo/domain/repositories/graph_repository.dart';
import 'package:trialgo/domain/usecases/build_graph_usecase.dart';
import 'package:trialgo/domain/usecases/generate_game_question_usecase.dart';

Future<GraphSyncService> _charger(String fixture) async {
  final donnees = jsonDecode(
      File('test/fixtures/$fixture.json').readAsStringSync()) as Map;
  final service = GraphSyncService(
    repository: _Depot(
      [
        for (final c in donnees['cards'] as List)
          GraphCardEntity(
              id: c['id'], label: c['label'], imagePath: 'https://x/${c['id']}'),
      ],
      [
        for (final n in donnees['nodes'] as List)
          GraphNodeEntity(
            id: n['id'],
            nodeIndex: n['node_index'],
            emettriceId: n['emettrice_id'],
            parentNodeId: n['parent_node_id'],
            cableId: n['cable_id'],
            receptriceId: n['receptrice_id'],
            depth: n['depth'],
          ),
      ],
    ),
    buildGraph: BuildGraphUseCase(),
  );
  await service.syncAndBuild(fixture);
  return service;
}

List<GameQuestion> _jouer(GenerateGameQuestionUseCase usecase, LevelConfig c) {
  usecase.nouvellePartie();
  return [
    for (final d in c.distances)
      usecase.call(distance: d, availableConfigs: c.configs)!,
  ];
}

int _repetitionMax(List<GameQuestion> partie) {
  final compte = <String, int>{};
  for (final q in partie) {
    for (final c in q.trioOrdonne) {
      // Par NOM : deux fiches d'une meme image sont une seule carte.
      compte[c.label] = (compte[c.label] ?? 0) + 1;
    }
  }
  return compte.values.reduce(math.max);
}

void main() {
  for (final jeu in ['mixalgo_puzzle_1', 'mixalgo_savane']) {
    group('Jeu reel $jeu', () {
      test('une partie ne repose jamais le meme trio', () async {
        final service = await _charger(jeu);
        for (var essai = 0; essai < 20; essai++) {
          final usecase = GenerateGameQuestionUseCase(service);
          final plan = service.logicalNodes!.plan;
          for (var n = 1; n <= plan.total + 3; n++) {
            final partie = _jouer(usecase, plan.config(n));
            final cles = partie.map((q) => q.trackingKey).toSet();
            expect(cles.length, partie.length, reason: 'niveau $n');
          }
        }
      });

      test('aucune carte n est martelee pendant une partie', () async {
        final service = await _charger(jeu);
        final plan = service.logicalNodes!.plan;
        final moyennes = <int, double>{};
        var parties = 0, trois = 0;
        for (var essai = 0; essai < 30; essai++) {
          final usecase = GenerateGameQuestionUseCase(service);
          for (var n = 1; n <= plan.total + 1; n++) {
            final max = _repetitionMax(_jouer(usecase, plan.config(n)));
            moyennes[n] = (moyennes[n] ?? 0) + max / 30;
            // Le tirage est aleatoire : une carte vue quatre fois arrive
            // moins d'une fois sur plusieurs milliers de parties. C'est
            // la FREQUENCE des repetitions qu'on verrouille.
            expect(max, lessThanOrEqualTo(4), reason: 'niveau $n');
            parties++;
            if (max >= 3) trois++;
          }
        }
        expect(trois / parties, lessThan(0.10));
        // ignore: avoid_print
        print('$jeu repetition max moyenne : '
            '${moyennes.map((k, v) => MapEntry(k, v.toStringAsFixed(1)))}');
      });

      test('presque toutes les cartes passent dans un trio', () async {
        final service = await _charger(jeu);
        final plan = service.logicalNodes!.plan;
        final utilisables = {
          for (final t in service.logicalNodes!.trios(1))
            for (final c in t.allCards) c.id,
        };
        for (var essai = 0; essai < 20; essai++) {
          final usecase = GenerateGameQuestionUseCase(service);
          final vues = <String>{};
          for (var n = 1; n <= plan.total; n++) {
            for (final q in _jouer(usecase, plan.config(n))) {
              vues.addAll(q.trioOrdonne.map((c) => c.id));
            }
          }
          expect(vues.length / utilisables.length, greaterThan(0.95));
        }
      });

      test('la difficulte ne redescend jamais', () async {
        final plan = (await _charger(jeu)).logicalNodes!.plan;
        final suite = [...plan.niveaux, plan.maitre];
        // ignore: avoid_print
        print('$jeu : ${suite.map((c) => 'D${c.distance}'
            '${c.maitre ? '*' : ''}/${c.configs.join()}/${c.questions}q').join('  ')}');
        for (var i = 1; i < suite.length; i++) {
          final avant = suite[i - 1], apres = suite[i];
          expect(apres.distance, greaterThanOrEqualTo(avant.distance));
          expect(apres.basePoints, greaterThanOrEqualTo(avant.basePoints));
          expect(apres.questions, greaterThanOrEqualTo(avant.questions));
        }
      });
    });
  }

  // Le vrai jeu contient dix images saisies deux fois. Toucher la
  // bonne image pouvait etre compte faux.
  test('une image en double ne sert jamais de piege', () async {
    final service = await _charger('mixalgo_puzzle_1');
    final plan = service.logicalNodes!.plan;
    final noms = {for (final c in service.cards.values) c.id: c.label};
    final reponses = <String, Set<String>>{};
    String cle(String a, String b) => ([a, b]..sort()).join('|');
    for (var d = 1; d <= 5; d++) {
      for (final t in service.logicalNodes!.trios(d)) {
        final n = [for (final c in t.allCards) noms[c.id]!];
        for (var i = 0; i < 3; i++) {
          (reponses[cle(n[(i + 1) % 3], n[(i + 2) % 3])] ??= {}).add(n[i]);
        }
      }
    }
    var questions = 0, doublons = 0, pieges = 0;
    for (var essai = 0; essai < 30; essai++) {
      final usecase = GenerateGameQuestionUseCase(service);
      for (var n = 1; n <= plan.total + 1; n++) {
        for (final q in _jouer(usecase, plan.config(n))) {
          questions++;
          final vus = [...q.visibleCards, ...q.choices].map((c) => c.label);
          if (vus.toSet().length != 8) doublons++;
          final justes = reponses[cle(
              q.visibleCards[0].label, q.visibleCards[1].label)]!;
          if (q.choices.any((c) =>
              justes.contains(c.label) && !q.validAnswerIds.contains(c.id))) {
            pieges++;
          }
        }
      }
    }
    // ignore: avoid_print
    print('$questions questions, $doublons avec doublon, $pieges injustes');
    expect(doublons, 0);
    expect(pieges, 0);
  });

  test('apres le dernier niveau : mode Maitre, pas un retour en D1', () async {
    final plan = (await _charger('mixalgo_puzzle_1')).logicalNodes!.plan;
    final apres = plan.config(plan.total + 1);
    expect(apres.maitre, isTrue);
    expect(apres.distances.toSet(), {1, 2, 3});
    expect(apres.configs, ['A', 'B', 'C']);
    expect(plan.config(500).maitre, isTrue);
  });

  test('les trios deja joues attendent que les autres soient sortis',
      () async {
    final service = await _charger('mixalgo_puzzle_1');
    final usecase = GenerateGameQuestionUseCase(service);
    final plan = service.logicalNodes!.plan;
    final d1 = <String>[];
    for (final c in plan.niveaux.where((c) => c.distance == 1)) {
      d1.addAll(_jouer(usecase, c).map((q) => q.trackingKey));
    }
    expect(d1.length, lessThanOrEqualTo(65));
    expect(d1.toSet().length, d1.length,
        reason: 'aucune fusion D1 ne revient tant que la zone n est pas finie');
  });

  test('un niveau « A ou B » pose vraiment des deux', () async {
    final service = await _charger('mixalgo_puzzle_1');
    final usecase = GenerateGameQuestionUseCase(service)..nouvellePartie();
    final configs = [
      for (var i = 0; i < 10; i++)
        usecase.call(distance: 2, availableConfigs: const ['A', 'B'])!.config,
    ];
    expect(configs.where((c) => c == 'A').length, 5);
  });

  test('les etiquettes disent le role reel de chaque carte', () async {
    final pool = (await _charger('mixalgo_puzzle_1')).logicalNodes!;
    for (final k in [1, 2, 3]) {
      for (final trio in pool.trios(k)) {
        final cables = trio.sourceNodes.map((n) => n.cableId).toSet();
        final receptrices = trio.sourceNodes.map((n) => n.receptriceId).toSet();
        for (var i = 0; i < 3; i++) {
          final id = trio.allCards[i].id;
          switch (trio.roles[i]) {
            case 0:
              expect(id, trio.sourceNodes.first.effectiveEmettriceId);
            case 1:
              expect(cables, contains(id));
            default:
              expect(receptrices, contains(id));
          }
        }
        expect(trio.roles.last, 2, reason: 'la receptrice finale ferme le trio');
      }
    }
  });

  test('un jeu minuscule reste jouable', () {
    final plan =
        PlanNiveaux(chaines: const [2, 1, 0, 0, 0], trios: const [2, 5, 0, 0, 0]);
    for (final c in [...plan.niveaux, plan.maitre]) {
      expect(c.questions, greaterThanOrEqualTo(5));
      expect(c.threshold, inInclusiveRange(1, c.questions));
    }
    expect(plan.niveaux.map((c) => c.distance).toSet(), {1, 2});
  });
}

class _Depot implements GraphRepository {
  _Depot(this.cartes, this.noeuds);
  final List<GraphCardEntity> cartes;
  final List<GraphNodeEntity> noeuds;

  @override
  Future<List<GraphCardEntity>> getAllCards(String gameId) async => cartes;
  @override
  Future<List<GraphNodeEntity>> getAllNodes(String gameId) async => noeuds;
  @override
  noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
