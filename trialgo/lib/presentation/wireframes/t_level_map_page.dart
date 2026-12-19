// =============================================================
// FICHIER : lib/presentation/wireframes/t_level_map_page.dart
// ROLE   : Carte des niveaux - trading cards inclinees + connecteurs
// COUCHE : Presentation > Wireframes
// =============================================================
//
// REFONTE ENHANCEMENT :
// ---------------------
// - Chaque niveau devient une TRADING CARD rectangulaire (110x140)
//   avec rotation legere (~+/-5 deg) pour un rendu dynamique
// - Contours designes : double bordure (gradient exterieur + trait
//   clair interieur, style carte a collectionner Hearthstone-like)
// - Connecteurs pointilles entre les cartes, colore selon la zone
// - Etat de chaque carte bien differencie :
//     completed : fond dore + etoiles visibles
//     current   : fond orange + glow pulsant + mascot flottant
//     locked    : silhouette grise + cadenas
// - Badge D1/D2/D3 dans le coin superieur
// - Mini label "Partie X / Y" dans le coin inferieur pour situer
//   le tour dans la distance (voir PlanNiveaux)
// =============================================================

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:trialgo/presentation/widgets/core/tv_focusable.dart';
import 'package:trialgo/core/design_system/tokens/colors.dart';
import 'package:trialgo/core/design_system/tokens/elevation.dart';
import 'package:trialgo/core/design_system/tokens/motion.dart';
import 'package:trialgo/core/design_system/tokens/radius.dart';
import 'package:trialgo/core/design_system/tokens/spacing.dart';
import 'package:trialgo/core/design_system/tokens/typography.dart';
import 'package:trialgo/domain/usecases/generate_logical_nodes_usecase.dart';
import 'package:trialgo/presentation/providers/graph_provider.dart';
import 'package:trialgo/presentation/providers/profile_provider.dart';
import 'package:trialgo/presentation/widgets/core/contenu_large.dart';
import 'package:trialgo/presentation/widgets/core/page_scaffold.dart';
import 'package:trialgo/presentation/wireframes/t_locale.dart';
import 'package:trialgo/presentation/wireframes/widgets/home/echange_etoiles.dart';

// =============================================================
// MODELE INTERNE : entree de la serpentine
// =============================================================

enum _NodeKind { zoneBanner, level }

class _PathNode {
  final _NodeKind kind;
  final int levelNumber;
  final int distance;
  final int indexInDistance; // 1-based dans la zone (Partie X / Y)
  final int totalInDistance; // nombre total de niveaux dans cette zone
  final bool completed;
  final bool current;
  final bool locked;
  final int stars;
  final String zoneLabel;
  final Color zoneColor;
  // URL de l'image representative de la partie (receptrice du 1er trio
  // de la table). Permet d'afficher un visuel dans la carte de niveau.
  // Null si on ne peut pas le resoudre (pool pas pret, table vide).
  final String? imageUrl;

  const _PathNode.zone({required this.zoneLabel, required this.zoneColor})
    : kind = _NodeKind.zoneBanner,
      levelNumber = 0,
      distance = 0,
      indexInDistance = 0,
      totalInDistance = 0,
      completed = false,
      current = false,
      locked = false,
      stars = 0,
      imageUrl = null;

  const _PathNode.level({
    required this.levelNumber,
    required this.distance,
    required this.indexInDistance,
    required this.totalInDistance,
    required this.completed,
    required this.current,
    required this.locked,
    required this.stars,
    required this.zoneColor,
    this.imageUrl,
  }) : kind = _NodeKind.level,
       zoneLabel = '';
}

// =============================================================
// COULEURS DE ZONE (pastel soft, kid-friendly)
// =============================================================
// D1-D3 : tonalites douces (vert menthe, peche, lilas) pour debut
// de progression. D4-D5 : tonalites plus intenses (corail, indigo)
// pour signaler les zones avancees / experts. Evite le rouge sature
// pour ne pas signaler "danger" a un enfant.
const Color _zoneColorD1 = Color(0xFF7EE7C1);
const Color _zoneColorD2 = Color(0xFFFFB87C);
const Color _zoneColorD3 = Color(0xFFA9A3E5);
const Color _zoneColorD4 = Color(0xFFFF8F87);
const Color _zoneColorD5 = Color(0xFF7AB6FF);

// =============================================================
// WIDGET : TLevelMapPage
// =============================================================

class TLevelMapPage extends ConsumerStatefulWidget {
  const TLevelMapPage({super.key});

  @override
  ConsumerState<TLevelMapPage> createState() => _TLevelMapPageState();
}

class _TLevelMapPageState extends ConsumerState<TLevelMapPage>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();

  /// Repere la carte du niveau a jouer (mise en page paysage).
  final _cleNiveauCourant = GlobalKey();

  /// Pulse du niveau courant (boucle infinie 1.5s reverse).
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _pulse.dispose();
    super.dispose();
  }

  /// Defile doucement vers le niveau courant.
  void _scrollToCurrent() {
    if (!_scroll.hasClients) return;
    // Grand ecran : la carte du niveau est deja construite.
    final carte = _cleNiveauCourant.currentContext;
    if (carte != null) {
      Scrollable.ensureVisible(carte, alignment: 0.4);
      return;
    }
    // Telephone : la liste est construite a la demande, on estime.
    // Une ligne de niveau fait 206 points (carte 170, marges 8,
    // pointilles 28), un bandeau de zone environ 108.
    final niveau = ref.read(profileProvider).level;
    final plan = ref.read(graphSyncServiceProvider).logicalNodes?.plan;
    if (plan == null) return;
    final avant = (niveau - 1).clamp(0, plan.total);
    final bandeaux = plan.niveaux.take(avant).map((c) => c.distance).toSet();
    final targetOffset = avant * 206.0 + (bandeaux.length + 1) * 108.0 - 200.0;
    _scroll.animateTo(
      targetOffset.clamp(0.0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 600),
      curve: TCurve.standard,
    );
  }

  // =============================================================
  // GENERATION DU CHEMIN
  // =============================================================

  List<_PathNode> _buildPath(
    int currentLevel,
    String Function(String) tr,
    LogicalNodesPool pool,
    Map<int, int> etoiles,
  ) {
    final plan = pool.plan;
    final result = <_PathNode>[];

    for (var i = 0; i < plan.total; i++) {
      final config = plan.niveaux[i];
      final lvl = i + 1;
      final k = config.distance;
      final zoneColor = _zoneColorForDistance(k);

      if (config.rang == 1) {
        result.add(
          _PathNode.zone(zoneLabel: _zoneLabelFor(k, tr), zoneColor: zoneColor),
        );
      }

      // Image du niveau : la receptrice d'un trio de la distance, pris
      // a intervalles reguliers. Le premier trio de chaque table etait
      // toujours celui de la MEME chaine : toute une zone affichait la
      // meme image.
      final table = pool.table(distance: k, tableIndex: 0);
      final completed = lvl < currentLevel;
      result.add(
        _PathNode.level(
          levelNumber: lvl,
          distance: k,
          indexInDistance: config.rang,
          totalInDistance: config.rangMax,
          completed: completed,
          current: lvl == currentLevel,
          locked: lvl > currentLevel,
          // Niveau passe = au moins une etoile. Le detail vient de
          // l'historique (« 2 » etait affiche partout, quel que soit
          // le resultat).
          stars: completed ? (etoiles[lvl] ?? 1) : 0,
          zoneColor: zoneColor,
          imageUrl: table.isEmpty
              ? null
              : table[(config.rang - 1) * table.length ~/ config.rangMax]
                  .cardC
                  .imageUrl,
        ),
      );
    }

    // Apres le dernier niveau : le mode Maitre, sans fin. Une seule
    // case, qui porte le numero du niveau atteint.
    final atteint = currentLevel > plan.total;
    result
      ..add(_PathNode.zone(
        zoneLabel: tr('levelmap.zone_master'),
        zoneColor: TColors.primaryVariant,
      ))
      ..add(_PathNode.level(
        levelNumber: atteint ? currentLevel : plan.total + 1,
        distance: 0,
        indexInDistance: 1,
        totalInDistance: 1,
        completed: false,
        current: atteint,
        locked: !atteint,
        stars: 0,
        zoneColor: TColors.primaryVariant,
      ));

    return result;
  }

  Color _zoneColorForDistance(int k) {
    switch (k) {
      case 1:
        return _zoneColorD1;
      case 2:
        return _zoneColorD2;
      case 3:
        return _zoneColorD3;
      case 4:
        return _zoneColorD4;
      case 5:
        return _zoneColorD5;
      default:
        return _zoneColorD1;
    }
  }

  String _zoneLabelFor(int k, String Function(String) tr) {
    switch (k) {
      case 1:
        return tr('levelmap.zone_d1');
      case 2:
        return tr('levelmap.zone_d2');
      case 3:
        return tr('levelmap.zone_d3');
      case 4:
        return tr('levelmap.zone_d4');
      case 5:
        return tr('levelmap.zone_d5');
      default:
        return 'ZONE';
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = TLocale.of(context);
    final profile = ref.watch(profileProvider);
    final pool = ref.watch(graphSyncServiceProvider).logicalNodes;

    if (pool == null) {
      return PageScaffold(
        title: tr('levelmap.title'),
        child: const SizedBox.shrink(),
      );
    }

    // Meilleur resultat connu de chaque niveau.
    final etoiles = <int, int>{};
    for (final partie in profile.recentSessions) {
      if (partie.starsEarned > (etoiles[partie.level] ?? 0)) {
        etoiles[partie.level] = partie.starsEarned;
      }
    }
    final path = _buildPath(profile.level, tr, pool, etoiles);
    // La case Maitre (distance 0) ne compte pas dans « 4/15 ».
    final levelsOnly = path
        .where((n) => n.kind == _NodeKind.level && n.distance > 0)
        .toList();
    final completedCount = levelsOnly.where((n) => n.completed).length;

    return PageScaffold(
      title: tr('levelmap.title'),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: TSpacing.md),
          child: Center(
            child: _buildProgressBadge(
              completed: completedCount,
              total: levelsOnly.length,
            ),
          ),
        ),
      ],
      largeurMax: kLargeurMaxPaysage,
      child: LayoutBuilder(
        builder: (context, contraintes) => estEcranPaysage(contraintes)
            ? _cartePaysage(path)
            : _carteTelephone(path),
      ),
    );
  }

  // =============================================================
  // MISE EN PAGE : TELEPHONE (le chemin qui serpente)
  // =============================================================
  Widget _carteTelephone(List<_PathNode> path) {
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.only(top: TSpacing.md, bottom: TSpacing.huge),
      itemCount: path.length,
      itemBuilder: (context, index) {
        final node = path[index];
        if (node.kind == _NodeKind.zoneBanner) {
          return _buildZoneBanner(node);
        }
        // Alternance gauche/droite + dernier node = pas de connecteur apres.
        final levelIndexInPath = path
            .sublist(0, index)
            .where((n) => n.kind == _NodeKind.level)
            .length;
        final alignmentX = levelIndexInPath.isEven ? -0.55 : 0.55;
        final isLastNode = index == path.length - 1;
        return Column(
          children: [
            _buildLevelNodeRow(node, alignmentX, levelIndexInPath),
            // Connecteur vertical pointille entre les cartes
            // (ne pas afficher apres la toute derniere carte).
            if (!isLastNode) _buildConnector(node.zoneColor),
          ],
        );
      },
    );
  }

  // =============================================================
  // MISE EN PAGE : TV ET ORDINATEUR (une rangee par zone)
  // =============================================================
  // Le chemin vertical ne montrait que deux niveaux a la fois sur une
  // TV. Ici chaque zone est une rangee : toute la progression se lit
  // d'un coup d'oeil, et le focus de la telecommande est deja pose sur
  // le niveau a jouer.
  // =============================================================
  Widget _cartePaysage(List<_PathNode> path) {
    final zones = <(_PathNode, List<_PathNode>)>[];
    for (final node in path) {
      if (node.kind == _NodeKind.zoneBanner) {
        zones.add((node, []));
      } else {
        zones.last.$2.add(node);
      }
    }
    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.only(bottom: TSpacing.xl),
      child: Column(
        children: [
          for (final (zone, niveaux) in zones) ...[
            _buildZoneBanner(zone, serre: true),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (final node in niveaux)
                  KeyedSubtree(
                    key: node.current ? _cleNiveauCourant : null,
                    child: _buildTradingCard(node, node.levelNumber,
                        largeur: 122, autofocus: node.current),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProgressBadge({required int completed, required int total}) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TSpacing.sm,
        vertical: TSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: TColors.primaryVariant.withValues(alpha: 0x33 / 255),
        borderRadius: const BorderRadius.all(Radius.circular(TRadius.full)),
        border: Border.all(
          color: TColors.primaryVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.emoji_events_rounded,
            color: TColors.primaryVariant,
            size: 14,
          ),
          const SizedBox(width: TSpacing.xs),
          Text(
            '$completed/$total',
            style: TTypography.numericSm(color: TColors.primaryVariant),
          ),
        ],
      ),
    );
  }

  // =============================================================
  // WIDGET : banniere de zone
  // =============================================================

  Widget _buildZoneBanner(_PathNode node, {bool serre = false}) {
    final colors = TColors.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: TSpacing.lg,
        vertical: serre ? TSpacing.sm : TSpacing.xl,
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.transparent, node.zoneColor],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: TSpacing.md),
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: node.zoneColor.withValues(alpha: 0x40 / 255),
                    border: Border.all(color: node.zoneColor, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: node.zoneColor.withValues(alpha: 0.3),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.map_outlined,
                    size: 18,
                    color: node.zoneColor,
                  ),
                ),
                const SizedBox(height: TSpacing.xs),
                Text(
                  node.zoneLabel,
                  style: TTypography.labelSm(color: colors.textSecondary),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [node.zoneColor, Colors.transparent],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =============================================================
  // CONNECTEUR VERTICAL ENTRE LES CARTES
  // =============================================================

  /// Ligne pointillee verticale entre deux cartes, couleur de la zone.
  /// CustomPaint pour dessiner des dots proprement.
  Widget _buildConnector(Color zoneColor) {
    return SizedBox(
      height: 28,
      child: CustomPaint(
        size: const Size.fromHeight(28),
        painter: _DottedConnectorPainter(color: zoneColor),
      ),
    );
  }

  // =============================================================
  // ROW D'UN NIVEAU AVEC ALIGNEMENT SERPENTIN
  // =============================================================

  Widget _buildLevelNodeRow(
    _PathNode node,
    double alignmentX,
    int indexInPath,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: TSpacing.xs),
      child: Align(
        alignment: Alignment(alignmentX, 0),
        child: _buildTradingCard(node, indexInPath),
      ),
    );
  }

  // =============================================================
  // LA TRADING CARD ELLE-MEME
  // =============================================================

  Widget _buildTradingCard(_PathNode node, int indexInPath,
      {double largeur = 140, bool autofocus = false}) {
    // Inclinaison stable pseudo-aleatoire : le meme niveau aura
    // toujours la meme inclinaison entre les builds. Amplitude
    // ~-5° a +5° (en radians : -0.09 a +0.09).
    final tiltRad = ((indexInPath * 17) % 11 - 5) * 0.018;

    return TvFocusable(
      onActivate: () => _handleLevelTap(node),
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(20),
      child: GestureDetector(
        onTap: () => _handleLevelTap(node),
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          // Conteneur plus grand pour accueillir mascotte et ombre
          // debordante sans clip.
          width: largeur,
          height: 170,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // --- Etoiles au-dessus (completed) ---
              if (node.completed)
                Positioned(top: 0, child: _buildStars(node.stars)),

              // --- La carte inclinee ---
              Positioned(
                top: 16,
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, child) {
                    final pulseScale = node.current
                        ? 1.0 + 0.04 * _pulse.value
                        : 1.0;
                    return Transform.rotate(
                      angle: tiltRad,
                      child: Transform.scale(scale: pulseScale, child: child),
                    );
                  },
                  child: _buildCardContent(node),
                ),
              ),

            ],
          ),
        ),
      ),
    );
  }

  /// Contenu interne de la carte. STRUCTURE EN 3 BANDES :
  ///   - Top strip : badge distance (D1..D5) + couleur de zone
  ///   - Image zone : visuel receptrice (ou lock/verrou si locked)
  ///   - Bottom strip : numero de niveau + "Partie X/Y"
  /// La carte respecte les conventions trading-card (double bordure
  /// gradient + contenu masque en arrondi) tout en mettant en avant
  /// une VRAIE image du jeu plutot qu'un simple numero.
  Widget _buildCardContent(_PathNode node) {
    final colors = TColors.of(context);

    // Couleur du strip/badge pour contraste selon l'etat :
    //   - current / completed : fond zoneColor pleine intensite
    //   - locked              : gris de surface (sans spoiler l'image)
    final stripColor = node.locked
        ? colors.bgRaised
        : node.zoneColor.withValues(alpha: 0.9);
    final stripTextColor = node.locked ? colors.textTertiary : Colors.white;

    // Glow autour de la carte : fort sur current (doit attirer l'oeil),
    // doux sur completed (victoire passee), tres subtil sur locked.
    final List<BoxShadow> outerShadow;
    if (node.current) {
      outerShadow = TElevation.glowPrimary;
    } else if (node.completed) {
      outerShadow = TElevation.glowGold;
    } else {
      outerShadow = TElevation.subtle;
    }

    return Container(
      // Ombre de fond pour la sensation "posee sur la table".
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(TRadius.lg)),
        boxShadow: outerShadow,
      ),
      child: Container(
        // Couche externe : gradient de bordure (effet trading card).
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              node.zoneColor.withValues(alpha: 0.85),
              node.zoneColor.withValues(alpha: 0.45),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: const BorderRadius.all(Radius.circular(TRadius.lg)),
        ),
        child: ClipRRect(
          // ClipRRect masque l'image au coin arrondi interieur.
          borderRadius: const BorderRadius.all(Radius.circular(TRadius.md)),
          child: Container(
            width: 108,
            height: 138,
            color: colors.surface,
            child: Column(
              children: [
                // --- Bande superieure : distance ---
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: 6,
                  ),
                  color: stripColor,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        node.distance == 0
                            ? TLocale.of(context)('levelmap.master_short')
                            : 'D${node.distance}',
                        style: TTypography.labelSm(
                          color: stripTextColor,
                        ).copyWith(fontWeight: FontWeight.w800),
                      ),
                      if (node.current)
                        const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 14,
                        )
                      else if (node.completed)
                        const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 14,
                        )
                      else
                        Icon(
                          Icons.lock_rounded,
                          color: colors.textTertiary,
                          size: 12,
                        ),
                    ],
                  ),
                ),

                // --- Image centrale (receptrice representative) ---
                Expanded(child: _buildCardImage(node, colors)),

                // --- Bande inferieure : numero + Partie X/Y ---
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: 6,
                  ),
                  decoration: BoxDecoration(color: stripColor),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'N${node.levelNumber}',
                        style: TTypography.labelSm(
                          color: stripTextColor,
                        ).copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        node.distance == 0
                            ? '∞'
                            : '${node.indexInDistance}/${node.totalInDistance}',
                        style: TTypography.labelSm(color: stripTextColor),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Zone image de la carte. Gere 3 cas :
  ///   - current/completed avec imageUrl : image reseau cachee + overlay
  ///     de la couleur de zone pour harmoniser, glow doux sur current
  ///   - locked : silhouette grise + cadenas (pas de spoiler visuel)
  ///   - sans imageUrl (table vide / hors ligne) : fallback icone
  Widget _buildCardImage(_PathNode node, TSurfaceColors colors) {
    if (node.locked) {
      // Silhouette verrouillee : on ne spoil pas l'image de la prochaine
      // zone. Couleur neutre + cadenas central.
      return Container(
        color: colors.bgSunken,
        alignment: Alignment.center,
        child: Icon(Icons.lock_rounded, color: colors.textTertiary, size: 30),
      );
    }

    final url = node.imageUrl;
    if (url == null || url.isEmpty) {
      // Fallback : pas d'URL resolvable. On affiche le numero en grand
      // sur fond de zone pour que la carte reste informative.
      return Container(
        color: node.zoneColor.withValues(alpha: 0.25),
        alignment: Alignment.center,
        child: Text(
          '${node.levelNumber}',
          style: TTypography.displaySm(color: colors.textPrimary),
        ),
      );
    }

    // Image reelle. On superpose un tint leger de la couleur de zone
    // sur completed pour signaler "deja jouee" sans l'obscurcir, et
    // rien sur current (image pleinement visible pour accrocher).
    return Stack(
      fit: StackFit.expand,
      children: [
        CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          placeholder: (_, _) => Container(
            color: colors.bgRaised,
            alignment: Alignment.center,
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: node.zoneColor,
              ),
            ),
          ),
          errorWidget: (_, _, _) => Container(
            color: colors.bgRaised,
            alignment: Alignment.center,
            child: Icon(
              Icons.image_outlined,
              color: colors.textTertiary,
              size: 24,
            ),
          ),
        ),
        if (node.completed)
          // Tint dore tres subtil pour marquer "deja fait", mais image
          // reste lisible.
          Container(color: TColors.primaryVariant.withValues(alpha: 0.15)),
        if (node.current)
          // Glow discret haut -> bas pour attirer l'oeil sur le niveau
          // courant sans masquer l'image (gradient top->transparent).
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [
                  TColors.primary.withValues(alpha: 0.25),
                  Colors.transparent,
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// Row de 3 etoiles (pleines selon [filled]) avec leger glow sur
  /// les etoiles pleines.
  Widget _buildStars(int filled) {
    final colors = TColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        final isFilled = i < filled;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1),
          child: Icon(
            isFilled ? Icons.star_rounded : Icons.star_outline_rounded,
            size: 16,
            color: isFilled ? TColors.primaryVariant : colors.borderStrong,
            shadows: isFilled
                ? [
                    BoxShadow(
                      color: TColors.primaryVariant.withValues(alpha: 0.5),
                      blurRadius: 6,
                    ),
                  ]
                : null,
          ),
        );
      }),
    );
  }

  // =============================================================
  // NAVIGATION : tap sur niveau
  // =============================================================

  void _handleLevelTap(_PathNode node) {
    if (node.kind != _NodeKind.level) return;

    if (node.locked) {
      final tr = TLocale.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'levelmap.unlock_hint',
            ).replaceAll('{n}', '${node.levelNumber - 1}'),
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    lancerPartie(context, ref, node.levelNumber);
  }
}

// =============================================================
// PAINTER : ligne pointillee verticale (connecteur inter-cartes)
// =============================================================

class _DottedConnectorPainter extends CustomPainter {
  final Color color;

  _DottedConnectorPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.5)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    // 4 dots verticalement centres.
    const dotCount = 4;
    final cx = size.width / 2;
    final spacing = size.height / (dotCount + 1);
    for (int i = 1; i <= dotCount; i++) {
      canvas.drawCircle(Offset(cx, spacing * i), 2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DottedConnectorPainter old) =>
      old.color != color;
}
