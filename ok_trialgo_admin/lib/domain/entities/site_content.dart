// =============================================================
// FICHIER : site_content.dart
// ROLE    : Contenu editable de la page d'accueil de mixalgo.com
// =============================================================
//
// CE QUE CETTE ENTITE REPRESENTE
// ------------------------------
// La vitrine (mixalgo.com) est une page statique : tous ses textes
// et ses images ont une valeur PAR DEFAUT ecrite dans le HTML. Ce
// document ne la remplace pas, il la SURCHARGE : chaque champ
// renseigne ici prend la place du texte d'origine, chaque champ
// laisse vide le laisse intact.
//
// D'ou la regle centrale de toJson() : un champ vide n'est PAS
// envoye. Envoyer "" effacerait le titre de la page au lieu de
// revenir au texte par defaut.
//
// LES LIMITES DE LONGUEUR
// -----------------------
// Elles sont celles du contrat backend (le serveur refuse au-dela,
// en 422). Les repeter ici permet au formulaire de bloquer la
// saisie AVANT l'envoi : un compteur de caracteres vaut mieux
// qu'un refus apres coup.
// =============================================================

/// Description d'un champ texte editable : sa cle JSON, son
/// libelle a l'ecran et sa longueur maximale.
class ChampTexte {
  final String cle;
  final String libelle;
  final int max;

  // multiligne : les textes longs (accroche, paragraphes) meritent
  // une zone de saisie haute ; un titre tient sur une ligne.
  final bool multiligne;

  const ChampTexte(this.cle, this.libelle, this.max, {this.multiligne = false});
}

/// Les six champs du hero, dans l'ordre ou ils apparaissent sur la page.
const List<ChampTexte> kChampsHero = [
  ChampTexte('surtitre', 'Surtitre', 80),
  ChampTexte('titre', 'Titre', 120),
  ChampTexte('titre_accent', 'Titre (partie colorée)', 120),
  ChampTexte('accroche', 'Accroche', 400, multiligne: true),
  ChampTexte('bouton_principal', 'Bouton principal', 40),
  ChampTexte('bouton_secondaire', 'Bouton secondaire', 40),
];

/// Les cinq sections editables : cle JSON -> libelle a l'ecran.
/// L'ordre est celui de la page.
const Map<String, String> kSections = {
  'demo': 'Démo jouable',
  'regle': 'La règle',
  'deck': 'Le deck',
  'collectif': 'Mode collectif',
  'telecharger': 'Téléchargement',
};

/// Les deux champs de chaque section.
const List<ChampTexte> kChampsSection = [
  ChampTexte('titre', 'Titre', 120),
  ChampTexte('texte', 'Texte', 600, multiligne: true),
];

/// Limites de la galerie, alignees sur le contrat.
/// 40 et non plus 24 : la grille du deck de la vitrine montre 28
/// illustrations (12 visibles, les autres derriere « Voir les 28 »).
/// A 24, le document d'amorcage, qui recopie la page, ne passait pas.
const int kGalerieMax = 40;
const int kNomMax = 40;
const int kCodeMax = 8;

/// Nombre d'images de la galerie qui forment l'eventail du hero
/// QUAND aucun trio n'est publie (comportement historique).
const int kImagesDuHero = 3;

/// Limites des autres zones d'images, alignees sur le contrat.
const int kTriosMax = 30;
const int kBandeauMax = 40;
const int kCollectifMax = 3;
const int kLectureMax = 200;

/// Cadence du defilement des trios dans le hero (millisecondes).
/// 1 s par defaut : c'est la demande du client.
const int kDefilementDefautMs = 1000;
const int kDefilementMinMs = 500;
const int kDefilementMaxMs = 20000;

// =============================================================
// ZoneImages : les listes d'images simples de la vitrine
// =============================================================
// Chaque zone a sa propre liste dans le document publie. Les trios,
// eux, ont leur propre type (TrioVitrine) : ce ne sont pas trois
// images libres mais une fusion.
enum ZoneImages {
  galerie('galerie', 'Grille du deck', kGalerieMax,
      'Les illustrations de la section « Le deck ». Elles servent aussi '
      'au bandeau défilant si celui-ci est vide.'),
  bandeau('bandeau', 'Bandeau défilant', kBandeauMax,
      'Les deux rangées d\'images qui défilent sous le haut de page. '
      'Vide = les images de la grille du deck.'),
  collectif('collectif', 'Mode collectif', kCollectifMax,
      'Les trois cartes posées sur la table dans la section « Mode '
      'collectif ». Vide = les cartes imprimées d\'origine.');

  final String cle;
  final String libelle;
  final int max;
  final String aide;
  const ZoneImages(this.cle, this.libelle, this.max, this.aide);
}

// =============================================================
// ElementGalerie : une image de la galerie
// =============================================================
class ElementGalerie {
  // Identifiant LOCAL, jamais envoye au serveur. Il sert a garder
  // l'identite d'une ligne quand on la deplace : sans lui, monter
  // une image ferait "glisser" le texte saisi d'une ligne a l'autre,
  // parce que Flutter reutiliserait les champs par position.
  final String idLocal;
  final String imageUrl;
  final String nom;
  final String code;

  const ElementGalerie({
    required this.idLocal,
    required this.imageUrl,
    this.nom = '',
    this.code = '',
  });

  ElementGalerie copyWith({String? nom, String? code}) => ElementGalerie(
        idLocal: idLocal,
        imageUrl: imageUrl,
        nom: nom ?? this.nom,
        code: code ?? this.code,
      );

  // nom et code sont optionnels cote vitrine : on ne les envoie
  // que s'ils sont renseignes, pour la meme raison que les textes.
  Map<String, dynamic> toJson() => {
        'image_url': imageUrl,
        if (nom.trim().isNotEmpty) 'nom': nom.trim(),
        if (code.trim().isNotEmpty) 'code': code.trim(),
      };
}

// =============================================================
// TrioVitrine : une fusion E + C = R montree sur la vitrine
// =============================================================
// Le studio la fabrique a partir d'un VRAI noeud d'un jeu : les
// trois images sont donc une fusion validee, pas trois images
// choisies au hasard. Elle alimente l'eventail du hero (qui fait
// defiler les trios), la section « regle » et la partie de
// demonstration de la vitrine.
class TrioVitrine {
  final String idLocal;
  final ElementGalerie emettrice;
  final ElementGalerie cable;
  final ElementGalerie receptrice;

  /// Phrase facultative qui explique la fusion (section « regle »).
  final String lecture;

  const TrioVitrine({
    required this.idLocal,
    required this.emettrice,
    required this.cable,
    required this.receptrice,
    this.lecture = '',
  });

  TrioVitrine copyWith({String? lecture}) => TrioVitrine(
        idLocal: idLocal,
        emettrice: emettrice,
        cable: cable,
        receptrice: receptrice,
        lecture: lecture ?? this.lecture,
      );

  /// "KEZEU + BABADJI = BEMA", pour l'affichage dans le studio.
  String get equation {
    String n(ElementGalerie g) => g.nom.isNotEmpty ? g.nom : (g.code.isNotEmpty ? g.code : '?');
    return '${n(emettrice)} + ${n(cable)} = ${n(receptrice)}';
  }

  Map<String, dynamic> toJson() => {
        'emettrice': emettrice.toJson(),
        'cable': cable.toJson(),
        'receptrice': receptrice.toJson(),
        if (lecture.trim().isNotEmpty) 'lecture': lecture.trim(),
      };
}

// =============================================================
// ContenuAccueil : le document complet "accueil"
// =============================================================
class ContenuAccueil {
  /// Champs du hero : cle -> valeur. Une cle absente = texte par defaut.
  final Map<String, String> hero;

  /// Images de la galerie (grille du deck), dans l'ordre d'affichage.
  final List<ElementGalerie> galerie;

  /// Images du bandeau defilant (vide = celles de la galerie).
  final List<ElementGalerie> bandeau;

  /// Les trois cartes de la section « mode collectif ».
  final List<ElementGalerie> collectif;

  /// Les fusions qui defilent dans le hero.
  final List<TrioVitrine> trios;

  /// Cadence du defilement, null = valeur par defaut de la vitrine.
  final int? defilementMs;

  /// Sections : cle de section -> (cle de champ -> valeur).
  final Map<String, Map<String, String>> sections;

  /// Date de la derniere publication, null si jamais publie.
  final DateTime? majLe;

  const ContenuAccueil({
    this.hero = const {},
    this.galerie = const [],
    this.bandeau = const [],
    this.collectif = const [],
    this.trios = const [],
    this.defilementMs,
    this.sections = const {},
    this.majLe,
  });

  ContenuAccueil copyWith({
    Map<String, String>? hero,
    List<ElementGalerie>? galerie,
    List<ElementGalerie>? bandeau,
    List<ElementGalerie>? collectif,
    List<TrioVitrine>? trios,
    int? defilementMs,
    Map<String, Map<String, String>>? sections,
    DateTime? majLe,
  }) {
    return ContenuAccueil(
      hero: hero ?? this.hero,
      galerie: galerie ?? this.galerie,
      bandeau: bandeau ?? this.bandeau,
      collectif: collectif ?? this.collectif,
      trios: trios ?? this.trios,
      defilementMs: defilementMs ?? this.defilementMs,
      sections: sections ?? this.sections,
      majLe: majLe ?? this.majLe,
    );
  }

  /// La liste d'images d'une zone.
  List<ElementGalerie> images(ZoneImages zone) => switch (zone) {
        ZoneImages.galerie => galerie,
        ZoneImages.bandeau => bandeau,
        ZoneImages.collectif => collectif,
      };

  /// Copie avec la liste d'une zone remplacee.
  ContenuAccueil avecImages(ZoneImages zone, List<ElementGalerie> liste) =>
      switch (zone) {
        ZoneImages.galerie => copyWith(galerie: liste),
        ZoneImages.bandeau => copyWith(bandeau: liste),
        ZoneImages.collectif => copyWith(collectif: liste),
      };

  // -----------------------------------------------------------
  // Serialisation vers le contrat
  // -----------------------------------------------------------
  // Trois regles :
  //   - un texte vide (ou fait d'espaces) n'est pas envoye ;
  //   - un bloc devenu vide n'est pas envoye non plus : "hero": {}
  //     est inoffensif, mais l'omettre garde le document lisible ;
  //   - majLe n'est jamais envoye, c'est le serveur qui le date.
  Map<String, dynamic> toJson() {
    Map<String, String> nettoyer(Map<String, String> m) => {
          for (final e in m.entries)
            if (e.value.trim().isNotEmpty) e.key: e.value.trim(),
        };

    final heroPropre = nettoyer(hero);
    final sectionsPropres = <String, Map<String, String>>{};
    for (final e in sections.entries) {
      final champs = nettoyer(e.value);
      if (champs.isNotEmpty) sectionsPropres[e.key] = champs;
    }

    return {
      if (heroPropre.isNotEmpty) 'hero': heroPropre,
      if (galerie.isNotEmpty)
        'galerie': [for (final g in galerie) g.toJson()],
      if (bandeau.isNotEmpty)
        'bandeau': [for (final g in bandeau) g.toJson()],
      if (collectif.isNotEmpty)
        'collectif': [for (final g in collectif) g.toJson()],
      if (trios.isNotEmpty) 'trios': [for (final t in trios) t.toJson()],
      // La cadence n'a de sens qu'avec des trios a faire defiler.
      if (trios.isNotEmpty && defilementMs != null)
        'defilement_ms': defilementMs,
      if (sectionsPropres.isNotEmpty) 'sections': sectionsPropres,
    };
  }

  // -----------------------------------------------------------
  // Lecture depuis le contrat
  // -----------------------------------------------------------
  // Tolerante par construction : un champ de mauvais type est
  // ignore plutot que de faire echouer tout l'ecran. Le document
  // vient du serveur, qui l'a deja valide ; si quelque chose
  // detonne, mieux vaut un champ vide qu'un studio inutilisable.
  factory ContenuAccueil.fromJson(
    Map<String, dynamic> contenu, {
    DateTime? majLe,
  }) {
    Map<String, String> chaines(Object? brut) {
      if (brut is! Map) return {};
      return {
        for (final e in brut.entries)
          if (e.value is String) e.key.toString(): e.value as String,
      };
    }

    final sections = <String, Map<String, String>>{};
    final brutSections = contenu['sections'];
    if (brutSections is Map) {
      for (final e in brutSections.entries) {
        sections[e.key.toString()] = chaines(e.value);
      }
    }

    ElementGalerie? element(Object? g, String idLocal) {
      if (g is! Map || g['image_url'] is! String) return null;
      return ElementGalerie(
        idLocal: idLocal,
        imageUrl: g['image_url'] as String,
        nom: (g['nom'] as String?) ?? '',
        code: (g['code'] as String?) ?? '',
      );
    }

    List<ElementGalerie> liste(String cle) {
      final brut = contenu[cle];
      if (brut is! List) return const [];
      return [
        for (final (i, g) in brut.indexed)
          ?element(g, 'srv-$cle-$i-${g is Map ? g['image_url'] : ''}'),
      ];
    }

    final trios = <TrioVitrine>[];
    final brutTrios = contenu['trios'];
    if (brutTrios is List) {
      for (final (i, t) in brutTrios.indexed) {
        if (t is! Map) continue;
        final e = element(t['emettrice'], 'srv-t$i-e');
        final c = element(t['cable'], 'srv-t$i-c');
        final r = element(t['receptrice'], 'srv-t$i-r');
        if (e == null || c == null || r == null) continue;
        trios.add(TrioVitrine(
          idLocal: 'srv-trio-$i',
          emettrice: e,
          cable: c,
          receptrice: r,
          lecture: (t['lecture'] as String?) ?? '',
        ));
      }
    }

    return ContenuAccueil(
      hero: chaines(contenu['hero']),
      galerie: liste('galerie'),
      bandeau: liste('bandeau'),
      collectif: liste('collectif'),
      trios: trios,
      defilementMs: contenu['defilement_ms'] is int
          ? contenu['defilement_ms'] as int
          : null,
      sections: sections,
      majLe: majLe,
    );
  }
}
