// =============================================================
// FICHIER : test/equilibrage_niveaux_test.dart
// ROLE   : Verrouiller l'equilibrage du jeu
// =============================================================
//
// CE QUE CES TESTS PROTEGENT
// --------------------------
// GameConstants calcule un LevelConfig complet (distance, configs,
// questions, seuil, points de base, vies par erreur, temps par tour).
// L'ecran de jeu en appliquait trois champs sur huit et codait le
// reste en dur. Consequences reelles :
//
//   - le seuil de reussite valait 4 quel que soit le niveau, alors
//     que la valeur exacte etait calculee ET affichee sur l'accueil.
//     Un niveau D5 de 15 questions se validait avec 4 bonnes
//     reponses, et le niveau suivant etait accorde la-dessus ;
//   - distanceMultiplier() et timeBonus() etaient ecrites et jamais
//     appelees : une question D5 rapportait autant qu'une D1 ;
//   - le palier de serie a 7 avait sa constante et aucun code.
//
// Ces tests portent sur des fonctions PURES : le calcul de score a
// ete sorti du widget precisement pour pouvoir etre verifie sans
// monter d'interface.
// =============================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:trialgo/core/constants/game_constants.dart';
import 'package:trialgo/core/constants/plan_niveaux.dart';

void main() {
  group('Progression des niveaux', () {
    // Un jeu complet, avec des chaines a toutes les distances.
    final complet = PlanNiveaux(
      chaines: const [80, 50, 30, 20, 15],
      trios: const [80, 250, 420, 540, 660],
    );

    test('la distance monte avec le niveau, sans en sauter', () {
      final distances = complet.niveaux.map((c) => c.distance).toList();
      expect(distances, [...distances]..sort());
      expect(distances.toSet(), {1, 2, 3, 4, 5});
      expect(complet.total, lessThan(100), reason: 'plafond du serveur');
    });

    test('le plan s adapte au contenu reellement disponible', () {
      final pauvre = PlanNiveaux(
        chaines: const [20, 0, 0, 0, 0],
        trios: const [20, 0, 0, 0, 0],
      );
      expect(pauvre.niveaux.every((c) => c.distance == 1), isTrue,
          reason: 'sans chaine D2, aucun niveau ne doit viser D2');
    });

    test('le seuil de reussite est proportionnel au nombre de questions', () {
      for (final config in [...complet.niveaux, complet.maitre]) {
        expect(config.threshold, greaterThan(config.questions ~/ 2));
        expect(config.threshold, lessThanOrEqualTo(config.questions));
        expect(config.threshold, greaterThan(4));
      }
    });

    test('les points montent avec la profondeur', () {
      expect(complet.niveaux.last.basePoints,
          greaterThan(complet.config(1).basePoints));
    });
  });

  group('Score d une bonne reponse', () {
    test('la profondeur est recompensee', () {
      int score(int distance) => GameConstants.scoreForCorrectAnswer(
            basePoints: 20,
            distance: distance,
            elapsedSeconds: 10,
            maxSeconds: 40,
            streak: 1,
          );

      // C'est le bug d'origine : sans multiplicateur, ces cinq
      // valeurs etaient identiques.
      final scores = [1, 2, 3, 4, 5].map(score).toList();
      for (var i = 1; i < scores.length; i++) {
        expect(
          scores[i],
          greaterThan(scores[i - 1]),
          reason: 'D${i + 1} doit rapporter plus que D$i (obtenu $scores)',
        );
      }
      expect(scores.last, scores.first * 3, reason: 'D5 = x3,0 de D1');
    });

    test('la rapidite est recompensee', () {
      int score(int elapsed) => GameConstants.scoreForCorrectAnswer(
            basePoints: 20,
            distance: 1,
            elapsedSeconds: elapsed,
            maxSeconds: 40,
            streak: 1,
          );

      expect(score(5), greaterThan(score(15)));   // turbo > rapide
      expect(score(15), greaterThan(score(25)));  // rapide > normal
      expect(score(25), greaterThan(score(35)));  // normal > lent
    });

    test('les deux paliers de serie existent', () {
      expect(GameConstants.streakBonus(0), 0);
      expect(GameConstants.streakBonus(2), 0);
      expect(GameConstants.streakBonus(3), 10);
      expect(GameConstants.streakBonus(6), 10);
      expect(
        GameConstants.streakBonus(7),
        25,
        reason: 'le palier renforce avait sa constante et aucun code',
      );
    });

    test('un niveau profond et rapide bat largement un debut de partie', () {
      final debutant = GameConstants.scoreForCorrectAnswer(
        basePoints: 10, distance: 1, elapsedSeconds: 25, maxSeconds: 30, streak: 1,
      );
      final expert = GameConstants.scoreForCorrectAnswer(
        basePoints: 50, distance: 5, elapsedSeconds: 5, maxSeconds: 40, streak: 8,
      );
      expect(expert, greaterThan(debutant * 10));
    });
  });
}
