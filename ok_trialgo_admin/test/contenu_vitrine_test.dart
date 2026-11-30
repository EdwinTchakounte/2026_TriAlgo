// =============================================================
// FICHIER : test/contenu_vitrine_test.dart
// ROLE    : Verrouiller le contrat JSON du document de la vitrine
// =============================================================
//
// Le backend refuse toute cle inconnue (extra="forbid") : une faute
// dans toJson() ferait echouer chaque publication en 422. Ces tests
// fixent la forme exacte envoyee, et la relecture d'un document
// publie (y compris un document ANTERIEUR aux trios).
// =============================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:trialgo_admin/domain/entities/site_content.dart';

ElementGalerie _im(String id, String code) => ElementGalerie(
      idLocal: id,
      imageUrl: 'https://api.mixalgo.com/files/$code.jpg',
      nom: code,
      code: code,
    );

void main() {
  group('ContenuAccueil.toJson', () {
    test('un document vide ne contient aucune cle', () {
      expect(const ContenuAccueil().toJson(), isEmpty);
    });

    test('chaque zone part sous sa propre cle', () {
      final c = ContenuAccueil(
        galerie: [_im('1', 'A')],
        bandeau: [_im('2', 'B')],
        collectif: [_im('3', 'C')],
        trios: [
          TrioVitrine(
            idLocal: 't',
            emettrice: _im('4', 'E'),
            cable: _im('5', 'K'),
            receptrice: _im('6', 'R'),
            lecture: '  une phrase  ',
          ),
        ],
        defilementMs: 1500,
      );
      final j = c.toJson();
      expect(j.keys.toSet(),
          {'galerie', 'bandeau', 'collectif', 'trios', 'defilement_ms'});
      final trio = (j['trios'] as List).single as Map;
      expect(trio.keys.toSet(), {'emettrice', 'cable', 'receptrice', 'lecture'});
      expect(trio['lecture'], 'une phrase');
      expect(j['defilement_ms'], 1500);
    });

    test('la cadence n\'est pas envoyee sans trio', () {
      final j = const ContenuAccueil(defilementMs: 2000).toJson();
      expect(j.containsKey('defilement_ms'), isFalse);
    });

    test('une phrase vide n\'est pas envoyee', () {
      final t = TrioVitrine(
        idLocal: 't',
        emettrice: _im('1', 'E'),
        cable: _im('2', 'K'),
        receptrice: _im('3', 'R'),
      );
      expect(t.toJson().containsKey('lecture'), isFalse);
    });
  });

  group('ContenuAccueil.fromJson', () {
    test('aller-retour sans perte', () {
      final source = {
        'galerie': [
          {'image_url': 'https://x/a.jpg', 'nom': 'A'},
        ],
        'bandeau': [
          {'image_url': 'https://x/b.jpg'},
        ],
        'trios': [
          {
            'emettrice': {'image_url': 'https://x/e.jpg', 'nom': 'E'},
            'cable': {'image_url': 'https://x/c.jpg', 'nom': 'C'},
            'receptrice': {'image_url': 'https://x/r.jpg', 'nom': 'R'},
          },
        ],
        'defilement_ms': 1000,
      };
      final c = ContenuAccueil.fromJson(source);
      expect(c.trios.single.equation, 'E + C = R');
      expect(c.toJson(), source);
    });

    test('un document publie avant les trios se relit tel quel', () {
      final c = ContenuAccueil.fromJson({
        'galerie': [
          {'image_url': 'https://x/a.jpg'},
        ],
      });
      expect(c.trios, isEmpty);
      expect(c.bandeau, isEmpty);
      expect(c.galerie, hasLength(1));
    });

    test('un trio incomplet est ignore plutot que de tout casser', () {
      final c = ContenuAccueil.fromJson({
        'trios': [
          {
            'emettrice': {'image_url': 'https://x/e.jpg'},
            'cable': {'image_url': 'https://x/c.jpg'},
          },
        ],
      });
      expect(c.trios, isEmpty);
    });
  });
}
