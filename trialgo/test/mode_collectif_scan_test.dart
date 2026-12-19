// =============================================================
// FICHIER : test/mode_collectif_scan_test.dart
// ROLE    : le scan du mode collectif valide les bons trios, et eux seuls
// =============================================================
// Joue sur la structure du vrai jeu, ou dix images ont deux fiches,
// donc deux QR possibles pour une seule carte visible.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trialgo/data/services/graph_sync_service.dart';
import 'package:trialgo/domain/entities/graph_card_entity.dart';
import 'package:trialgo/domain/entities/graph_node_entity.dart';
import 'package:trialgo/domain/repositories/graph_repository.dart';
import 'package:trialgo/domain/usecases/build_graph_usecase.dart';
import 'package:trialgo/domain/usecases/verify_trio_cards_usecase.dart';

class _Depot implements GraphRepository {
  final List<GraphCardEntity> cartes;
  final List<GraphNodeEntity> noeuds;
  _Depot(this.cartes, this.noeuds);

  @override
  Future<List<GraphCardEntity>> getAllCards(String gameId) async => cartes;

  @override
  Future<List<GraphNodeEntity>> getAllNodes(String gameId) async => noeuds;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late GraphSyncService service;
  late VerifyTrioCardsUseCase verifier;

  setUpAll(() async {
    final d = jsonDecode(File('test/fixtures/mixalgo_puzzle_1.json')
        .readAsStringSync()) as Map;
    service = GraphSyncService(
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
    await service.syncAndBuild('jeu');
    verifier = VerifyTrioCardsUseCase(service);
  });

  test('tout trio est valide, quels que soient l ordre et la fiche scannee',
      () {
    var scans = 0;
    for (final d in const [1, 2, 3]) {
      for (final trio in service.logicalNodes!.trios(d)) {
        final fiches = [
          for (final c in trio.allCards)
            service.cards.values.where((x) => x.nomVisible == c.nomVisible),
        ];
        for (final a in fiches[0]) {
          for (final b in fiches[1]) {
            for (final c in fiches[2]) {
              scans++;
              final r = verifier.verifyByCardIds([c.id, a.id, b.id]);
              expect(r.valid, isTrue, reason: '${a.label} ${b.label} ${c.label}');
            }
          }
        }
      }
    }
    expect(scans, greaterThan(240), reason: 'les doubles doivent etre couverts');
  });

  test('les autres combinaisons sont refusees', () {
    final bons = {
      for (final d in const [1, 2, 3])
        for (final t in service.logicalNodes!.trios(d))
          (t.allCards.map((c) => c.nomVisible).toList()..sort()).join('|'),
    };
    final cartes = service.cards.values.toList();
    for (var i = 0; i < cartes.length; i++) {
      final trio = [
        cartes[i],
        cartes[(i * 7 + 3) % cartes.length],
        cartes[(i * 13 + 11) % cartes.length],
      ];
      final noms = trio.map((c) => c.nomVisible).toList()..sort();
      expect(verifier.verifyByCardIds([for (final c in trio) c.id]).valid,
          noms.toSet().length == 3 && bons.contains(noms.join('|')),
          reason: '$noms');
    }
  });

  test('une meme carte deux fois est refusee', () {
    final t = service.logicalNodes!.trios(1).first.allCards;
    final r = verifier.verifyByCardIds([t[0].id, t[0].id, t[2].id]);
    expect(r.valid, isFalse);
  });
}
