// =============================================================
// FICHIER : lib/data/datasources/http/http_duels_datasource.dart
// ROLE    : Endpoints /api/duels (salles de 2 a 3 joueurs)
// =============================================================

import 'package:dio/dio.dart';

import '../../../core/api/dio_client.dart';
import '../../../domain/entities/duel_state.dart';

/// Refus du serveur : [message] est ecrit pour le joueur.
class DuelRefus implements Exception {
  final int statut;
  final String? message;
  const DuelRefus(this.statut, this.message);

  /// La salle a disparu, ou nous n'en faisons plus partie.
  bool get salleFermee => statut == 404 || statut == 403;
}

class HttpDuelsDatasource {
  final Dio _dio;
  HttpDuelsDatasource({Dio? dio}) : _dio = dio ?? DioClient.instance;

  Future<DuelState> creer({
    required String gameId,
    required String nom,
    required String difficulte,
  }) =>
      _post('/api/duels',
          {'game_id': gameId, 'name': nom, 'difficulty': difficulte});

  Future<DuelState> rejoindre(String code, String nom) =>
      _post('/api/duels/$code/join', {'name': nom});

  Future<DuelState> etat(String code) async =>
      _lire(await _dio.get<dynamic>('/api/duels/$code',
          // Interroge chaque seconde : mieux vaut abandonner vite une
          // reponse perdue que l'attendre trente secondes.
          options: Options(receiveTimeout: const Duration(seconds: 6))));

  Future<DuelState> demarrer(
          String code, int secondes, List<Map<String, dynamic>> questions) =>
      _post('/api/duels/$code/start',
          {'seconds': secondes, 'questions': questions});

  Future<DuelState> repondre(
          String code, int manche, int question, String carteId) =>
      _post('/api/duels/$code/answer',
          {'round': manche, 'question': question, 'card_id': carteId});

  Future<void> quitter(String code) async {
    await _dio.post<dynamic>('/api/duels/$code/leave');
  }

  Future<DuelState> _post(String chemin, Map<String, dynamic> corps) async =>
      _lire(await _dio.post<dynamic>(chemin, data: corps));

  DuelState _lire(Response<dynamic> res) {
    final statut = res.statusCode ?? 0;
    final data = res.data;
    if (statut >= 200 && statut < 300 && data is Map<String, dynamic>) {
      return DuelState.json(data);
    }
    final detail = data is Map ? data['detail'] : null;
    // Un 422 de validation renvoie une liste, illisible pour un joueur.
    throw DuelRefus(statut, detail is String ? detail : null);
  }
}
