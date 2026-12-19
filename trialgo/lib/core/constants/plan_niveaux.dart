// =============================================================
// FICHIER : lib/core/constants/plan_niveaux.dart
// ROLE   : Construire la suite des niveaux d'un jeu a partir de
//          son contenu reel
// COUCHE : Core (calcul pur, aucune dependance)
// =============================================================
//
// LE PROBLEME QUE CE FICHIER RESOUT
// ---------------------------------
// Jusqu'ici, un niveau = une TABLE de trios logiques. Le nombre de
// niveaux decoulait donc de la combinatoire (1 en D1, 5 en D2, 14 en
// D3) et jamais du contenu. Sur le vrai jeu (107 cartes, 65 trios),
// cela donnait :
//
//   - D1 : 65 trios disponibles, UN seul niveau de 8 questions. Le
//     coeur du jeu etait survole ;
//   - D3 : 5 chaines seulement, mais 14 niveaux de 12 questions. Une
//     partie de 12 questions tournait sur 5 trios, la meme carte
//     revenant jusqu'a dix fois ;
//   - apres le dernier niveau : retour a une partie de debutant.
//
// D'ou la remarque des joueurs : « ce sont toujours les memes cartes
// qui reviennent ».
//
// LA REGLE
// --------
// 1. Le nombre de niveaux d'une distance suit le nombre de CHAINES
//    disponibles : beaucoup de contenu, beaucoup de niveaux.
// 2. Une partie ne pose jamais deux fois la meme chaine : si la
//    distance n'en a pas assez, la partie est completee par des
//    questions de la distance inferieure.
// 3. Chaque distance a deux paliers de difficulte (place de la carte
//    cachee, nombre de questions, seuil, temps).
// 4. Au-dela du dernier niveau : le mode MAITRE, qui melange toutes
//    les distances et toutes les places. C'est le plus dur, jamais un
//    retour au debut.
//
// Les valeurs des paliers viennent de docs/TRIALGO_CORE.md, §9.2.
// =============================================================

import 'dart:math' as math;

// =============================================================
// CLASSE : LevelConfig
// =============================================================

/// Parametres d'un niveau de jeu.
class LevelConfig {
  /// Distance dominante du niveau (1 a 5) : celle qu'on affiche.
  final int distance;

  /// Distance de CHAQUE question, dans l'ordre de la partie.
  ///
  /// Le plus souvent toutes egales a [distance]. Une distance pauvre
  /// en chaines est completee par des questions plus simples.
  final List<int> distances;

  /// Places masquables : 'A' receptrice, 'B' cable, 'C' emettrice.
  final List<String> configs;

  /// Bonnes reponses requises pour passer au niveau suivant.
  final int threshold;

  /// Temps maximum par question, en secondes.
  final int turnTimeSeconds;

  /// Points de base par bonne reponse (avant multiplicateurs).
  final int basePoints;

  /// Rang du niveau dans sa distance, a partir de 1.
  final int rang;

  /// Nombre de niveaux de cette distance.
  final int rangMax;

  /// Vrai pour le mode Maitre, apres le dernier niveau.
  final bool maitre;

  const LevelConfig({
    required this.distance,
    required this.distances,
    required this.configs,
    required this.threshold,
    required this.turnTimeSeconds,
    required this.basePoints,
    required this.rang,
    required this.rangMax,
    this.maitre = false,
  });

  /// Nombre de questions de la partie.
  int get questions => distances.length;

  /// Erreurs permises : une de plus, et le niveau est perdu.
  int get erreursPermises => questions - threshold;
}

/// Un palier de difficulte : les reglages nominaux d'un niveau.
class _Palier {
  final List<String> configs;
  final int questions;
  final int seuil;
  final int temps;
  final int points;

  const _Palier(this.configs, this.questions, this.seuil, this.temps,
      this.points);
}

// =============================================================
// CLASSE : PlanNiveaux
// =============================================================

/// La suite complete des niveaux d'un jeu.
class PlanNiveaux {
  /// Les niveaux, dans l'ordre. `niveaux[0]` est le niveau 1.
  final List<LevelConfig> niveaux;

  /// Le mode joue au-dela du dernier niveau.
  final LevelConfig maitre;

  const PlanNiveaux._(this.niveaux, this.maitre);

  /// Deux paliers par distance : premiere puis seconde moitie.
  static const Map<int, List<_Palier>> _paliers = {
    1: [
      _Palier(['A'], 8, 6, 30, 10),
      _Palier(['A', 'B'], 10, 7, 35, 15),
    ],
    2: [
      _Palier(['A', 'B'], 10, 7, 40, 20),
      _Palier(['B'], 10, 7, 45, 25),
    ],
    3: [
      _Palier(['B', 'C'], 12, 8, 50, 35),
      _Palier(['C'], 12, 9, 55, 50),
    ],
    4: [
      _Palier(['B', 'C'], 12, 9, 55, 60),
      _Palier(['C'], 12, 9, 55, 65),
    ],
    5: [
      _Palier(['B', 'C'], 15, 11, 55, 75),
      _Palier(['C'], 15, 11, 55, 90),
    ],
  };

  /// Combien de fois chaque chaine doit revenir, en moyenne, sur
  /// l'ensemble des niveaux de sa distance. En D1 un trio n'a qu'une
  /// forme : un seul passage. Plus loin, une chaine donne 5 a 44 trios
  /// differents, on peut y revenir sans se repeter.
  static const Map<int, int> _passages = {1: 1, 2: 2, 3: 3, 4: 3, 5: 3};

  /// Au-dela, une distance deviendrait un tunnel.
  static const int _niveauxMaxParDistance = 8;

  /// En dessous, une partie n'a plus de sens (jeu d'essai minuscule).
  static const int _questionsMin = 5;

  // =============================================================
  // FABRIQUE
  // =============================================================

  /// Construit le plan.
  ///
  /// [chaines] : nombre de chaines distinctes, de D1 a D5.
  /// [trios]   : nombre de trios logiques, de D1 a D5.
  factory PlanNiveaux({
    required List<int> chaines,
    required List<int> trios,
  }) {
    final niveaux = <LevelConfig>[];

    for (var k = 1; k <= 5; k++) {
      if (chaines[k - 1] == 0) continue;

      // Nombre de niveaux : le contenu a montrer, divise par ce
      // qu'une partie en montre.
      final paliers = _paliers[k]!;
      final moyenne = (paliers[0].questions + paliers[1].questions) / 2;
      final parPartie = math.min(moyenne, chaines[k - 1].toDouble());
      final aMontrer = math.min(chaines[k - 1] * _passages[k]!, trios[k - 1]);
      final nb = (aMontrer / parPartie).round().clamp(1, _niveauxMaxParDistance);

      for (var i = 0; i < nb; i++) {
        // Premiere moitie (arrondie au-dessus) : palier d'entree.
        final palier = paliers[i < (nb + 1) ~/ 2 ? 0 : 1];
        final distances = _repartir(k, palier.questions, chaines);
        niveaux.add(LevelConfig(
          distance: k,
          distances: distances,
          configs: palier.configs,
          threshold: _seuil(palier, distances.length),
          turnTimeSeconds: palier.temps,
          basePoints: palier.points,
          rang: i + 1,
          rangMax: nb,
        ));
      }
    }

    return PlanNiveaux._(niveaux, _construireMaitre(chaines, niveaux));
  }

  /// Plan d'un jeu type, quand le graphe n'est pas disponible.
  static final PlanNiveaux standard = PlanNiveaux(
    chaines: const [50, 25, 10, 0, 0],
    trios: const [50, 125, 140, 0, 0],
  );

  // =============================================================
  // LECTURE
  // =============================================================

  /// Nombre de niveaux avant le mode Maitre.
  int get total => niveaux.length;

  /// Parametres du niveau [level] (a partir de 1) ; le mode Maitre
  /// au-dela du dernier.
  LevelConfig config(int level) =>
      level > total ? maitre : niveaux[math.max(level, 1) - 1];

  // =============================================================
  // REPARTITION DES DISTANCES DANS UNE PARTIE
  // =============================================================
  // On prend au plus UNE question par chaine de la distance [k], puis
  // on complete en descendant : D3 -> D2 -> D1. Les questions de la
  // distance dominante sont reparties regulierement, et la partie se
  // termine toujours par l'une d'elles.
  // =============================================================

  static List<int> _repartir(int k, int questions, List<int> chaines) {
    final dominantes = math.min(questions, chaines[k - 1]);
    final complement = <int>[];
    for (var j = k - 1; j >= 1; j--) {
      final reste = questions - dominantes - complement.length;
      complement.addAll(List.filled(math.min(reste, chaines[j - 1]), j));
    }
    return _entrelacer(k, dominantes, complement.reversed.toList());
  }

  static List<int> _entrelacer(int k, int dominantes, List<int> complement) {
    final total = dominantes + complement.length;
    final suite = complement.iterator;
    return [
      // Jeu minuscule : mieux vaut repeter que jouer trois questions.
      for (var i = total; i < _questionsMin; i++) k,
      for (var i = 0; i < total; i++)
        if ((i + 1) * dominantes ~/ total > i * dominantes ~/ total ||
            !suite.moveNext())
          k
        else
          suite.current,
    ];
  }

  /// Seuil du palier, ramene au nombre reel de questions.
  static int _seuil(_Palier palier, int questions) =>
      (palier.seuil * questions / palier.questions).ceil();

  // =============================================================
  // MODE MAITRE
  // =============================================================
  // 15 questions, les distances tournent de la plus simple a la plus
  // longue, sans depasser le nombre de chaines de chacune.
  // =============================================================

  static LevelConfig _construireMaitre(
      List<int> chaines, List<LevelConfig> niveaux) {
    const questions = 15;
    final reste = [...chaines];
    final distances = <int>[];
    while (distances.length < questions && reste.any((n) => n > 0)) {
      for (var k = 1; k <= 5 && distances.length < questions; k++) {
        if (reste[k - 1] == 0) continue;
        reste[k - 1]--;
        distances.add(k);
      }
    }
    while (distances.length < _questionsMin) {
      distances.add(distances.isEmpty ? 1 : distances.last);
    }
    final dernier = niveaux.isEmpty ? null : niveaux.last;
    return LevelConfig(
      distance: dernier?.distance ?? 1,
      distances: distances,
      configs: const ['A', 'B', 'C'],
      threshold: (distances.length * 11 / questions).ceil(),
      turnTimeSeconds: 45,
      basePoints: math.max(75, (dernier?.basePoints ?? 0) + 10),
      rang: 1,
      rangMax: 1,
      maitre: true,
    );
  }
}
