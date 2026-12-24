// =============================================================
// FICHIER : lib/core/platform/ecran_tele.dart
// ROLE   : Savoir si le jeu tourne dans le navigateur d'une TV
// COUCHE : Core > Platform
// =============================================================
//
// LE PROBLEME (constate le 2026-12-20, Samsung Tizen 5.5)
// ------------------------------------------------------
// Le navigateur d'une television Samsung se presente comme
// "Linux". Flutter web en deduit un ORDINATEUR DE BUREAU, donc un
// vrai clavier : il n'ouvre jamais le clavier de la television.
// Le formulaire de connexion s'affichait, mais on ne pouvait rien y
// ecrire, et le serveur n'a jamais recu une seule tentative.
//
// On reconnait donc ces navigateurs a leur agent utilisateur, pour
// leur proposer le clavier du jeu (voir clavier_tele.dart).
//
// `?tele=1` dans l'adresse force ce mode : utile pour une TV qu'on
// ne reconnait pas encore, et pour essayer depuis un PC.
// =============================================================

import 'package:flutter/foundation.dart';

import 'agent_navigateur_stub.dart'
    if (dart.library.js_interop) 'agent_navigateur_web.dart';

/// Marques et systemes de televisions connectees, tels qu'ils
/// apparaissent dans l'agent utilisateur de leur navigateur.
final RegExp _motifTele = RegExp(
  r'SMART-?TV|Tizen|Web0S|webOS|NetCast|HbbTV|BRAVIA|Viera|VIDAA|'
  r'Hisense|PhilipsTV|Roku|CrKey|GoogleTV|Android ?TV|AFT[A-Z]|TV Safari',
  caseSensitive: false,
);

/// Vrai si cet agent utilisateur est celui d'une television.
/// Separe de [estNavigateurTele] pour etre teste sans navigateur.
bool agentEstTele(String agent) => _motifTele.hasMatch(agent);

bool? _cache;

/// Vrai dans le navigateur d'une television (ou avec `?tele=1`).
/// Toujours faux dans l'app Android : son clavier systeme fonctionne.
bool get estNavigateurTele => _cache ??= kIsWeb &&
    (Uri.base.queryParameters['tele'] == '1' ||
        agentEstTele(agentNavigateur()));

/// Pour les tests : impose la reponse de [estNavigateurTele].
@visibleForTesting
set estNavigateurTelePourTest(bool? valeur) => _cache = valeur;
