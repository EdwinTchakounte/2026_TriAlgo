// =============================================================
// FICHIER : lib/domain/usecases/generate_game_question_usecase.dart
// ROLE   : Generer une question de jeu a partir des noeuds logiques
// COUCHE : Domain > Usecases
// =============================================================
//
// CE QUE FAIT CE USECASE :
// ------------------------
// 1. Recoit la distance et la config de la question
// 2. Tire, parmi TOUS les trios de cette distance, celui qui
//    renouvelle le plus les cartes (voir _choisirTrio)
// 3. Applique la config (A/B/C) pour determiner la carte masquee
// 4. Genere les distracteurs (5 cartes du catalogue local)
// 5. Retourne une GameQuestion complete
//
// PERFORMANCE :
// -------------
// Les noeuds logiques sont DEJA precomputes (par GenerateLogicalNodesUseCase
// au moment de la sync). Ce usecase fait juste un tirage et un assemblage.
// Pas de generation de combinaisons a la volee.
//
// TRACKING :
// ----------
// Les cles des noeuds joues sont stockees dans _usedTrackingKeys.
// Apres chaque question, la cle est ajoutee a ce Set.
// Au prochain tirage, on filtre pour exclure les cles deja utilisees.
//
// REFERENCE : Discussion architecture graphe, avril 2026
// =============================================================

import 'dart:math';
import 'package:trialgo/domain/entities/graph_card_entity.dart';
import 'package:trialgo/domain/entities/graph_node_entity.dart';
import 'package:trialgo/domain/entities/logical_node_entity.dart';
import 'package:trialgo/data/services/graph_sync_service.dart';

// =============================================================
// CLASSE : GameQuestion
// =============================================================
// Une question de jeu prete a etre affichee.
//
// Contient :
//   - Les 2 cartes visibles (haut de l'ecran)
//   - La carte masquee (a trouver, "?")
//   - La grille de 6 choix (1 bonne + 5 distracteurs, melanges)
//   - L'ID de la bonne reponse pour la verification
//   - Le noeud logique source (pour le debug et le tracking)
// =============================================================

/// Une question de jeu prete a etre affichee.
class GameQuestion {

  /// Les 2 cartes visibles affichees au joueur.
  final List<GraphCardEntity> visibleCards;

  /// La carte masquee que le joueur doit trouver.
  final GraphCardEntity maskedCard;

  /// Les 6 choix proposes (1 bonne + 5 distracteurs), melanges.
  final List<GraphCardEntity> choices;

  /// L'ID de la carte effectivement masquee (celle qui sera revelee).
  ///
  /// C'est la reponse que l'interface met en avant apres coup. Pour
  /// savoir si le joueur a eu juste, utiliser [validAnswerIds] : a
  /// partir de D2, plusieurs cartes different peuvent completer
  /// correctement la paire visible.
  final String correctCardId;

  // =============================================================
  // CHAMP : validAnswerIds
  // =============================================================
  // TOUTES les cartes qui completent valablement la paire visible.
  //
  // Contient toujours [correctCardId], et parfois davantage : voir
  // le long commentaire de LogicalNodesPool.completionsFor, qui
  // explique pourquoi les configs B et C sont structurellement
  // ambigues (jusqu'a 9 reponses justes a D5).
  //
  // Deux usages, complementaires :
  //   1. GENERATION - ces cartes sont retirees du vivier de
  //      distracteurs, pour qu'une seule reponse juste figure
  //      parmi les 6 choix. C'est la correction principale : le
  //      joueur ne peut plus tomber sur un piege insoluble.
  //   2. VERIFICATION - si malgre tout l'une d'elles apparait
  //      (catalogue trop petit pour fournir assez de distracteurs,
  //      pool reconstruit entre-temps), la reponse est acceptee.
  //      Filet de securite : mieux vaut valider a tort que
  //      sanctionner un joueur qui a raison.
  // =============================================================

  /// Toutes les reponses justes possibles (contient [correctCardId]).
  final Set<String> validAnswerIds;

  /// Le noeud logique source (utile pour le debug).
  final LogicalNodeEntity sourceLogicalNode;

  /// La configuration appliquee : 'A', 'B' ou 'C'.
  final String config;

  /// Les noeuds natifs impliques dans cette question.
  List<GraphNodeEntity> get involvedNodes => sourceLogicalNode.sourceNodes;

  /// Cle de tracking unique de la question.
  String get trackingKey => sourceLogicalNode.trackingKey;

  // =============================================================
  // PLACE DE LA CARTE MASQUEE DANS L'EQUATION
  // =============================================================
  // Le trio se lit cardA + cardB = cardC (emettrice + cable =
  // receptrice). La config dit laquelle est cachee :
  //   A -> cardC (la receptrice, place 2)
  //   B -> cardB (le cable,      place 1)
  //   C -> cardA (l'emettrice,   place 0)
  //
  // L'interface s'en sert pour poser le « ? » A SA PLACE. Elle
  // rangeait auparavant les deux cartes visibles dans les places 0
  // et 1 et le « ? » toujours en place 2 : en config B, la
  // receptrice s'affichait sous l'etiquette « Cable » et le cable
  // manquant apres le « = ». Le joueur lisait une equation fausse.
  // =============================================================

  /// Place de la carte masquee : 0 emettrice, 1 cable, 2 receptrice.
  int get placeMasquee => switch (config) {
        'B' => 1,
        'C' => 0,
        _ => 2,
      };

  /// Les trois cartes dans l'ordre de l'equation E + C = R.
  List<GraphCardEntity> get trioOrdonne => [
        sourceLogicalNode.cardA,
        sourceLogicalNode.cardB,
        sourceLogicalNode.cardC,
      ];

  /// Roles reels des trois cartes (0 emettrice, 1 cable,
  /// 2 receptrice) : ce sont eux que l'interface etiquette.
  List<int> get roles => sourceLogicalNode.roles;

  /// Role reel de la carte a trouver.
  int get roleMasque => roles[placeMasquee];

  /// Cree une question de jeu.
  const GameQuestion({
    required this.visibleCards,
    required this.maskedCard,
    required this.choices,
    required this.correctCardId,
    required this.validAnswerIds,
    required this.sourceLogicalNode,
    required this.config,
  });
}


/// Usecase : genere une question de jeu a partir des noeuds logiques.
class GenerateGameQuestionUseCase {

  /// Le service de sync qui contient les noeuds logiques precomputes.
  final GraphSyncService _syncService;

  /// Generateur de nombres aleatoires.
  final Random _random = Random();

  /// Ensemble des cles de noeuds logiques deja joues.
  /// Mutable : des cles sont ajoutees apres chaque question.
  /// Reset entre les sessions de jeu via [reset].
  final Set<String> _usedTrackingKeys = {};

  // =============================================================
  // CHAMP : _onNodePlayed
  // =============================================================
  // Callback appele a chaque fois qu'un noeud logique est consomme.
  //
  // POURQUOI UN CALLBACK PLUTOT QU'UNE DEPENDANCE ?
  // -----------------------------------------------
  // Ce usecase vit dans la couche Domain. Il n'a pas le droit de
  // connaitre Dio, une datasource HTTP ou ApiConfig : ce serait
  // une dependance Domain -> Data, exactement l'inversion que
  // l'architecture du projet cherche a eviter.
  //
  // Un simple `void Function(String)` laisse la couche Presentation
  // (graph_provider) brancher ce qu'elle veut : en production le
  // PlayedNodesTracker qui appelle POST /api/me/played-nodes, dans
  // un test un espion qui accumule les cles dans une liste.
  //
  // Le callback est volontairement SYNCHRONE et sans valeur de
  // retour : la generation d'une question ne doit jamais attendre
  // le reseau. Le tracker se debrouille pour poster en tache de
  // fond et absorber ses propres erreurs.
  // =============================================================

  /// Appele avec la trackingKey a chaque noeud logique consomme.
  final void Function(String trackingKey)? _onNodePlayed;

  /// Cree le usecase avec le service de sync.
  ///
  /// [onNodePlayed] est optionnel : sans lui, le tracking reste
  /// purement en memoire (comportement historique, utile en test).
  GenerateGameQuestionUseCase(
    this._syncService, {
    void Function(String trackingKey)? onNodePlayed,
  }) : _onNodePlayed = onNodePlayed;

  // =============================================================
  // MEMOIRE DE LA PARTIE EN COURS
  // =============================================================
  // Videe par [nouvellePartie]. Sans elle, rien n'empechait une
  // partie de tourner autour des memes cartes : le tirage ne
  // connaissait que « ce trio exact a deja ete joue ».
  // =============================================================

  /// Combien de questions de la partie ont utilise cette carte.
  final Map<String, int> _cartesDeLaPartie = {};

  /// Noeuds natifs deja sollicites dans la partie (ids).
  final Set<String> _noeudsDeLaPartie = {};

  /// Combien de fois une carte a ete affichee, distracteurs compris.
  final Map<String, int> _affichagesDeLaPartie = {};

  /// Places a masquer restantes : chaque place autorisee sort une
  /// fois avant qu'une autre ne revienne.
  final List<String> _sacDeConfigs = [];

  /// Nombre de tirages de chaque trio depuis l'ouverture de l'app.
  final Map<String, int> _tirages = {};

  /// A appeler au debut de chaque partie.
  void nouvellePartie() {
    _cartesDeLaPartie.clear();
    _noeudsDeLaPartie.clear();
    _affichagesDeLaPartie.clear();
    _sacDeConfigs.clear();
  }

  // =============================================================
  // GETTER : usedKeys
  // =============================================================

  /// Les cles de tracking des noeuds deja joues (lecture seule).
  Set<String> get usedKeys => Set.unmodifiable(_usedTrackingKeys);

  // =============================================================
  // METHODE : seedPlayedKeys
  // =============================================================
  // Pre-remplit le tracking avec les cles deja jouees par ce joueur
  // lors de ses sessions PRECEDENTES, relues depuis le serveur.
  //
  // Sans cet amorcage, le Set repartait vide a chaque lancement de
  // l'application : le joueur retombait indefiniment sur les memes
  // trios. Le serveur gardait bien l'historique (table
  // user_played_nodes), personne ne le relisait.
  //
  // Appele une fois, juste apres syncAndBuild, par la page de
  // chargement du graphe.
  // =============================================================

  /// Amorce le tracking avec des cles deja jouees (venues du serveur).
  void seedPlayedKeys(Iterable<String> keys) {
    _usedTrackingKeys.addAll(keys);
  }

  // =============================================================
  // METHODE : call
  // =============================================================

  /// Genere une question de jeu pour la [distance].
  ///
  /// [distance]         : 1, 2, 3, 4 ou 5.
  /// [availableConfigs] : places masquables (ex: ['A', 'B']).
  /// [tableIndex]       : restreint le tirage a une table ; sert aux
  ///                      tests, le jeu pioche dans tous les trios.
  /// [distractorCount]  : nombre de distracteurs (defaut 5).
  ///
  /// Retourne null si la distance n'a aucun trio.
  GameQuestion? call({
    required int distance,
    required List<String> availableConfigs,
    int? tableIndex,
    int distractorCount = 5,
  }) {
    // Recuperer le pool de noeuds logiques precomputes.
    final pool = _syncService.logicalNodes;
    if (pool == null) return null;

    final candidats = tableIndex == null
        ? pool.trios(distance)
        : pool.table(distance: distance, tableIndex: tableIndex);

    // Rien a proposer : seul cas ou on renvoie null. Un trio deja joue
    // reste jouable en dernier recours, sinon un niveau termine
    // deviendrait definitivement injouable.
    if (candidats.isEmpty) return null;

    final logicalNode = _choisirTrio(candidats);

    // Place masquee : on vide le sac avant de le remplir, pour qu'un
    // niveau « A ou B » pose vraiment des deux.
    if (_sacDeConfigs.isEmpty ||
        !availableConfigs.contains(_sacDeConfigs.last)) {
      _sacDeConfigs
        ..clear()
        ..addAll(availableConfigs)
        ..shuffle(_random);
    }
    final config = _sacDeConfigs.removeLast();

    // Determiner les cartes visibles et la carte masquee selon la config.
    // Le trio est (cardA, cardB, cardC) :
    //   Config A : visible cardA + cardB, masquee cardC
    //   Config B : visible cardA + cardC, masquee cardB
    //   Config C : visible cardB + cardC, masquee cardA
    late List<GraphCardEntity> visibleCards;
    late GraphCardEntity maskedCard;

    switch (config) {
      case 'A':
        visibleCards = [logicalNode.cardA, logicalNode.cardB];
        maskedCard = logicalNode.cardC;
      case 'B':
        visibleCards = [logicalNode.cardA, logicalNode.cardC];
        maskedCard = logicalNode.cardB;
      case 'C':
        visibleCards = [logicalNode.cardB, logicalNode.cardC];
        maskedCard = logicalNode.cardA;
      default:
        // Securite : config inconnue, on utilise A par defaut.
        visibleCards = [logicalNode.cardA, logicalNode.cardB];
        maskedCard = logicalNode.cardC;
    }

    // =============================================================
    // REPONSES JUSTES : il peut y en avoir plusieurs
    // =============================================================
    // On demande au pool toutes les cartes qui completent valablement
    // la paire visible. A D1 (config A) il n'y en a qu'une ; a partir
    // de D2, masquer autre chose que la receptrice finale en donne
    // systematiquement 2 a 9 (cf. LogicalNodesPool.completionsFor).
    //
    // L'union avec maskedCard.id est defensive : si le pool a ete
    // reconstruit entre le tirage et ici, la carte masquee reste
    // par construction une reponse juste.
    // =============================================================
    final reponsesJustes = <String>{
      maskedCard.id,
      ...pool.completionsFor(visibleCards[0].id, visibleCards[1].id),
    };

    // Generer les distracteurs depuis le catalogue local.
    //
    // On exclut les 3 cartes du trio (pour eviter les doublons) ET
    // toutes les autres reponses justes : sans cette seconde
    // exclusion, une carte correcte pouvait se retrouver parmi les
    // distracteurs, et le joueur qui la choisissait etait compte
    // faux tout en ayant raison.
    final distractors = _pickDistractors(
      exclude: <String>{
        ...logicalNode.allCards.map((c) => c.id),
        ...reponsesJustes,
      },
      count: distractorCount,
    );

    // =============================================================
    // CATALOGUE TROP PETIT : completer sans jamais pieger
    // =============================================================
    // Exclure toutes les reponses justes retrecit le vivier. Sur un
    // jeu bien fourni (plusieurs dizaines de cartes) l'effet est
    // negligeable, mais sur un petit catalogue on pourrait ne plus
    // avoir assez de distracteurs et afficher une grille de 2 ou
    // 3 cartes -- ce qui rend la reponse evidente.
    //
    // On complete donc avec les reponses justes restantes plutot
    // que de laisser la grille depeuplee. C'est sans danger : ces
    // cartes sont dans validAnswerIds, donc le joueur qui en choisit
    // une est compte JUSTE. On perd un peu de difficulte, jamais
    // l'equite.
    if (distractors.length < distractorCount) {
      final complement = _pickDistractors(
        exclude: <String>{
          ...logicalNode.allCards.map((c) => c.id),
          ...distractors.map((c) => c.id),
        },
        count: distractorCount - distractors.length,
      );
      distractors.addAll(complement);
    }

    // Assembler les choix : 1 bonne + 5 distracteurs = 6 cartes.
    // Melanger pour que la bonne reponse ne soit pas toujours en 1ere.
    final choices = [maskedCard, ...distractors]..shuffle(_random);

    // Memoire de la partie : c'est elle qui fait tourner les cartes.
    for (final carte in logicalNode.allCards) {
      _cartesDeLaPartie.update(carte.id, (n) => n + 1, ifAbsent: () => 1);
    }
    for (final carte in [...visibleCards, ...choices]) {
      _affichagesDeLaPartie.update(carte.id, (n) => n + 1, ifAbsent: () => 1);
    }
    _noeudsDeLaPartie.addAll(logicalNode.sourceNodes.map((n) => n.id));
    _tirages.update(logicalNode.trackingKey, (n) => n + 1, ifAbsent: () => 1);

    // Marquer ce noeud logique comme joue, en memoire ET cote serveur.
    //
    // On ne notifie le serveur que sur une VRAIE premiere fois : si
    // la cle etait deja dans le Set (cas du rejeu apres epuisement),
    // .add renvoie false et on evite un POST inutile. L'endpoint est
    // idempotent, mais autant ne pas le solliciter pour rien.
    final premiereFois = _usedTrackingKeys.add(logicalNode.trackingKey);
    if (premiereFois) {
      _onNodePlayed?.call(logicalNode.trackingKey);
    }

    return GameQuestion(
      visibleCards: visibleCards,
      maskedCard: maskedCard,
      choices: choices,
      correctCardId: maskedCard.id,
      validAnswerIds: reponsesJustes,
      sourceLogicalNode: logicalNode,
      config: config,
    );
  }

  // =============================================================
  // METHODE PRIVEE : _choisirTrio
  // =============================================================
  // Chaque trio recoit une PENALITE, le moins penalise est tire :
  //
  //   +4 par fois qu'une de ses cartes a deja servi dans la partie
  //   +3 si sa chaine a deja servi dans la partie
  //  +15 par fois qu'il a deja ete joue (parties precedentes, relues
  //      au serveur, et depuis l'ouverture de l'app) : l'inedit passe
  //      toujours avant le deja-vu
  //   +0 a 2 selon la part deja jouee des trios de ses cartes : une
  //      carte peu vue passe avant une carte deja bien exploree
  //   +0 a 1 au hasard, pour que deux parties ne se ressemblent pas
  //
  // La part deja jouee est un RATIO et non un compte : certains cables
  // servent dans sept trios. Avec un compte, ils auraient ete
  // repousses et se seraient tous retrouves dans le dernier niveau.
  // =============================================================

  LogicalNodeEntity _choisirTrio(List<LogicalNodeEntity> candidats) {
    final total = <String, int>{};
    final joues = <String, int>{};
    for (final trio in candidats) {
      final dejaJoue = _fois(trio) > 0;
      for (final carte in trio.allCards) {
        total.update(carte.id, (n) => n + 1, ifAbsent: () => 1);
        if (dejaJoue) joues.update(carte.id, (n) => n + 1, ifAbsent: () => 1);
      }
    }

    late LogicalNodeEntity meilleur;
    var minimum = double.infinity;
    for (final trio in candidats) {
      var penalite = 15.0 * _fois(trio) + _random.nextDouble();
      for (final carte in trio.allCards) {
        penalite += 4 * (_cartesDeLaPartie[carte.id] ?? 0);
        penalite += (joues[carte.id] ?? 0) / total[carte.id]! * 2 / 3;
      }
      if (trio.sourceNodes.any((n) => _noeudsDeLaPartie.contains(n.id))) {
        penalite += 3;
      }
      if (penalite < minimum) {
        minimum = penalite;
        meilleur = trio;
      }
    }
    return meilleur;
  }

  /// Nombre de fois que ce trio a ete joue, historique compris.
  int _fois(LogicalNodeEntity trio) =>
      _tirages[trio.trackingKey] ??
      (_usedTrackingKeys.contains(trio.trackingKey) ? 1 : 0);

  // =============================================================
  // METHODE PRIVEE : _pickDistractors
  // =============================================================
  // Choisit des distracteurs au hasard dans le catalogue local.
  //
  // [exclude] : IDs des cartes a exclure (les cartes de la question).
  // [count]   : nombre de distracteurs voulus.
  //
  // Retourne une liste de cartes choisies aleatoirement parmi
  // toutes les cartes du catalogue, sauf celles exclues.
  // =============================================================

  /// Pioche [count] distracteurs au hasard, en excluant [exclude].
  List<GraphCardEntity> _pickDistractors({
    required Set<String> exclude,
    required int count,
  }) {
    // Toutes les cartes sauf celles exclues.
    final pool = _syncService.cards.values
        .where((c) => !exclude.contains(c.id))
        .toList();

    // Les cartes les moins affichees de la partie d'abord, pour
    // montrer la diversite du jeu jusque dans les mauvaises reponses.
    //
    // Le hasard (0 a 2) pese volontairement autant que le compte : si
    // les distracteurs etaient TOUJOURS inedits, une carte deja vue
    // serait a coup sur la bonne reponse.
    final rang = {
      for (final c in pool)
        c.id: (_affichagesDeLaPartie[c.id] ?? 0) + _random.nextDouble() * 2,
    };
    pool.sort((a, b) => rang[a.id]!.compareTo(rang[b.id]!));
    return pool.take(count).toList();
  }

  // =============================================================
  // METHODE : reset
  // =============================================================

  /// Remet a zero le tracking. Tous les noeuds redeviennent disponibles.
  ///
  /// Appele au chargement d'un jeu : les cles (« D1#N4 ») ne portent
  /// pas l'identifiant du jeu. Sans remise a zero, les trios vus dans
  /// un jeu etaient tenus pour vus dans le suivant.
  void reset() {
    _usedTrackingKeys.clear();
    _tirages.clear();
    nouvellePartie();
  }
}
