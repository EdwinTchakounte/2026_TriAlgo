// =============================================================
// FICHIER : test/fusion_analyzer_test.dart
// ROLE    : Verrouiller l'analyse de 3 cartes du studio
// =============================================================
//
// FusionAnalyzer double cote client la route serveur
// POST /api/games/{gid}/nodes/analyze (app/nodes/analyzer.py). Les
// deux doivent appliquer la MEME regle : un trio de chaine contient
// toujours la receptrice finale R_k. Ce fichier rejoue cote Dart les
// cas que tests/test_noeuds.py verrouille cote serveur.
//
// Chaine de reference : N1 = A + B = C, puis N2 = (C) + D = E.
// =============================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:trialgo_admin/domain/entities/card_type.dart';
import 'package:trialgo_admin/domain/entities/game_card.dart';
import 'package:trialgo_admin/domain/entities/game_node.dart';
import 'package:trialgo_admin/domain/services/fusion_analyzer.dart';

final _date = DateTime(2026, 11, 30);

GameCard _carte(String id) => GameCard(
      id: id,
      gameId: 'jeu',
      label: id,
      imagePath: '$id.jpg',
      type: CardType.emettrice,
      createdAt: _date,
    );

final _cartes = {for (final id in ['A', 'B', 'C', 'D', 'E']) id: _carte(id)};

final _n1 = GameNode(
  id: 'N1',
  gameId: 'jeu',
  nodeIndex: 1,
  emettriceId: 'A',
  cableId: 'B',
  receptriceId: 'C',
  parentNodeId: null,
  depth: 1,
  createdAt: _date,
);

final _n2 = GameNode(
  id: 'N2',
  gameId: 'jeu',
  nodeIndex: 2,
  emettriceId: null, // heritee : la receptrice de N1
  cableId: 'D',
  receptriceId: 'E',
  parentNodeId: 'N1',
  depth: 2,
  createdAt: _date,
);

FusionAnalysisResult _analyser(List<String> ids) => FusionAnalyzer.analyze(
      selectedCards: [for (final id in ids) _cartes[id]!],
      nodes: [_n1, _n2],
      allCards: _cartes.values.toList(),
    );

void main() {
  test('fusion directe, emettrice heritee deduite du parent', () {
    final r = _analyser(['C', 'D', 'E']);
    expect(r.kind, FusionAnalysisKind.directLink);
    expect(r.involvedNodes.single.id, 'N2');
  });

  test('chainage qui contient la receptrice finale', () {
    final r = _analyser(['A', 'B', 'E']);
    expect(r.kind, FusionAnalysisKind.chainedLink);
    expect(r.involvedNodes.map((n) => n.id), ['N1', 'N2']);
  });

  test('chainage SANS la receptrice finale : aucun lien (regle R_k)', () {
    // A, B et D sont tous dans la chaine, mais sans E ce trio ne
    // mene a aucun resultat.
    final r = _analyser(['A', 'B', 'D']);
    expect(r.kind, FusionAnalysisKind.noLink);
  });
}
