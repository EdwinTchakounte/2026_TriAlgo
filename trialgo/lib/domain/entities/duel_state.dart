// =============================================================
// FICHIER : lib/domain/entities/duel_state.dart
// ROLE    : L'etat d'une salle de duel, tel que le serveur l'envoie
// COUCHE  : Domain
// =============================================================
// Le serveur est l'arbitre : phase, chrono, points et bonnes reponses
// viennent de lui. L'application ne fait qu'afficher cet etat.
// =============================================================

enum DuelPhase { lobby, countdown, question, reveal, finished }

class DuelCarte {
  final String id;
  final String nom;
  final String image;
  final String vignette;

  const DuelCarte(this.id, this.nom, this.image, this.vignette);

  factory DuelCarte.json(Map<String, dynamic> j) => DuelCarte(
        j['id'] as String,
        j['label'] as String,
        j['image_url'] as String,
        j['thumb_url'] as String,
      );
}

class DuelJoueur {
  final int place;
  final String nom;
  final bool moi;
  final bool createur;
  final bool enLigne;
  final int score;
  final int justes;
  final bool aRepondu;

  /// Renseignes a la revelation seulement.
  final int? gagnes;
  final bool? aJuste;

  const DuelJoueur({
    required this.place,
    required this.nom,
    this.moi = false,
    this.createur = false,
    this.enLigne = true,
    this.score = 0,
    this.justes = 0,
    this.aRepondu = false,
    this.gagnes,
    this.aJuste,
  });

  factory DuelJoueur.json(Map<String, dynamic> j) => DuelJoueur(
        place: j['seat'] as int,
        nom: j['name'] as String,
        moi: j['is_me'] as bool,
        createur: j['is_host'] as bool,
        enLigne: j['online'] as bool,
        score: j['score'] as int,
        justes: j['correct'] as int,
        aRepondu: j['answered'] as bool,
        gagnes: j['gained'] as int?,
        aJuste: j['was_correct'] as bool?,
      );
}

class DuelQuestion {
  final int numero;
  final int total;
  final int distance;
  final List<int> roles;
  final int masquee;

  /// La place masquee vaut null jusqu'a la revelation.
  final List<DuelCarte?> trio;
  final List<DuelCarte> choix;
  final String? monChoix;
  final Set<String>? justes;

  const DuelQuestion({
    required this.numero,
    required this.total,
    required this.distance,
    required this.roles,
    required this.masquee,
    required this.trio,
    required this.choix,
    this.monChoix,
    this.justes,
  });

  factory DuelQuestion.json(Map<String, dynamic> j) => DuelQuestion(
        numero: j['number'] as int,
        total: j['total'] as int,
        distance: j['distance'] as int,
        roles: (j['roles'] as List).cast<int>(),
        masquee: j['masked'] as int,
        trio: [
          for (final c in j['trio'] as List)
            c == null ? null : DuelCarte.json(c as Map<String, dynamic>),
        ],
        choix: [
          for (final c in j['choices'] as List)
            DuelCarte.json(c as Map<String, dynamic>),
        ],
        monChoix: j['my_choice'] as String?,
        justes: (j['valid'] as List?)?.cast<String>().toSet(),
      );
}

class DuelState {
  final String code;
  final String jeu;
  final String difficulte;
  final DuelPhase phase;
  final int manche;
  final int secondes;
  final Duration restant;
  final int joueursMax;
  final List<DuelJoueur> joueurs;
  final DuelQuestion? question;

  /// (image, vignette) des cartes de la partie, au compte a rebours.
  final List<(String, String)> aPrecharger;

  const DuelState({
    required this.code,
    required this.jeu,
    required this.difficulte,
    required this.phase,
    required this.manche,
    required this.secondes,
    required this.restant,
    required this.joueurs,
    this.joueursMax = 3,
    this.question,
    this.aPrecharger = const [],
  });

  factory DuelState.json(Map<String, dynamic> j) => DuelState(
        code: j['code'] as String,
        jeu: j['game_name'] as String,
        difficulte: j['difficulty'] as String,
        phase: DuelPhase.values.byName(j['phase'] as String),
        manche: j['round'] as int,
        secondes: j['seconds'] as int,
        restant: Duration(milliseconds: j['remaining_ms'] as int),
        joueursMax: j['max_players'] as int,
        joueurs: [
          for (final p in j['players'] as List)
            DuelJoueur.json(p as Map<String, dynamic>),
        ],
        question: j['question'] == null
            ? null
            : DuelQuestion.json(j['question'] as Map<String, dynamic>),
        aPrecharger: [
          for (final p in j['preload'] as List)
            (p['image_url'] as String, p['thumb_url'] as String),
        ],
      );

  DuelJoueur get moi => joueurs.firstWhere((j) => j.moi,
      orElse: () => const DuelJoueur(place: 0, nom: '?', moi: true));

  bool get jeSuisCreateur => moi.createur;

  int get presents => joueurs.where((j) => j.enLigne).length;

  /// Du meilleur au moins bon. A egalite, l'ordre des places.
  List<DuelJoueur> get classement => [...joueurs]..sort((a, b) {
      final s = b.score.compareTo(a.score);
      return s != 0 ? s : a.place.compareTo(b.place);
    });

  /// Rang affiche : deux joueurs a egalite partagent le meme.
  int rang(DuelJoueur j) => 1 + joueurs.where((x) => x.score > j.score).length;
}
