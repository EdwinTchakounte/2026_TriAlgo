# =============================================================
# FICHIER : tests/test_site.py
# ROLE    : Le CMS de la vitrine (module app/site)
# =============================================================
#
# Le parcours complet « le studio publie, la vitrine lit » n'avait
# jamais ete exerce contre une vraie base. Ces tests le font, et
# fixent les refus qui protegent la page publique : cle inconnue,
# URL non http(s), trio a deux images identiques, cadence hors
# bornes.
# =============================================================

from .conftest import image_jpeg

PUBLIC = "/api/public/site/accueil"
ADMIN = "/api/admin/site/accueil"


def _image(n: int) -> dict:
    return {"image_url": f"https://api.mixalgo.com/files/c/{n}.jpg", "nom": f"Carte {n}"}


def _trio(a: int, b: int, c: int, **extra) -> dict:
    return {"emettrice": _image(a), "cable": _image(b), "receptrice": _image(c), **extra}


async def test_rien_de_publie_renvoie_un_document_vide_jamais_404(client):
    r = await client.get(PUBLIC)
    assert r.status_code == 200
    assert r.json() == {"contenu": {}, "maj_le": None}
    assert "max-age=60" in r.headers["cache-control"]


async def test_publication_complete_puis_lecture_publique(client, admin):
    contenu = {
        "hero": {"titre": "Deux cartes fusionnent."},
        "trios": [_trio(1, 2, 3, lecture="Une phrase."), _trio(4, 5, 6)],
        "defilement_ms": 1500,
        "galerie": [_image(7)],
        "bandeau": [_image(8), _image(9)],
        "collectif": [_image(1), _image(2), _image(3)],
        "sections": {"regle": {"titre": "La règle"}},
    }
    r = await client.put(ADMIN, json={"contenu": contenu}, headers=admin.headers)
    assert r.status_code == 200, r.text
    assert r.json()["maj_le"] is not None

    publie = (await client.get(PUBLIC)).json()["contenu"]
    assert publie["trios"][0]["lecture"] == "Une phrase."
    assert publie["defilement_ms"] == 1500
    assert len(publie["collectif"]) == 3
    # Un champ facultatif absent n'est pas stocke a null.
    assert "lecture" not in publie["trios"][1]


async def test_put_remplace_le_document_entier(client, admin):
    await client.put(ADMIN, json={"contenu": {"galerie": [_image(1)]}}, headers=admin.headers)
    await client.put(ADMIN, json={"contenu": {"hero": {"titre": "Autre"}}}, headers=admin.headers)
    publie = (await client.get(PUBLIC)).json()["contenu"]
    assert "galerie" not in publie
    assert publie["hero"]["titre"] == "Autre"


async def test_listes_vides_ramenees_a_absentes(client, admin):
    r = await client.put(ADMIN, json={"contenu": {"trios": [], "bandeau": [], "galerie": []}},
                         headers=admin.headers)
    assert r.status_code == 200
    assert r.json()["contenu"] == {}


async def test_refus_qui_protegent_la_page_publique(client, admin):
    refus = {
        "cle inconnue": {"titre_acent": "faute de frappe"},
        "url javascript": {"galerie": [{"image_url": "javascript:alert(1)"}]},
        "url relative": {"galerie": [{"image_url": "/assets/a.jpg"}]},
        "trio a deux images identiques": {"trios": [_trio(1, 1, 2)]},
        "cadence trop rapide": {"defilement_ms": 100},
        "cadence trop lente": {"defilement_ms": 60000},
        "collectif de 4 cartes": {"collectif": [_image(i) for i in range(4)]},
        "titre trop long": {"hero": {"titre": "x" * 121}},
        "cle inconnue dans un trio": {"trios": [_trio(1, 2, 3, couleur="rouge")]},
    }
    for cas, contenu in refus.items():
        r = await client.put(ADMIN, json={"contenu": contenu}, headers=admin.headers)
        assert r.status_code == 422, f"{cas} : {r.status_code} {r.text}"
    # Aucun refus n'a laisse de trace publiee.
    assert (await client.get(PUBLIC)).json()["contenu"] == {}


async def test_edition_reservee_aux_admins(client, joueur):
    assert (await client.get(ADMIN)).status_code == 401
    assert (await client.get(ADMIN, headers=joueur.headers)).status_code == 403
    r = await client.put(ADMIN, json={"contenu": {}}, headers=joueur.headers)
    assert r.status_code == 403


async def test_lecture_admin_sans_cache(client, admin):
    r = await client.get(ADMIN, headers=admin.headers)
    assert r.status_code == 200
    assert "max-age" not in r.headers.get("cache-control", "")


async def test_televersement_d_image(client, admin):
    r = await client.post("/api/admin/site/images",
                          files={"file": ("vitrine.jpg", image_jpeg(), "image/jpeg")},
                          headers=admin.headers)
    assert r.status_code == 201, r.text
    corps = r.json()
    assert corps["object_key"].startswith("site/")
    assert corps["url"]


async def test_televersement_refuse_un_faux_fichier_image(client, admin):
    # Le Content-Type annonce une image, les octets n'en sont pas une :
    # le serveur juge sur les octets (magic bytes).
    r = await client.post("/api/admin/site/images",
                          files={"file": ("faux.jpg", b"<html>pas une image</html>", "image/jpeg")},
                          headers=admin.headers)
    assert r.status_code == 400


async def test_televersement_reserve_aux_admins(client, joueur):
    r = await client.post("/api/admin/site/images",
                          files={"file": ("a.jpg", image_jpeg(), "image/jpeg")},
                          headers=joueur.headers)
    assert r.status_code == 403
