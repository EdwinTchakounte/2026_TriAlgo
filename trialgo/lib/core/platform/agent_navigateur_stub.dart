// =============================================================
// FICHIER : lib/core/platform/agent_navigateur_stub.dart
// ROLE   : Agent utilisateur hors du web (Android, tests) : vide
// COUCHE : Core > Platform
// =============================================================
//
// Choisi par l'import conditionnel de ecran_tele.dart quand
// dart:ui_web n'existe pas. Hors navigateur, il n'y a pas d'agent
// utilisateur a lire.
// =============================================================

/// Agent utilisateur du navigateur ; vide hors du web.
String agentNavigateur() => '';
