// =============================================================
// FICHIER : lib/presentation/wireframes/widgets/game/carte_mixalgo.dart
// ROLE   : La carte MIXALGO a l'ecran : cadre, etiquette de role,
//          dos de carte, etats (choisie, juste, fausse)
// COUCHE : Presentation > Wireframes > Widgets
// =============================================================
//
// D'OU VIENT LE DESSIN
// --------------------
// Des deux maquettes du dossier cartes/ a la racine du depot :
//   - 10.PNG : la face. Cadre orange a pans coupes (coin haut droit
//     et coin bas gauche biseautes), trois encoches sur le flanc
//     gauche, illustration en haut, bandeau bleu nuit en bas avec le
//     nom en capitales cyan ;
//   - derriere_carte.png : le dos (circuit bleu, cadre orange,
//     « MIXALGO » vertical), recadre dans statics/dos_carte.webp.
//
// Le cadre est PEINT (CustomPainter), pas une image : il doit suivre
// toutes les tailles (90 points sur telephone, 230 sur un ecran de
// PC) et changer de couleur selon l'etat de la carte. Une image
// etiree aurait des bords baveux et un seul coloris.
//
// LES ETIQUETTES DE ROLE
// ----------------------
// Une carte est neutre : son role depend de sa PLACE dans le trio
// (voir TRIALGO_CORE.md). L'etiquette « ÉMETTRICE », « CÂBLE » ou
// « RÉCEPTRICE » est donc portee par l'emplacement, pas par la
// carte : la meme image peut etre receptrice a une question et
// emettrice a la suivante. Couleurs constantes dans tout le jeu :
// bleu, orange, vert (les memes que l'ancien trio).
//
// LA CARTE A TROUVER
// ------------------
// Elle s'affiche de DOS, a SA place dans l'equation E + C = R, avec
// l'etiquette de son role : si c'est le cable qui manque, le « ? »
// est entre le « + » et le « = ». Avant, la carte masquee etait
// toujours rangee en troisieme position, quelle qu'elle soit : un
// cable manquant apparaissait apres le « = », sous l'etiquette
// « Receptrice », et la receptrice visible sous l'etiquette « Cable ».
// =============================================================

import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:trialgo/presentation/widgets/core/tv_focusable.dart';

// =============================================================
// CONSTANTES VISUELLES
// =============================================================

/// Rapport largeur / hauteur d'une carte (maquette 280 x 413 = 0,68,
/// arrondi a 0,7 pour laisser un peu plus d'illustration).
const double kRapportCarte = 0.7;

/// Orange du cadre (maquette 10.PNG).
const Color kOrangeCadre = Color(0xFFFF8A1F);

/// Or clair : reflet du cadre.
const Color kOrCadre = Color(0xFFFFC15A);

/// Bleu nuit du bandeau du nom.
const Color kNuitBandeau = Color(0xFF0B1A33);

/// Cyan du nom de carte.
const Color kCyanNom = Color(0xFF35C2F2);

/// Etiquette du chemin du dos de carte.
const String kDosCarte = 'statics/dos_carte.webp';

// =============================================================
// ROLES
// =============================================================

/// Role d'un EMPLACEMENT du trio (jamais d'une carte).
enum RoleCarte { emettrice, cable, receptrice }

extension RoleCarteVisuel on RoleCarte {
  /// Couleur du role, identique partout dans le jeu.
  Color get couleur => switch (this) {
        RoleCarte.emettrice => const Color(0xFF42A5F5),
        RoleCarte.cable => const Color(0xFFFF6B35),
        RoleCarte.receptrice => const Color(0xFF66BB6A),
      };

  /// Cle de traduction du libelle (t_locale.dart).
  String get cleLibelle => switch (this) {
        RoleCarte.emettrice => 'game.emettrice',
        RoleCarte.cable => 'game.cable',
        RoleCarte.receptrice => 'game.receptrice',
      };
}

// =============================================================
// ETATS
// =============================================================

/// Etat visuel d'une carte.
enum EtatCarte {
  /// Carte ordinaire.
  normale,

  /// Choisie par le joueur, reponse pas encore jugee.
  choisie,

  /// Bonne reponse (revelee ou choisie juste).
  juste,

  /// Choisie a tort.
  fausse,

  /// Hors jeu (une autre carte a ete choisie) : attenuee.
  eteinte,
}

Color _couleurCadre(EtatCarte etat) => switch (etat) {
      EtatCarte.juste => const Color(0xFF4CD964),
      EtatCarte.fausse => const Color(0xFFFF4D4F),
      EtatCarte.choisie => const Color(0xFFFFD54F),
      _ => kOrangeCadre,
    };

// =============================================================
// LE CADRE PEINT
// =============================================================

/// Contour de la carte : rectangle a deux coins biseautes.
///
/// Partage entre le peintre du cadre et le decoupage de
/// l'illustration (ClipPath), pour que l'image epouse exactement
/// les pans coupes.
Path cheminCarte(Size s, {double retrait = 0}) {
  final biseau = s.width * 0.12;
  final r = s.width * 0.05;
  final g = retrait;
  final d = s.width - retrait;
  final h = retrait;
  final b = s.height - retrait;
  return Path()
    ..moveTo(g + r, h)
    ..lineTo(d - biseau, h)
    ..lineTo(d, h + biseau)
    ..lineTo(d, b - r)
    ..quadraticBezierTo(d, b, d - r, b)
    ..lineTo(g + biseau, b)
    ..lineTo(g, b - biseau)
    ..lineTo(g, h + r)
    ..quadraticBezierTo(g, h, g + r, h)
    ..close();
}

/// Peint le cadre orange de la maquette 10.PNG.
class CadreCartePainter extends CustomPainter {
  final Color couleur;

  /// Intensite du halo exterieur, de 0 (aucun) a 1.
  final double halo;

  const CadreCartePainter({required this.couleur, this.halo = 0});

  @override
  void paint(Canvas canvas, Size size) {
    final epaisseur = math.max(2.0, size.width * 0.035);
    final contour = cheminCarte(size, retrait: epaisseur / 2);

    // Halo : le cadre « s'allume » au survol, au focus et au verdict.
    if (halo > 0) {
      canvas.drawPath(
        contour,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = epaisseur * 2.5
          ..color = couleur.withValues(alpha: 0.45 * halo)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, epaisseur * 2.2),
      );
    }

    // Le trait principal, en degrade (reflet en haut a gauche).
    canvas.drawPath(
      contour,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = epaisseur
        ..strokeJoin = StrokeJoin.round
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(couleur, Colors.white, 0.35)!,
            couleur,
            Color.lerp(couleur, Colors.black, 0.25)!,
          ],
        ).createShader(Offset.zero & size),
    );

    // Filet interieur clair : donne l'epaisseur « plaque » du cadre.
    canvas.drawPath(
      cheminCarte(size, retrait: epaisseur * 1.35),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, epaisseur * 0.18)
        ..color = Colors.white.withValues(alpha: 0.18),
    );

    // Les trois encoches du flanc gauche, a mi-hauteur.
    final encoche = Paint()
      ..color = Color.lerp(couleur, Colors.white, 0.15)!
      ..strokeWidth = math.max(1.2, epaisseur * 0.55)
      ..strokeCap = StrokeCap.round;
    final xG = epaisseur * 1.9;
    final yMilieu = size.height * 0.42;
    final pas = size.height * 0.04;
    for (var i = -1; i <= 1; i++) {
      final y = yMilieu + i * pas;
      canvas.drawLine(
          Offset(xG, y), Offset(xG + size.width * 0.05, y - pas * 0.5), encoche);
    }

    // Petit voyant dans le biseau haut droit.
    canvas.drawCircle(
      Offset(size.width - size.width * 0.105, size.width * 0.105),
      math.max(1.5, size.width * 0.018),
      Paint()..color = Color.lerp(couleur, Colors.white, 0.5)!,
    );
  }

  @override
  bool shouldRepaint(CadreCartePainter old) =>
      old.couleur != couleur || old.halo != halo;
}

// =============================================================
// L'ETIQUETTE DE ROLE
// =============================================================

/// Pastille « ÉMETTRICE / CÂBLE / RÉCEPTRICE » posee a cheval sur le
/// haut de la carte.
class EtiquetteRole extends StatelessWidget {
  final RoleCarte role;
  final String libelle;
  final double largeurCarte;

  const EtiquetteRole({
    super.key,
    required this.role,
    required this.libelle,
    required this.largeurCarte,
  });

  @override
  Widget build(BuildContext context) {
    final taille = (largeurCarte * 0.075).clamp(8.0, 13.0);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: taille * 0.9,
        vertical: taille * 0.3,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(role.couleur, Colors.white, 0.15)!,
            Color.lerp(role.couleur, Colors.black, 0.2)!,
          ],
        ),
        borderRadius: BorderRadius.circular(taille),
        border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 1),
        boxShadow: [
          BoxShadow(
            color: role.couleur.withValues(alpha: 0.55),
            blurRadius: 8,
          ),
        ],
      ),
      child: Text(
        libelle.toUpperCase(),
        maxLines: 1,
        style: GoogleFonts.rajdhani(
          fontSize: taille,
          height: 1.1,
          fontWeight: FontWeight.w800,
          letterSpacing: taille * 0.12,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// Hauteur ajoutee au-dessus d'une carte qui porte une etiquette
/// (l'etiquette deborde de moitie hors de la carte).
double hauteurEtiquette(double largeurCarte) =>
    (largeurCarte * 0.075).clamp(8.0, 13.0) * 1.1;

// =============================================================
// LA CARTE
// =============================================================

/// Une carte MIXALGO, face visible ou de dos.
class CarteMixalgo extends StatefulWidget {
  /// URL de l'illustration. Ignoree si [deDos].
  final String? imageUrl;

  /// Nom (libelle) de la carte, affiche dans le bandeau.
  final String nom;

  /// Largeur de la carte ; la hauteur en decoule ([kRapportCarte]).
  final double largeur;

  /// Role de l'emplacement : affiche l'etiquette s'il est donne.
  final RoleCarte? role;

  /// Libelle traduit du role (obligatoire si [role] est donne).
  final String? libelleRole;

  /// Carte retournee : dos MIXALGO et « ? » lumineux.
  final bool deDos;

  final EtatCarte etat;

  /// Tap simple (choisir). Nul = carte non interactive.
  final VoidCallback? onTap;

  /// Double tap ou appui long : voir la carte en grand.
  final VoidCallback? onVoir;

  /// Prend le focus de la telecommande a sa creation.
  final bool autofocus;

  /// Animation 0..1 qui fait respirer le « ? » (optionnelle).
  final Animation<double>? pulsation;

  const CarteMixalgo({
    super.key,
    required this.nom,
    required this.largeur,
    this.imageUrl,
    this.role,
    this.libelleRole,
    this.deDos = false,
    this.etat = EtatCarte.normale,
    this.onTap,
    this.onVoir,
    this.autofocus = false,
    this.pulsation,
  });

  /// Hauteur totale occupee, etiquette comprise.
  static double hauteurTotale(double largeur, {bool avecEtiquette = false}) =>
      largeur / kRapportCarte + (avecEtiquette ? hauteurEtiquette(largeur) : 0);

  @override
  State<CarteMixalgo> createState() => _CarteMixalgoState();
}

class _CarteMixalgoState extends State<CarteMixalgo> {
  /// Survol a la souris (version web / PC) : la carte se souleve.
  bool _survol = false;

  @override
  Widget build(BuildContext context) {
    final l = widget.largeur;
    final h = l / kRapportCarte;
    final couleur = widget.deDos && widget.role != null
        ? widget.role!.couleur
        : _couleurCadre(widget.etat);
    final interactive = widget.onTap != null;
    final allumee = _survol && interactive;

    final halo = switch (widget.etat) {
      EtatCarte.juste || EtatCarte.fausse => 1.0,
      EtatCarte.choisie => 0.8,
      _ => allumee ? 0.7 : (widget.deDos ? 0.5 : 0.0),
    };

    Widget carte = SizedBox(
      width: l,
      height: h,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Fond + illustration, decoupes selon les pans du cadre.
          ClipPath(
            clipper: _DecoupeCarte(),
            child: widget.deDos ? _dos(l) : _face(l, h),
          ),
          // Le cadre, par-dessus.
          IgnorePointer(
            child: CustomPaint(
              painter: CadreCartePainter(couleur: couleur, halo: halo),
            ),
          ),
          if (widget.etat == EtatCarte.juste || widget.etat == EtatCarte.fausse)
            Positioned(
              top: l * 0.06,
              right: l * 0.06,
              child: _pastilleVerdict(l, widget.etat == EtatCarte.juste),
            ),
        ],
      ),
    );

    // Carte eteinte : une autre a ete choisie.
    if (widget.etat == EtatCarte.eteinte) {
      carte = Opacity(opacity: 0.45, child: carte);
    }

    // Soulevement au survol / a la selection.
    final leve = allumee || widget.etat == EtatCarte.choisie;
    carte = AnimatedSlide(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      offset: Offset(0, leve ? -0.025 : 0),
      child: AnimatedScale(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        scale: leve ? 1.04 : 1.0,
        child: carte,
      ),
    );

    if (widget.role != null) {
      final he = hauteurEtiquette(l);
      carte = SizedBox(
        width: l,
        height: h + he,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Positioned(top: he, left: 0, right: 0, child: carte),
            Positioned(
              top: 0,
              child: EtiquetteRole(
                role: widget.role!,
                libelle: widget.libelleRole ?? '',
                largeurCarte: l,
              ),
            ),
          ],
        ),
      );
    }

    if (widget.onTap == null && widget.onVoir == null) return carte;

    carte = MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _survol = true),
      onExit: (_) => setState(() => _survol = false),
      child: GestureDetector(
        onTap: widget.onTap ?? widget.onVoir,
        onDoubleTap: widget.onTap != null ? widget.onVoir : null,
        onLongPress: widget.onVoir,
        child: carte,
      ),
    );

    if (!interactive) return carte;

    // TvFocusable : fleches pour choisir, OK pour repondre.
    return TvFocusable(
      onActivate: widget.onTap,
      autofocus: widget.autofocus,
      borderRadius: BorderRadius.circular(l * 0.06),
      echelleFocus: 1.05,
      child: carte,
    );
  }

  // -------------------------------------------------------------
  // Face : illustration + bandeau du nom
  // -------------------------------------------------------------
  Widget _face(double l, double h) {
    final hautBandeau = h * 0.2;
    final tailleNom = (l * 0.1).clamp(9.0, 22.0);
    return Container(
      color: kNuitBandeau,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.imageUrl != null && widget.imageUrl!.isNotEmpty)
                  CachedNetworkImage(
                    imageUrl: widget.imageUrl!,
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 200),
                    placeholder: (_, _) => _attente(l),
                    errorWidget: (_, _, _) => _attente(l),
                  )
                else
                  _attente(l),
                // Fondu vers le bandeau : pas de coupure franche.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: hautBandeau * 0.6,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, kNuitBandeau],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Filet orange entre l'image et le bandeau (maquette).
          Container(height: math.max(1.0, l * 0.012), color: kOrangeCadre),
          SizedBox(
            height: hautBandeau,
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: l * 0.08),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.nom.toUpperCase(),
                    maxLines: 1,
                    style: GoogleFonts.rajdhani(
                      fontSize: tailleNom,
                      fontWeight: FontWeight.w800,
                      letterSpacing: tailleNom * 0.08,
                      color: kCyanNom,
                      shadows: [
                        Shadow(
                          color: kCyanNom.withValues(alpha: 0.5),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _attente(double l) => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1A2C55), kNuitBandeau],
          ),
        ),
        child: Center(
          child: Text(
            widget.nom.toUpperCase(),
            style: GoogleFonts.rajdhani(
              fontSize: (l * 0.12).clamp(10.0, 24.0),
              fontWeight: FontWeight.w800,
              color: Colors.white.withValues(alpha: 0.35),
            ),
          ),
        ),
      );

  // -------------------------------------------------------------
  // Dos : maquette derriere_carte + « ? » lumineux
  // -------------------------------------------------------------
  Widget _dos(double l) {
    final couleur = widget.role?.couleur ?? kOrangeCadre;
    final point = Text(
      '?',
      style: GoogleFonts.rajdhani(
        fontSize: l * 0.55,
        height: 1,
        fontWeight: FontWeight.w900,
        color: Colors.white,
        shadows: [
          Shadow(color: couleur, blurRadius: l * 0.12),
          Shadow(color: couleur, blurRadius: l * 0.25),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(kDosCarte, fit: BoxFit.cover, gaplessPlayback: true),
        // Voile sombre : le « ? » doit dominer le motif du dos.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: [
                Colors.black.withValues(alpha: 0.55),
                Colors.black.withValues(alpha: 0.15),
              ],
            ),
          ),
        ),
        Center(
          child: widget.pulsation == null
              ? point
              : AnimatedBuilder(
                  animation: widget.pulsation!,
                  builder: (context, child) => Transform.scale(
                    scale: 0.94 + 0.1 * widget.pulsation!.value,
                    child: child,
                  ),
                  child: point,
                ),
        ),
      ],
    );
  }

  Widget _pastilleVerdict(double l, bool juste) {
    final d = (l * 0.2).clamp(16.0, 34.0);
    final c = juste ? const Color(0xFF4CD964) : const Color(0xFFFF4D4F);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.elasticOut,
      builder: (context, v, child) => Transform.scale(scale: v, child: child),
      child: Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: [BoxShadow(color: c.withValues(alpha: 0.7), blurRadius: 10)],
        ),
        child: Icon(
          juste ? Icons.check_rounded : Icons.close_rounded,
          size: d * 0.68,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _DecoupeCarte extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => cheminCarte(size);

  @override
  bool shouldReclip(_DecoupeCarte oldClipper) => false;
}

// =============================================================
// RETOURNEMENT
// =============================================================

/// Retourne une carte en pivotant autour de l'axe vertical quand
/// [child] change de cle (dos -> face a la revelation).
class RetournementCarte extends StatelessWidget {
  final Widget child;
  const RetournementCarte({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 520),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (enfant, animation) {
        // L'entrant pivote de 90 a 0 degres, le sortant de 0 a 90 :
        // les deux ne sont jamais vus de face en meme temps.
        final rotation = Tween(begin: math.pi / 2, end: 0.0).animate(animation);
        return AnimatedBuilder(
          animation: rotation,
          child: enfant,
          builder: (context, c) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0015)
              ..rotateY(rotation.value),
            child: c,
          ),
        );
      },
      layoutBuilder: (actuel, precedents) => Stack(
        alignment: Alignment.center,
        children: [...precedents, ?actuel],
      ),
      child: child,
    );
  }
}

// =============================================================
// ENTREE ANIMEE
// =============================================================

/// Fait entrer une carte (glisse + fondu + grossit), avec un retard
/// proportionnel a son rang : les six choix « se distribuent » l'un
/// apres l'autre. A recreer (nouvelle cle) a chaque question.
class EntreeCarte extends StatelessWidget {
  final int rang;
  final Widget child;

  /// Direction d'arrivee (en fraction de la taille du widget).
  final Offset depart;

  const EntreeCarte({
    super.key,
    required this.rang,
    required this.child,
    this.depart = const Offset(0, 0.25),
  });

  @override
  Widget build(BuildContext context) {
    // Sous « animations reduites » (reglage d'accessibilite), on pose
    // la carte directement.
    if (MediaQuery.of(context).disableAnimations) return child;
    final total = 380 + rang * 70;
    final debut = (rang * 70) / total;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(debut, 1, curve: Curves.easeOutBack),
      builder: (context, v, enfant) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: FractionalTranslation(
          translation: Offset(depart.dx * (1 - v), depart.dy * (1 - v)),
          child: Transform.scale(scale: 0.85 + 0.15 * v, child: enfant),
        ),
      ),
      child: child,
    );
  }
}

/// Retour haptique leger, sans effet sur le web et les TV.
void vibrationLegere() {
  HapticFeedback.selectionClick();
}
