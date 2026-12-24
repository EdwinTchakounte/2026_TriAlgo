// =============================================================
// FICHIER : lib/presentation/widgets/core/clavier_tele.dart
// ROLE   : Clavier a l'ecran, pilote a la telecommande
// COUCHE : Presentation > Widgets > Core
// =============================================================
//
// POURQUOI UN CLAVIER DESSINE PAR LE JEU ?
// ----------------------------------------
// Dans le navigateur d'une television, Flutter web ne declenche pas
// le clavier du televiseur (voir core/platform/ecran_tele.dart). Le
// joueur ne pouvait ni se connecter, ni saisir un code de duel.
//
// Plutot que de dependre d'un clavier systeme qui change d'une marque
// a l'autre, le jeu dessine le sien : des touches ordinaires,
// focusables (TvFocusable), qu'on parcourt aux fleches et qu'on
// valide avec OK. Il marche donc partout ou les fleches marchent,
// et aussi au pointeur de la telecommande ou a la souris.
//
// Un clavier physique branche sur la TV reste utilisable : les
// caracteres tapes s'ajoutent, Retour arriere efface.
//
// Ordre alphabetique et non AZERTY : a la telecommande on cherche une
// lettre, on ne tape pas a dix doigts.
// =============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:trialgo/presentation/widgets/core/tv_focusable.dart';
import 'package:trialgo/core/design_system/tokens/colors.dart';

/// Ouvre le clavier a l'ecran. Renvoie le texte valide, ou null si le
/// joueur a annule.
Future<String?> ouvrirClavierTele(
  BuildContext context, {
  required String texte,
  String? titre,
  bool masque = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => ClavierTele(texte: texte, titre: titre, masque: masque),
  );
}

/// Lignes de touches-caracteres, de haut en bas.
const List<String> _lignes = [
  '1234567890',
  'abcdefghij',
  'klmnopqrst',
  'uvwxyz@.-_',
];

class ClavierTele extends StatefulWidget {
  /// Texte deja saisi dans le champ.
  final String texte;

  /// Nom du champ, rappele en haut du clavier ("Email", ...).
  final String? titre;

  /// Mot de passe : le texte s'affiche en points, sauf demande.
  final bool masque;

  const ClavierTele({
    super.key,
    required this.texte,
    this.titre,
    this.masque = false,
  });

  @override
  State<ClavierTele> createState() => _ClavierTeleState();
}

class _ClavierTeleState extends State<ClavierTele> {
  late String _texte = widget.texte;
  bool _majuscules = false;
  late bool _cache = widget.masque;

  void _ajouter(String s) => setState(() => _texte += s);

  void _effacer() {
    if (_texte.isEmpty) return;
    setState(() => _texte = _texte.substring(0, _texte.length - 1));
  }

  void _valider() => Navigator.of(context).pop(_texte);

  /// Clavier physique : les caracteres imprimables s'ajoutent. Les
  /// fleches, OK et Espace sont deja pris par la touche qui a le focus
  /// (l'evenement remonte jusqu'ici seulement si personne n'en veut).
  KeyEventResult _touchePhysique(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _effacer();
      return KeyEventResult.handled;
    }
    final c = e.character;
    if (c != null && c.length == 1 && c.codeUnitAt(0) >= 0x20 &&
        c.codeUnitAt(0) != 0x7f) {
      _ajouter(c);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final apercu = _cache ? '•' * _texte.length : _texte;
    return Dialog(
      backgroundColor: const Color(0xFF14171F),
      insetPadding: const EdgeInsets.all(16),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _touchePhysique,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.titre != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(widget.titre!,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 16)),
                  ),
                // --- Ce qui est saisi ---
                Container(
                  key: const Key('clavier_apercu'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: TColors.primary, width: 2),
                  ),
                  child: Text(
                    '$apercu|',
                    style: const TextStyle(
                        color: Colors.white, fontSize: 24, letterSpacing: 1),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 12),
                // --- Caracteres ---
                for (final (i, ligne) in _lignes.indexed)
                  Row(children: [
                    for (final (j, c) in ligne.split('').indexed)
                      _touche(
                        _majuscules ? c.toUpperCase() : c,
                        () => _ajouter(_majuscules ? c.toUpperCase() : c),
                        // Le "a" : au milieu du clavier, la ou l'on
                        // commence le plus souvent.
                        autofocus: i == 1 && j == 0,
                      ),
                  ]),
                // --- Fonctions ---
                Row(children: [
                  _touche(_majuscules ? 'abc' : 'ABC',
                      () => setState(() => _majuscules = !_majuscules),
                      flex: 2),
                  _touche('.com', () => _ajouter('.com'), flex: 2),
                  _touche('Espace', () => _ajouter(' '), flex: 3),
                  _touche('⌫', _effacer, flex: 2, cle: 'clavier_effacer'),
                  if (widget.masque)
                    _touche(_cache ? 'Afficher' : 'Masquer',
                        () => setState(() => _cache = !_cache),
                        flex: 2),
                ]),
                Row(children: [
                  _touche('Annuler', () => Navigator.of(context).pop(),
                      flex: 1),
                  _touche('Valider', _valider,
                      flex: 1, principal: true, cle: 'clavier_valider'),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _touche(
    String libelle,
    VoidCallback action, {
    int flex = 1,
    bool autofocus = false,
    bool principal = false,
    String? cle,
  }) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: TvFocusable(
          key: cle == null ? null : Key(cle),
          onActivate: action,
          autofocus: autofocus,
          borderRadius: BorderRadius.circular(8),
          echelleFocus: 1.08,
          child: GestureDetector(
            onTap: action,
            child: Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: principal ? TColors.primary : const Color(0xFF2A2F3A),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                libelle,
                style: TextStyle(
                  color: principal ? Colors.black : Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
