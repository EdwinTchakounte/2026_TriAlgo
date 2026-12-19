// =============================================================
// FICHIER : lib/core/constants/game_constants.dart
// ROLE   : Centraliser tous les parametres de gameplay
// COUCHE : Core (accessible par toutes les autres couches)
// =============================================================
//
// POURQUOI CE FICHIER ?
// ---------------------
// TRIALGO possede de nombreux parametres de jeu : nombre de questions
// par niveau, seuils de reussite, temps par tour, points de base, etc.
//
// Centraliser ces valeurs ici permet :
//   - De modifier l'equilibrage du jeu en UN seul endroit
//   - D'eviter les "nombres magiques" disperses dans le code
//   - De documenter clairement chaque regle de gameplay
//
// REFERENCE : Recueil de conception v3.0, sections 7 et 8
// =============================================================

/// Contient tous les parametres de gameplay de TRIALGO.
///
/// Ces constantes definissent l'equilibrage du jeu :
/// combien de questions, combien de temps, combien de points.
class GameConstants {
  // ---------------------------------------------------------------
  // SYSTEME DE VIES
  // ---------------------------------------------------------------
  // Reference : Recueil v3.0, section 8.5
  // ---------------------------------------------------------------

  /// Nombre maximum de vies qu'un joueur peut avoir.
  /// A la creation du compte, le joueur demarre avec ce nombre.
  static const int maxLives = 5;

  /// Nombre de vies au demarrage (= maximum).
  static const int initialLives = 5;

  /// Duree en minutes entre chaque recharge automatique d'une vie.
  /// Gere par pg_cron cote Supabase (toutes les 30 min, +1 vie si < max).
  static const int liveRefillMinutes = 30;

  // ---------------------------------------------------------------
  // NOMBRE DE CHOIX PAR QUESTION
  // ---------------------------------------------------------------
  // Reference : Recueil v3.0, section 6.1
  // ---------------------------------------------------------------

  /// Nombre total d'images proposees dans la ScrollView du bas.
  /// = 1 bonne reponse + 9 distracteurs.
  static const int totalChoices = 10;

  /// Nombre de distracteurs (images incorrectes) par question.
  static const int distractorCount = 9;

  // ---------------------------------------------------------------
  // CONFIGURATIONS DE QUESTION (A, B, C)
  // ---------------------------------------------------------------
  // Reference : Recueil v3.0, section 6.2
  //
  // Chaque configuration definit quelles 2 images sont visibles
  // et laquelle est masquee ("???") :
  //   Config A : Emettrice + Cable visibles  -> trouver Receptrice (facile)
  //   Config B : Emettrice + Receptrice      -> trouver Cable      (moyen)
  //   Config C : Cable + Receptrice          -> trouver Emettrice  (difficile)
  // ---------------------------------------------------------------

  /// Les 3 configurations possibles pour une question.
  /// La valeur indique quelle carte est MASQUEE.
  static const String configA = 'A'; // Masquee = Receptrice
  static const String configB = 'B'; // Masquee = Cable
  static const String configC = 'C'; // Masquee = Emettrice

  // ---------------------------------------------------------------
  // PROGRESSION PAR NIVEAU
  // ---------------------------------------------------------------
  // La suite des niveaux depend du contenu du jeu : elle est calculee
  // par PlanNiveaux (plan_niveaux.dart), jamais figee ici.
  // ---------------------------------------------------------------

  // ---------------------------------------------------------------
  // MULTIPLICATEURS DE DISTANCE
  // ---------------------------------------------------------------
  // Reference : Recueil v3.0, section 7.2 (etendu D4/D5)
  //
  // Plus la distance est grande, plus les points sont multiplies.
  // D1 = trios simples       -> x1.0 (pas de bonus)
  // D2 = quintettes          -> x1.5
  // D3 = septettes           -> x2.0
  // D4 = chaines longues     -> x2.5
  // D5 = chaines legendaires -> x3.0
  //
  // La progression de +0.5 par distance garde une reward lineaire :
  // passer de D3 a D4 rapporte +25% par rapport a D3, puis D5 rapporte
  // +20% par rapport a D4. L'effort supplementaire reste bien paye
  // sans creer de ruptures exponentielles qui decourageraient les
  // joueurs intermediaires.
  // ---------------------------------------------------------------

  /// Retourne le multiplicateur de score selon la distance du trio.
  static double distanceMultiplier(int distance) {
    return switch (distance) {
      1 => 1.0,   // D1 : pas de multiplicateur
      2 => 1.5,   // D2 : +50%
      3 => 2.0,   // D3 : +100%
      4 => 2.5,   // D4 : +150%
      5 => 3.0,   // D5 : +200%
      _ => 1.0,   // Securite : valeur par defaut
    };
  }

  // ---------------------------------------------------------------
  // BONUS TEMPS
  // ---------------------------------------------------------------
  // Reference : Recueil v3.0, section 7.2
  //
  // Le joueur est recompense pour sa rapidite.
  // Le ratio = temps_ecoule / temps_max.
  // Plus le ratio est bas (reponse rapide), plus le bonus est eleve.
  // ---------------------------------------------------------------

  /// Retourne le multiplicateur de bonus temps.
  ///
  /// [elapsedSeconds] : temps mis pour repondre
  /// [maxSeconds]     : temps maximum autorise pour la question
  static double timeBonus(int elapsedSeconds, int maxSeconds) {
    // Calcul du ratio : quelle proportion du temps a ete utilisee ?
    final ratio = elapsedSeconds / maxSeconds;

    if (ratio <= 0.25) return 1.5;  // Turbo  : dans les premiers 25% -> x1.5
    if (ratio <= 0.50) return 1.25; // Rapide : entre 25% et 50%      -> x1.25
    if (ratio <= 0.75) return 1.0;  // Normal : entre 50% et 75%      -> x1.0
    return 0.75;                     // Lent   : apres 75%             -> x0.75
  }

  // ---------------------------------------------------------------
  // SCORE D'UNE BONNE REPONSE
  // ---------------------------------------------------------------
  // Reference : TRIALGO_CORE.md, section 9.1
  //
  //   score = pointsBase x multiplicateurDistance x bonusTemps
  //           + bonusSerie
  //
  // POURQUOI UNE FONCTION PURE ICI
  // ------------------------------
  // Ce calcul vivait en dur dans t_game_page.dart, ou il avait
  // silencieusement divergé de la specification : points de base
  // figes a 20, multiplicateur de distance jamais applique, bonus de
  // temps remplace par une formule lineaire, et palier de serie a 7
  // declare mais absent du code. Une question D5 rapportait autant
  // qu'une D1.
  //
  // Sorti du widget, le calcul devient verifiable sans monter une UI.
  // ---------------------------------------------------------------

  /// Points gagnes pour une bonne reponse.
  ///
  /// [basePoints]      : points de base du niveau (LevelConfig.basePoints)
  /// [distance]        : distance du trio, 1 a 5
  /// [elapsedSeconds]  : temps mis pour repondre
  /// [maxSeconds]      : temps alloue a la question
  /// [streak]          : nombre de bonnes reponses consecutives, celle-ci incluse
  static int scoreForCorrectAnswer({
    required int basePoints,
    required int distance,
    required int elapsedSeconds,
    required int maxSeconds,
    required int streak,
  }) {
    final points = basePoints *
        distanceMultiplier(distance) *
        timeBonus(elapsedSeconds, maxSeconds);
    return points.round() + streakBonus(streak);
  }

  /// Bonus de serie : palier a 3 bonnes reponses, palier renforce a 7.
  static int streakBonus(int streak) {
    if (streak >= 7) return 25;
    if (streak >= 3) return 10;
    return 0;
  }

  // ---------------------------------------------------------------
  // DUREES MAXIMALES DE SESSION
  // ---------------------------------------------------------------
  // Reference : Recueil v3.0, section 8.2
  // ---------------------------------------------------------------

  /// Retourne la duree maximale de session en minutes selon le niveau.
  static int sessionMaxMinutes(int level) {
    if (level <= 5) return 10;
    if (level <= 10) return 15;
    if (level <= 15) return 20;
    return 25;
  }

  // ---------------------------------------------------------------
  // CODES BONUS ET MALUS
  // ---------------------------------------------------------------
  // Reference : Recueil v3.0, sections 8.3 et 8.4
  //
  // Ces constantes sont utilisees pour identifier les evenements
  // de bonus/malus dans le systeme de scoring.
  // ---------------------------------------------------------------

  // Bonus
  static const String bonusTurbo = 'BONUS_TURBO';           // Reponse < 25% du temps
  static const String bonusStreak = 'BONUS_STREAK';         // 3 bonnes consecutives
  static const String bonusMegaStreak = 'BONUS_MEGA_STREAK'; // 7 bonnes consecutives
  static const String bonusPerfect = 'BONUS_PERFECT';       // Niveau sans faute
  static const String bonusExpert = 'BONUS_EXPERT';         // Config C reussie
  static const String bonusSpeedRun = 'BONUS_SPEED_RUN';    // 5 questions < 15s chacune
  static const String bonusLifesaver = 'BONUS_LIFESAVER';   // Niveau sans perdre de vie

  // Malus
  static const String malusTimeout = 'MALUS_TIMEOUT';             // Chrono a 0
  static const String malusWrong = 'MALUS_WRONG';                 // Mauvaise reponse
  static const String malusStreakBreak = 'MALUS_STREAK_BREAK';    // Erreur apres serie >= 3
  static const String malusIncoherent = 'MALUS_INCOHERENT';       // 2 erreurs meme question
  static const String malusLevelFail = 'MALUS_LEVEL_FAIL';        // Seuil non atteint
  static const String malusSessionTimeout = 'MALUS_SESSION_TIMEOUT'; // Session expiree
}
