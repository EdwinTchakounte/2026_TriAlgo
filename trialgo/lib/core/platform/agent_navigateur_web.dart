// =============================================================
// FICHIER : lib/core/platform/agent_navigateur_web.dart
// ROLE   : Agent utilisateur du navigateur (build web uniquement)
// COUCHE : Core > Platform
// =============================================================
//
// dart:ui_web n'existe que dans un build web : ce fichier n'est
// compile que la, grace a l'import conditionnel de ecran_tele.dart.
// =============================================================

import 'dart:ui_web' as ui_web;

/// Agent utilisateur du navigateur, tel que Flutter le lit.
String agentNavigateur() => ui_web.browser.userAgent;
