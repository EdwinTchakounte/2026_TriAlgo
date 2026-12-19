// =============================================================
// FICHIER : lib/domain/usecases/preparer_duel_usecase.dart
// ROLE    : Fabriquer les questions d'un duel, chez le createur
// COUCHE  : Domain
// =============================================================
// Le duel reprend le generateur du solo : memes pieges equitables,
// meme variete de cartes, memes reponses multiples acceptees. Ecrire
// un second generateur sur le serveur aurait fait deux versions de la
// meme regle, qui auraient fini par diverger.
//
// Le generateur est NEUF a chaque partie et sans callback : un duel ne
// marque aucun trio comme "deja vu" dans la progression solo.
// =============================================================

import 'package:trialgo/data/services/graph_sync_service.dart';
import 'package:trialgo/domain/usecases/generate_game_question_usecase.dart';

enum DuelDifficulte {
  facile([1], ['A', 'B'], 20),
  moyen([1, 2], ['A', 'B'], 30),
  difficile([2, 3], ['B', 'C'], 40);

  /// Distances jouees a tour de role.
  final List<int> distances;

  /// Places masquees possibles (A : receptrice, B : cable, C : emettrice).
  final List<String> configs;
  final int secondes;

  const DuelDifficulte(this.distances, this.configs, this.secondes);
}

class PreparerDuelUseCase {
  static const int questions = 10;

  final GraphSyncService _sync;
  const PreparerDuelUseCase(this._sync);

  /// Les questions au format de l'API, ou null si le jeu n'a pas de
  /// trio ou pas assez de cartes.
  List<Map<String, dynamic>>? call(DuelDifficulte difficulte) {
    final pool = _sync.logicalNodes;
    if (pool == null || pool.trios(1).isEmpty) return null;

    // Un petit jeu n'a pas toujours de chaines : on retombe alors sur
    // la plus grande distance disponible en dessous.
    int disponible(int d) {
      while (d > 1 && pool.trios(d).isEmpty) {
        d--;
      }
      return d;
    }

    final generateur = GenerateGameQuestionUseCase(_sync)..nouvellePartie();
    final resultat = <Map<String, dynamic>>[];
    for (var i = 0; i < questions; i++) {
      final distance =
          disponible(difficulte.distances[i % difficulte.distances.length]);
      final q = generateur.call(
        distance: distance,
        availableConfigs: difficulte.configs,
      );
      if (q == null || q.choices.length < 3) return null;
      final choix = [for (final c in q.choices) c.id];
      resultat.add({
        'trio': [for (final c in q.trioOrdonne) c.id],
        'roles': q.roles,
        'masked': q.placeMasquee,
        'choices': choix,
        'valid': choix.where(q.validAnswerIds.contains).toList(),
        'distance': distance,
      });
    }
    return resultat;
  }
}
