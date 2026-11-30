// =============================================================
// FICHIER : site_provider.dart
// ROLE    : Etat de l'ecran "Vitrine" (brouillon + version publiee)
// =============================================================
//
// DEUX VERSIONS DU MEME DOCUMENT
// ------------------------------
// L'ecran manipule un BROUILLON : chaque frappe le modifie, mais
// rien ne part au serveur avant "Publier". A cote, on garde
// l'empreinte de la derniere version PUBLIEE (son JSON serialise).
//
// "Modifications non publiees" = les deux empreintes different.
// Comparer les JSON plutot que suivre un drapeau "sale" a un
// avantage : taper un caractere puis l'effacer ramene l'indicateur
// a l'etat propre, ce qu'un drapeau ne saurait pas faire.
//
// POURQUOI LE BROUILLON VIT ICI ET PAS DANS LA PAGE
// -------------------------------------------------
// La galerie se modifie depuis plusieurs endroits (televersement,
// feuille "ajouter depuis un jeu", boutons monter/descendre). Les
// centraliser dans le notifier evite de faire circuler des
// callbacks dans tous les sens.
// =============================================================

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../domain/entities/site_content.dart';
import 'repositories_provider.dart';

class EtatVitrine {
  /// Le document en cours d'edition.
  final ContenuAccueil brouillon;

  /// Empreinte JSON de la derniere version publiee.
  final String empreintePubliee;

  /// True pendant un PUT : desactive le bouton Publier.
  final bool enPublication;

  /// True pendant un televersement d'image.
  final bool enTeleversement;

  const EtatVitrine({
    required this.brouillon,
    required this.empreintePubliee,
    this.enPublication = false,
    this.enTeleversement = false,
  });

  /// True si le brouillon differe de ce qui est en ligne.
  bool get modifie => _empreinte(brouillon) != empreintePubliee;

  EtatVitrine copyWith({
    ContenuAccueil? brouillon,
    String? empreintePubliee,
    bool? enPublication,
    bool? enTeleversement,
  }) {
    return EtatVitrine(
      brouillon: brouillon ?? this.brouillon,
      empreintePubliee: empreintePubliee ?? this.empreintePubliee,
      enPublication: enPublication ?? this.enPublication,
      enTeleversement: enTeleversement ?? this.enTeleversement,
    );
  }
}

// L'empreinte passe par toJson, donc ignore les espaces en trop et
// les champs vides : deux documents equivalents POUR LA VITRINE ont
// la meme empreinte.
String _empreinte(ContenuAccueil c) => jsonEncode(c.toJson());

class VitrineNotifier extends AsyncNotifier<EtatVitrine> {
  // Compteur pour les idLocal des images ajoutees dans cette session.
  int _seq = 0;

  @override
  Future<EtatVitrine> build() async {
    final res = await ref.read(siteRepositoryProvider).charger();
    return switch (res) {
      Ok(value: final c) =>
        EtatVitrine(brouillon: c, empreintePubliee: _empreinte(c)),
      // AsyncNotifier bascule en erreur : la page affiche le message
      // et un bouton Reessayer.
      Err(failure: final f) => throw Exception(f.message),
    };
  }

  /// Recharge depuis le serveur (abandonne le brouillon).
  Future<void> recharger() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(build);
  }

  // Applique une transformation au brouillon courant.
  void _maj(ContenuAccueil Function(ContenuAccueil) f) {
    final courant = state.valueOrNull;
    if (courant == null) return;
    state = AsyncData(courant.copyWith(brouillon: f(courant.brouillon)));
  }

  // -----------------------------------------------------------
  // TEXTES
  // -----------------------------------------------------------

  void majHero(String cle, String valeur) => _maj(
        (c) => c.copyWith(hero: {...c.hero, cle: valeur}),
      );

  void majSection(String section, String cle, String valeur) => _maj((c) {
        final champs = {...?c.sections[section], cle: valeur};
        return c.copyWith(sections: {...c.sections, section: champs});
      });

  // -----------------------------------------------------------
  // ZONES D'IMAGES (galerie, bandeau, collectif)
  // -----------------------------------------------------------
  // Les trois zones se manipulent de la meme facon ; seule la liste
  // visee change. Le parametre [zone] vaut galerie par defaut pour
  // garder lisibles les appels historiques.

  /// Nombre de places encore libres dans une zone.
  int placesLibres([ZoneImages zone = ZoneImages.galerie]) {
    final n = state.valueOrNull?.brouillon.images(zone).length ?? 0;
    return zone.max - n;
  }

  /// Ajoute des images en fin de zone, dans la limite des places.
  /// Renvoie le nombre d'images reellement ajoutees.
  int ajouterImages(
    List<({String url, String nom, String code})> images, [
    ZoneImages zone = ZoneImages.galerie,
  ]) {
    final aAjouter = images.take(placesLibres(zone)).toList();
    if (aAjouter.isEmpty) return 0;
    _maj((c) => c.avecImages(zone, [
          ...c.images(zone),
          for (final i in aAjouter) _element(i.url, i.nom, i.code),
        ]));
    return aAjouter.length;
  }

  // Les libelles des cartes peuvent depasser les limites du contrat :
  // on tronque plutot que de faire echouer la publication sur une
  // image qu'on vient d'ajouter.
  ElementGalerie _element(String url, String nom, String code) => ElementGalerie(
        idLocal: 'loc-${_seq++}',
        imageUrl: url,
        nom: _tronquer(nom, kNomMax),
        code: _tronquer(code, kCodeMax),
      );

  void majElement(
    String idLocal, {
    String? nom,
    String? code,
    ZoneImages zone = ZoneImages.galerie,
  }) =>
      _maj((c) => c.avecImages(zone, [
            for (final g in c.images(zone))
              g.idLocal == idLocal ? g.copyWith(nom: nom, code: code) : g,
          ]));

  void supprimerElement(String idLocal, [ZoneImages zone = ZoneImages.galerie]) =>
      _maj((c) => c.avecImages(
            zone,
            c.images(zone).where((g) => g.idLocal != idLocal).toList(),
          ));

  /// Deplace un element de [delta] positions (-1 = monter, +1 = descendre).
  void deplacerElement(
    String idLocal,
    int delta, [
    ZoneImages zone = ZoneImages.galerie,
  ]) =>
      _maj((c) => c.avecImages(zone, _deplacer(c.images(zone), (g) => g.idLocal == idLocal, delta)));

  /// Televerse une image puis l'ajoute a une zone.
  /// Renvoie null si tout s'est bien passe, sinon le message d'erreur.
  Future<String?> televerser({
    required Uint8List octets,
    required String nomFichier,
    required String typeMime,
    ZoneImages zone = ZoneImages.galerie,
  }) async {
    final courant = state.valueOrNull;
    if (courant == null) return 'Contenu non chargé';
    if (placesLibres(zone) <= 0) {
      return '${zone.libelle} : la zone est pleine (${zone.max} images).';
    }

    state = AsyncData(courant.copyWith(enTeleversement: true));
    final res = await ref.read(siteRepositoryProvider).televerserImage(
          octets: octets,
          nomFichier: nomFichier,
          typeMime: typeMime,
        );
    // On relit l'etat : l'administrateur a pu taper pendant l'envoi.
    final apres = state.valueOrNull ?? courant;
    state = AsyncData(apres.copyWith(enTeleversement: false));

    switch (res) {
      case Ok(value: final url):
        ajouterImages([(url: url, nom: '', code: '')], zone);
        return null;
      case Err(failure: final f):
        return f.message;
    }
  }

  // -----------------------------------------------------------
  // TRIOS DU HERO
  // -----------------------------------------------------------

  int get placesTrios =>
      kTriosMax - (state.valueOrNull?.brouillon.trios.length ?? 0);

  /// Ajoute des trios (deja resolus en images par l'appelant).
  /// Un trio deja present (memes trois images) n'est pas duplique.
  /// Renvoie le nombre de trios reellement ajoutes.
  int ajouterTrios(
    List<({
      ({String url, String nom, String code}) e,
      ({String url, String nom, String code}) c,
      ({String url, String nom, String code}) r,
    })> trios,
  ) {
    final courant = state.valueOrNull?.brouillon.trios ?? const [];
    String empreinte(String e, String c, String r) => '$e|$c|$r';
    final deja = {
      for (final t in courant)
        empreinte(t.emettrice.imageUrl, t.cable.imageUrl, t.receptrice.imageUrl),
    };
    final nouveaux = <TrioVitrine>[];
    for (final t in trios) {
      if (nouveaux.length >= placesTrios) break;
      final cle = empreinte(t.e.url, t.c.url, t.r.url);
      if (!deja.add(cle)) continue;
      nouveaux.add(TrioVitrine(
        idLocal: 'loc-trio-${_seq++}',
        emettrice: _element(t.e.url, t.e.nom, t.e.code),
        cable: _element(t.c.url, t.c.nom, t.c.code),
        receptrice: _element(t.r.url, t.r.nom, t.r.code),
      ));
    }
    if (nouveaux.isEmpty) return 0;
    _maj((c) => c.copyWith(trios: [...c.trios, ...nouveaux]));
    return nouveaux.length;
  }

  void majLectureTrio(String idLocal, String lecture) => _maj((c) => c.copyWith(
        trios: [
          for (final t in c.trios)
            t.idLocal == idLocal ? t.copyWith(lecture: lecture) : t,
        ],
      ));

  void supprimerTrio(String idLocal) => _maj((c) => c.copyWith(
        trios: c.trios.where((t) => t.idLocal != idLocal).toList(),
      ));

  void deplacerTrio(String idLocal, int delta) => _maj((c) => c.copyWith(
        trios: _deplacer(c.trios, (t) => t.idLocal == idLocal, delta),
      ));

  /// Cadence du defilement, bornee comme le contrat.
  void majDefilement(int ms) => _maj((c) => c.copyWith(
        defilementMs: ms.clamp(kDefilementMinMs, kDefilementMaxMs),
      ));

  // -----------------------------------------------------------
  // PUBLICATION
  // -----------------------------------------------------------

  /// Publie le brouillon. Renvoie null si succes, sinon le message.
  Future<String?> publier() async {
    final courant = state.valueOrNull;
    if (courant == null) return 'Contenu non chargé';

    state = AsyncData(courant.copyWith(enPublication: true));
    final res = await ref.read(siteRepositoryProvider).publier(courant.brouillon);
    final apres = state.valueOrNull ?? courant;

    switch (res) {
      case Ok(value: final publie):
        // On garde le brouillon tel quel (et ses idLocal, donc les
        // champs de saisie ouverts) ; seule la reference change, et
        // la date de publication est reprise du serveur.
        state = AsyncData(EtatVitrine(
          brouillon: apres.brouillon.copyWith(majLe: publie.majLe),
          empreintePubliee: _empreinte(publie),
        ));
        return null;
      case Err(failure: final f):
        state = AsyncData(apres.copyWith(enPublication: false));
        return f.message;
    }
  }
}

String _tronquer(String s, int max) => s.length <= max ? s : s.substring(0, max);

// Deplace d'un cran l'element qui satisfait [cible]. Liste inchangee
// si l'element est introuvable ou deja au bord.
List<T> _deplacer<T>(List<T> source, bool Function(T) cible, int delta) {
  final liste = [...source];
  final i = liste.indexWhere(cible);
  final j = i + delta;
  if (i < 0 || j < 0 || j >= liste.length) return source;
  liste.insert(j, liste.removeAt(i));
  return liste;
}

final vitrineProvider =
    AsyncNotifierProvider<VitrineNotifier, EtatVitrine>(VitrineNotifier.new);
