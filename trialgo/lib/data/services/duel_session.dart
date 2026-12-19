// =============================================================
// FICHIER : lib/data/services/duel_session.dart
// ROLE    : Suivre une salle de duel : sondage, chrono, reponses
// =============================================================
//
// POURQUOI UN SONDAGE ET NON UNE CONNEXION PERMANENTE ?
// -----------------------------------------------------
// A trois joueurs et une question toutes les vingt secondes, demander
// l'etat chaque seconde suffit. On y gagne la simplicite : une
// coupure de reseau se repare toute seule a la demande suivante, et
// rien n'est a configurer devant l'API.
//
// LE CHRONO ne lit jamais l'heure de l'appareil, souvent fausse sur
// une television. Le serveur envoie un temps RESTANT, que l'on
// decompte avec un chronometre interne.
// =============================================================

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:trialgo/data/datasources/http/http_duels_datasource.dart';
import 'package:trialgo/domain/entities/duel_state.dart';

class DuelSession extends ChangeNotifier {
  final HttpDuelsDatasource _api;
  final Stopwatch _horloge = Stopwatch()..start();

  DuelState _etat;
  Duration _finPhase = Duration.zero;
  Timer? _prochain;
  bool _ferme = false;

  // Numero des demandes : une reponse lente, depassee par une plus
  // recente, ne doit pas ramener l'ecran en arriere.
  int _emises = 0;
  int _appliquee = 0;
  int _echecs = 0;

  /// Carte touchee, affichee aussitot sans attendre le serveur.
  String? _choixLocal;
  (int, int)? _questionDuChoix;

  bool salleFermee = false;

  DuelSession(this._api, DuelState initial) : _etat = initial {
    _finPhase = _horloge.elapsed + initial.restant;
    _programmer();
  }

  DuelState get etat => _etat;
  bool get connexionPerdue => _echecs >= 3;

  Duration get restant {
    final r = _finPhase - _horloge.elapsed;
    return r.isNegative ? Duration.zero : r;
  }

  String? get monChoix =>
      _etat.question?.monChoix ??
      (_questionDuChoix == _cle(_etat) ? _choixLocal : null);

  static (int, int) _cle(DuelState e) =>
      (e.manche, e.question?.numero ?? 0);

  // -----------------------------------------------------------
  // Sondage
  // -----------------------------------------------------------
  void _programmer() {
    _prochain?.cancel();
    if (_ferme || salleFermee) return;
    _prochain = Timer(_delai(), _sonder);
  }

  Duration _delai() {
    const seconde = Duration(seconds: 1);
    if (_echecs > 0) return const Duration(milliseconds: 1500);
    // Fin d'un decompte : on se reveille pile a ce moment, pour que
    // tous les appareils decouvrent la question ensemble. Sans cela,
    // certains la verraient jusqu'a une seconde apres les autres, et
    // la rapidite rapporte des points.
    if (_etat.phase == DuelPhase.countdown || _etat.phase == DuelPhase.reveal) {
      final fin = restant + const Duration(milliseconds: 40);
      return fin < seconde ? fin : seconde;
    }
    return seconde;
  }

  Future<void> _sonder() => _appeler(() => _api.etat(_etat.code));

  /// Renvoie null si tout va bien, sinon l'erreur.
  Future<Object?> _appeler(Future<DuelState> Function() demande) async {
    final numero = ++_emises;
    try {
      final recu = await demande();
      if (_ferme) return null;
      _echecs = 0;
      if (numero > _appliquee) {
        _appliquee = numero;
        _etat = recu;
        _finPhase = _horloge.elapsed + recu.restant;
      }
      return null;
    } on DuelRefus catch (e) {
      if (_ferme) return null;
      if (e.salleFermee) {
        salleFermee = true;
      } else if (e.statut == 401 || e.statut == 429) {
        _echecs++;
      }
      return e;
    } catch (e) {
      _echecs++;
      return e;
    } finally {
      if (!_ferme) {
        notifyListeners();
        _programmer();
      }
    }
  }

  // -----------------------------------------------------------
  // Actions
  // -----------------------------------------------------------
  Future<void> repondre(String carteId) async {
    final q = _etat.question;
    if (_etat.phase != DuelPhase.question || q == null || monChoix != null) {
      return;
    }
    final cle = _cle(_etat);
    final manche = _etat.manche;
    _choixLocal = carteId;
    _questionDuChoix = cle;
    notifyListeners();

    // Une reponse perdue en route est renvoyee tant que la question
    // dure. Le serveur ne retient que la premiere : aucun risque de
    // compter deux fois.
    while (!_ferme && _cle(_etat) == cle && _etat.phase == DuelPhase.question) {
      final erreur = await _appeler(
          () => _api.repondre(_etat.code, manche, q.numero - 1, carteId));
      if (erreur == null || salleFermee) return;
      if (erreur is DuelRefus && erreur.statut < 500 && erreur.statut != 429) {
        _choixLocal = null;
        if (!_ferme) notifyListeners();
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
  }

  Future<Object?> demarrer(
          int secondes, List<Map<String, dynamic>> questions) =>
      _appeler(() => _api.demarrer(_etat.code, secondes, questions));

  Future<void> quitter() async {
    _fermer();
    try {
      await _api.quitter(_etat.code);
    } catch (_) {
      // Sans reseau, le serveur nous verra absent au bout de 8 s.
    }
  }

  void _fermer() {
    _ferme = true;
    _prochain?.cancel();
  }

  @override
  void dispose() {
    _fermer();
    super.dispose();
  }
}
