// =============================================================
// FICHIER : test/duel_test.dart
// ROLE    : Duels : questions fabriquees, suivi de salle, affichage
// =============================================================

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:trialgo/data/datasources/http/http_duels_datasource.dart';
import 'package:trialgo/data/services/duel_session.dart';
import 'package:trialgo/data/services/graph_sync_service.dart';
import 'package:trialgo/domain/entities/duel_state.dart';
import 'package:trialgo/domain/entities/graph_card_entity.dart';
import 'package:trialgo/domain/entities/graph_node_entity.dart';
import 'package:trialgo/domain/repositories/graph_repository.dart';
import 'package:trialgo/domain/usecases/build_graph_usecase.dart';
import 'package:trialgo/domain/usecases/preparer_duel_usecase.dart';
import 'package:trialgo/presentation/wireframes/t_locale.dart';
import 'package:trialgo/presentation/wireframes/widgets/duel/duel_plateau.dart';
import 'package:trialgo/presentation/wireframes/widgets/game/carte_mixalgo.dart';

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

Future<GraphSyncService> _charger(String fixture) async {
  final d = jsonDecode(File('test/fixtures/$fixture.json').readAsStringSync())
      as Map;
  final service = GraphSyncService(
    repository: _Depot([
      for (final c in d['cards'] as List)
        GraphCardEntity(id: c['id'], label: c['label'], imagePath: ''),
    ], [
      for (final n in d['nodes'] as List)
        GraphNodeEntity(
          id: n['id'],
          nodeIndex: n['node_index'],
          emettriceId: n['emettrice_id'],
          parentNodeId: n['parent_node_id'],
          cableId: n['cable_id'],
          receptriceId: n['receptrice_id'],
          depth: n['depth'],
        ),
    ]),
    buildGraph: BuildGraphUseCase(),
  );
  await service.syncAndBuild(fixture);
  return service;
}

DuelState _etat(DuelPhase phase,
    {int numero = 1, int manche = 1, String? monChoix, int ms = 12000}) {
  final cartes = [for (var i = 0; i < 9; i++) DuelCarte('$i', 'C$i', '', '')];
  final revele = phase == DuelPhase.reveal;
  final enJeu = phase == DuelPhase.question || revele;
  return DuelState(
    code: 'K7P4',
    jeu: 'Jeu',
    difficulte: 'facile',
    phase: phase,
    manche: manche,
    secondes: 20,
    restant: Duration(milliseconds: ms),
    joueurs: [
      DuelJoueur(
          place: 1, nom: 'Un nom vraiment long', moi: true, createur: true,
          score: 1980, aRepondu: monChoix != null,
          gagnes: revele ? 187 : null, aJuste: revele ? true : null),
      const DuelJoueur(place: 2, nom: 'Ben', score: 1980, enLigne: false),
      const DuelJoueur(place: 3, nom: 'Chloe', score: 100),
    ],
    question: !enJeu
        ? null
        : DuelQuestion(
            numero: numero,
            total: 10,
            distance: 1,
            roles: const [0, 1, 2],
            masquee: 2,
            trio: [cartes[0], cartes[1], revele ? cartes[2] : null],
            choix: cartes.sublist(2, 8),
            monChoix: monChoix,
            justes: revele ? {'2'} : null,
          ),
  );
}

class _FauxApi implements HttpDuelsDatasource {
  Future<DuelState> Function() surEtat;
  Future<DuelState> Function(String carte) surReponse;
  int sondages = 0;
  final reponses = <String>[];
  _FauxApi(this.surEtat, this.surReponse);

  @override
  Future<DuelState> etat(String code) {
    sondages++;
    return surEtat();
  }

  @override
  Future<DuelState> repondre(
      String code, int manche, int question, String carteId) {
    reponses.add(carteId);
    return surReponse(carteId);
  }

  @override
  noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('Questions du duel', () {
    for (final jeu in ['mixalgo_puzzle_1', 'mixalgo_savane']) {
      for (final niveau in DuelDifficulte.values) {
        test('$jeu ${niveau.name} : acceptables par le serveur et variees',
            () async {
          final service = await _charger(jeu);
          for (var essai = 0; essai < 30; essai++) {
            final qs = PreparerDuelUseCase(service)(niveau)!;
            expect(qs.length, 10);
            final trios = <String>{};
            for (final q in qs) {
              final trio = (q['trio'] as List).cast<String>();
              final choix = (q['choices'] as List).cast<String>();
              final justes = (q['valid'] as List).cast<String>();
              final masquee = q['masked'] as int;
              expect(trio.toSet().length, 3);
              expect(choix.toSet().length, 6);
              expect(justes, contains(trio[masquee]));
              expect(choix, containsAll(justes));
              for (var i = 0; i < 3; i++) {
                if (i != masquee) expect(choix, isNot(contains(trio[i])));
              }
              expect((q['roles'] as List).toSet().length <= 3, isTrue);
              trios.add(trio.join('|'));
            }
            expect(trios.length, 10, reason: 'aucun trio repete');
          }
        });
      }
    }
  });

  group('Suivi de la salle', () {
    testWidgets('une reponse perdue est renvoyee, une seule carte comptee',
        (tester) async {
      var pannes = 2;
      final api = _FauxApi(
        () async => _etat(DuelPhase.question),
        (c) async {
          if (pannes-- > 0) throw const SocketException('coupure');
          return _etat(DuelPhase.question, monChoix: c);
        },
      );
      final s = DuelSession(api, _etat(DuelPhase.question));
      s.repondre('2');
      expect(s.monChoix, '2', reason: 'affichee sans attendre');
      s.repondre('3');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      expect(api.reponses, ['2', '2', '2']);
      expect(s.monChoix, '2');
      s.dispose();
    });

    testWidgets('une reponse lente ne ramene pas en arriere', (tester) async {
      final lente = Future.delayed(const Duration(seconds: 3),
          () => _etat(DuelPhase.question, numero: 1));
      var premier = true;
      final api = _FauxApi(() {
        if (!premier) return Future.value(_etat(DuelPhase.question, numero: 2));
        premier = false;
        return lente;
      },
          (c) async => _etat(DuelPhase.question, numero: 2));
      final s = DuelSession(api, _etat(DuelPhase.question));
      await tester.pump(const Duration(milliseconds: 1100)); // sondage parti
      s.repondre('2');
      await tester.pump(const Duration(milliseconds: 10));
      expect(s.etat.question!.numero, 2);
      await tester.pump(const Duration(seconds: 4));
      expect(s.etat.question!.numero, 2);
      s.dispose();
    });

    testWidgets('coupure signalee puis reparee', (tester) async {
      var coupe = true;
      final api = _FauxApi(
        () async => coupe
            ? throw const SocketException('x')
            : _etat(DuelPhase.question),
        (c) async => _etat(DuelPhase.question),
      );
      final s = DuelSession(api, _etat(DuelPhase.question));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(s.connexionPerdue, isTrue);
      coupe = false;
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(s.connexionPerdue, isFalse);
      s.dispose();
    });

    testWidgets('salle fermee : le sondage s arrete', (tester) async {
      final api = _FauxApi(() async => throw const DuelRefus(404, 'fermee'),
          (c) async => _etat(DuelPhase.question));
      final s = DuelSession(api, _etat(DuelPhase.lobby));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(s.salleFermee, isTrue);
      expect(api.sondages, 1);
      s.dispose();
    });
  });

  group('Affichage', () {
    for (final (nom, taille) in [
      ('petit telephone', const Size(340, 620)),
      ('telephone', const Size(412, 900)),
      ('television', const Size(960, 540)),
      ('PC', const Size(1366, 768)),
    ]) {
      testWidgets('$nom : toutes les phases sans debordement', (tester) async {
        tester.view.physicalSize = taille;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        String? touche;
        for (final e in [
          _etat(DuelPhase.countdown),
          _etat(DuelPhase.question),
          _etat(DuelPhase.question, monChoix: '3'),
          _etat(DuelPhase.reveal, monChoix: '3'),
        ]) {
          await tester.pumpWidget(TLocale(
            language: AppLanguage.fr,
            child: MaterialApp(
              home: DuelPlateau(
                etat: e,
                restant: e.restant,
                monChoix: e.question?.monChoix,
                connexionPerdue: false,
                onChoisir: (c) => touche = c,
                onQuitter: () {},
              ),
            ),
          ));
          await tester.pump(const Duration(milliseconds: 600));
          expect(tester.takeException(), isNull);
          if (e.phase == DuelPhase.question) {
            final cartes = find.byType(CarteMixalgo);
            expect(cartes, findsNWidgets(9));
            for (var i = 3; i < 9; i++) {
              final r = tester.getRect(cartes.at(i));
              expect(r.bottom, lessThanOrEqualTo(taille.height),
                  reason: 'les six choix tiennent sans defiler');
            }
            touche = null;
            await tester.tap(cartes.at(4));
            expect(touche, e.question!.monChoix == null ? '3' : isNull);
          }
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }

    test('egalite : deux premiers, puis un troisieme', () {
      final e = _etat(DuelPhase.finished);
      expect([for (final j in e.classement) e.rang(j)], [1, 1, 3]);
    });
  });
}
