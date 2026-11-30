# =============================================================
# FICHIER : tests/test_cartes.py
# ROLE    : Cartes : pipeline d'upload, metadonnees, suppression,
#           service local des fichiers (module app/cards)
# =============================================================
#
# Une carte, c'est une ligne en base ET deux fichiers (plein
# format + vignette). Ce fichier verrouille :
#
#   - LE PIPELINE D'UPLOAD. Le MIME reel est lu dans les octets
#     (magic bytes) : le Content-Type du client est falsifiable et
#     n'est pas cru. Au-dela de MAX_UPLOAD_BYTES -> 413. Toute image
#     ressort en JPEG RGB, sans EXIF (une photo de telephone porte
#     souvent les coordonnees GPS de la maison de l'auteur), bornee a
#     IMAGE_MAX_DIMENSION, avec une vignette bornee a
#     IMAGE_THUMB_DIMENSION. On le verifie en DECODANT le fichier
#     servi, pas en croyant la reponse JSON.
#
#   - L'ORDRE DE SUPPRESSION. Base d'abord, fichiers ensuite : les
#     fichiers disparaissent bien, et une carte encore referencee par
#     un noeud ne doit pas pouvoir etre supprimee a moitie.
#
#   - LE SERVICE LOCAL /api/cards/file/{key}. La suite tourne en
#     STORAGE_BACKEND=local (voir scripts/tests.sh) : c'est donc cet
#     endpoint qui sert les images, et sa defense contre le path
#     traversal est la seule chose qui separe le reste du disque
#     d'un visiteur anonyme.
# =============================================================

import io
import uuid
from pathlib import Path

import httpx
import pytest
from PIL import Image

from app.config import settings
from app.main import app

from .conftest import creer_carte, creer_jeu, creer_noeud, image_jpeg


def _png_rgba(taille=(40, 30)) -> bytes:
    tampon = io.BytesIO()
    Image.new("RGBA", taille, (10, 200, 10, 128)).save(tampon, "PNG")
    return tampon.getvalue()


def _jpeg_avec_exif(taille=(64, 48)) -> bytes:
    """JPEG portant un EXIF identifiable (marque + logiciel)."""
    exif = Image.Exif()
    exif[0x010F] = "MarqueEspion"   # Make
    exif[0x0131] = "LogicielEspion"  # Software
    tampon = io.BytesIO()
    Image.new("RGB", taille, (1, 2, 3)).save(tampon, "JPEG", exif=exif.tobytes())
    return tampon.getvalue()


async def _televerser(client, compte, game_id, contenu: bytes, *, nom="x.jpg",
                      mime="image/jpeg", label="Lion", card_type="emettrice"):
    return await client.post(
        f"/api/games/{game_id}/cards",
        data={"label": label, "card_type": card_type},
        files={"file": (nom, contenu, mime)},
        headers=compte.headers,
    )


async def _fichier(client, cle: str) -> httpx.Response:
    return await client.get(f"/api/cards/file/{cle}")


def _decoder(octets: bytes) -> Image.Image:
    im = Image.open(io.BytesIO(octets))
    im.load()
    return im


# -------------------------------------------------------------
# Creation : chemin nominal
# -------------------------------------------------------------
async def test_creation_renvoie_carte_complete_et_fichiers_servis(client, admin, jeu):
    r = await _televerser(client, admin, jeu["id"], image_jpeg())
    assert r.status_code == 201, r.text
    carte = r.json()
    assert carte["label"] == "Lion"
    assert carte["card_type"] == "emettrice"
    assert carte["game_id"] == jeu["id"]
    assert carte["content_type"] == "image/jpeg"
    # Layout <game_id>/<uuid>.jpg : les fichiers sont ranges par jeu.
    for cle in (carte["object_key"], carte["thumb_key"]):
        dossier, fichier = cle.split("/")
        assert dossier == jeu["id"]
        assert fichier.endswith(".jpg")
        uuid.UUID(fichier[:-4])
    assert carte["object_key"] != carte["thumb_key"]
    assert carte["image_url"].endswith(f"/api/cards/file/{carte['object_key']}")
    assert carte["thumb_url"].endswith(f"/api/cards/file/{carte['thumb_key']}")

    f = await _fichier(client, carte["object_key"])
    assert f.status_code == 200
    assert f.headers["content-type"] == "image/jpeg"
    # Cle unique et contenu immuable : le cache long est sans risque.
    assert "immutable" in f.headers["cache-control"]


async def test_creation_refusee_au_joueur_403_et_a_l_anonyme_401(client, joueur, jeu):
    r = await _televerser(client, joueur, jeu["id"], image_jpeg())
    assert r.status_code == 403
    r = await client.post(f"/api/games/{jeu['id']}/cards",
                          data={"label": "L", "card_type": "cable"},
                          files={"file": ("x.jpg", image_jpeg(), "image/jpeg")})
    assert r.status_code == 401


async def test_creation_dans_un_jeu_inconnu_404(client, admin):
    r = await _televerser(client, admin, uuid.uuid4(), image_jpeg())
    assert r.status_code == 404


async def test_creation_validation_du_formulaire_422(client, admin, jeu):
    assert (await _televerser(client, admin, jeu["id"], image_jpeg(), label="")).status_code == 422
    assert (await _televerser(client, admin, jeu["id"], image_jpeg(),
                              card_type="joker")).status_code == 422
    r = await client.post(f"/api/games/{jeu['id']}/cards",
                          data={"label": "Sans fichier", "card_type": "cable"},
                          headers=admin.headers)
    assert r.status_code == 422


# -------------------------------------------------------------
# Creation : le MIME reel, pas le MIME annonce
# -------------------------------------------------------------
async def test_du_texte_deguise_en_jpeg_est_refuse_400(client, admin, jeu):
    r = await _televerser(client, admin, jeu["id"], b"<?php system($_GET['c']); ?>" * 20,
                          nom="photo.jpg", mime="image/jpeg")
    assert r.status_code == 400
    # Rien n'a ete cree.
    assert (await client.get(f"/api/games/{jeu['id']}/cards")).json() == []


async def test_un_vrai_png_annonce_comme_texte_est_accepte(client, admin, jeu):
    # Le Content-Type client est ignore dans les deux sens : un vrai
    # PNG mal etiquete passe, et ressort en JPEG RGB (alpha aplati).
    r = await _televerser(client, admin, jeu["id"], _png_rgba(), nom="a.txt", mime="text/plain")
    assert r.status_code == 201, r.text
    im = _decoder((await _fichier(client, r.json()["object_key"])).content)
    assert im.format == "JPEG"
    assert im.mode == "RGB"
    assert im.size == (40, 30)


async def test_un_format_image_non_autorise_est_refuse_400(client, admin, jeu):
    tampon = io.BytesIO()
    Image.new("RGB", (10, 10)).save(tampon, "GIF")
    r = await _televerser(client, admin, jeu["id"], tampon.getvalue(),
                          nom="a.gif", mime="image/gif")
    assert r.status_code == 400


async def test_au_dela_de_max_upload_bytes_413(client, admin, jeu, monkeypatch):
    contenu = image_jpeg(taille=(200, 200))
    monkeypatch.setattr(settings, "MAX_UPLOAD_BYTES", len(contenu) - 1)
    r = await _televerser(client, admin, jeu["id"], contenu)
    assert r.status_code == 413
    # Pile a la limite : accepte.
    monkeypatch.setattr(settings, "MAX_UPLOAD_BYTES", len(contenu))
    r = await _televerser(client, admin, jeu["id"], contenu)
    assert r.status_code == 201, r.text


# -------------------------------------------------------------
# Creation : normalisation de l'image
# -------------------------------------------------------------
async def test_grande_image_redimensionnee_et_vignette_produite(client, admin, jeu):
    r = await _televerser(client, admin, jeu["id"], image_jpeg(taille=(3000, 1500)))
    assert r.status_code == 201, r.text
    carte = r.json()

    plein = _decoder((await _fichier(client, carte["object_key"])).content)
    # Le plus grand cote est ramene a la borne, proportions gardees.
    assert plein.size == (settings.IMAGE_MAX_DIMENSION, settings.IMAGE_MAX_DIMENSION // 2)

    vignette = _decoder((await _fichier(client, carte["thumb_key"])).content)
    assert vignette.format == "JPEG"
    assert vignette.size == (settings.IMAGE_THUMB_DIMENSION, settings.IMAGE_THUMB_DIMENSION // 2)


async def test_petite_image_non_agrandie(client, admin, jeu):
    r = await _televerser(client, admin, jeu["id"], image_jpeg(taille=(64, 80)))
    carte = r.json()
    assert _decoder((await _fichier(client, carte["object_key"])).content).size == (64, 80)
    assert _decoder((await _fichier(client, carte["thumb_key"])).content).size == (64, 80)


async def test_exif_retire_du_fichier_stocke(client, admin, jeu):
    source = _jpeg_avec_exif()
    # Sanity : l'EXIF est bien present a l'entree.
    assert _decoder(source).getexif().get(0x010F) == "MarqueEspion"

    r = await _televerser(client, admin, jeu["id"], source)
    assert r.status_code == 201, r.text
    for cle in (r.json()["object_key"], r.json()["thumb_key"]):
        octets = (await _fichier(client, cle)).content
        assert len(_decoder(octets).getexif()) == 0
        assert b"MarqueEspion" not in octets
        assert b"LogicielEspion" not in octets


# -------------------------------------------------------------
# Liste
# -------------------------------------------------------------
async def test_liste_dans_l_ordre_de_creation_et_cloisonnee_par_jeu(client, admin, joueur, jeu):
    autre = await creer_jeu(client, admin, "Autre")
    a = await creer_carte(client, admin, jeu["id"], "Zebre")
    b = await creer_carte(client, admin, jeu["id"], "Aigle")
    await creer_carte(client, admin, autre["id"], "Intrus")

    r = await client.get(f"/api/games/{jeu['id']}/cards", headers=joueur.headers)
    assert r.status_code == 200
    assert [c["id"] for c in r.json()] == [a["id"], b["id"]]


async def test_liste_d_un_jeu_inconnu_404(client, admin):
    r = await client.get(f"/api/games/{uuid.uuid4()}/cards", headers=admin.headers)
    assert r.status_code == 404


async def test_cartes_d_un_brouillon_invisibles_pour_un_anonyme(client, admin, jeu):
    await creer_carte(client, admin, jeu["id"], "Secret")
    await client.patch(f"/api/games/{jeu['id']}", json={"is_active": False},
                       headers=admin.headers)
    r = await client.get(f"/api/games/{jeu['id']}/cards")
    assert r.status_code in (401, 404)


# -------------------------------------------------------------
# Modification des metadonnees
# -------------------------------------------------------------
async def test_patch_label_et_type_sans_toucher_a_l_image(client, admin, jeu):
    carte = await creer_carte(client, admin, jeu["id"], "Lion")
    r = await client.patch(f"/api/cards/{carte['id']}", json={"label": "Lionne"},
                           headers=admin.headers)
    assert r.status_code == 200, r.text
    assert r.json()["label"] == "Lionne"
    assert r.json()["card_type"] == "emettrice"
    assert r.json()["object_key"] == carte["object_key"]

    r = await client.patch(f"/api/cards/{carte['id']}", json={"card_type": "cable"},
                           headers=admin.headers)
    assert r.json()["card_type"] == "cable"
    assert r.json()["label"] == "Lionne"


async def test_patch_refus(client, admin, joueur, jeu):
    carte = await creer_carte(client, admin, jeu["id"], "Lion")
    url = f"/api/cards/{carte['id']}"
    assert (await client.patch(url, json={"label": "X"}, headers=joueur.headers)).status_code == 403
    assert (await client.patch(url, json={"label": "X"})).status_code == 401
    assert (await client.patch(url, json={"label": ""}, headers=admin.headers)).status_code == 422
    assert (await client.patch(url, json={"card_type": "joker"},
                               headers=admin.headers)).status_code == 422
    assert (await client.patch(f"/api/cards/{uuid.uuid4()}", json={"label": "X"},
                               headers=admin.headers)).status_code == 404


# -------------------------------------------------------------
# Suppression
# -------------------------------------------------------------
async def test_suppression_retire_la_ligne_et_les_deux_fichiers(client, admin, jeu):
    carte = await creer_carte(client, admin, jeu["id"], "Lion")
    assert (await _fichier(client, carte["thumb_key"])).status_code == 200

    r = await client.delete(f"/api/cards/{carte['id']}", headers=admin.headers)
    assert r.status_code == 204
    assert (await client.get(f"/api/games/{jeu['id']}/cards")).json() == []
    assert (await _fichier(client, carte["object_key"])).status_code == 404
    assert (await _fichier(client, carte["thumb_key"])).status_code == 404

    r = await client.delete(f"/api/cards/{carte['id']}", headers=admin.headers)
    assert r.status_code == 404


async def test_suppression_refusee_au_joueur(client, admin, joueur, jeu):
    carte = await creer_carte(client, admin, jeu["id"], "Lion")
    assert (await client.delete(f"/api/cards/{carte['id']}",
                                headers=joueur.headers)).status_code == 403
    assert (await client.delete(f"/api/cards/{carte['id']}")).status_code == 401
    assert (await _fichier(client, carte["object_key"])).status_code == 200


async def test_suppression_d_une_carte_utilisee_par_un_noeud_409(admin, jeu, cartes):
    # Client local qui transforme l'exception en 500, comme le ferait
    # uvicorn, au lieu de la relancer dans le test.
    transport = httpx.ASGITransport(app=app, raise_app_exceptions=False)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as c:
        await creer_noeud(c, admin, jeu["id"], emettrice_id=cartes["A"]["id"],
                          cable_id=cartes["B"]["id"], receptrice_id=cartes["C"]["id"])
        r = await c.delete(f"/api/cards/{cartes['B']['id']}", headers=admin.headers)
        assert r.status_code == 409
        # Base d'abord : le refus en base doit laisser le fichier intact.
        assert (await _fichier(c, cartes["B"]["object_key"])).status_code == 200


# -------------------------------------------------------------
# Service local des fichiers
# -------------------------------------------------------------
async def test_fichier_inconnu_404(client):
    assert (await _fichier(client, f"{uuid.uuid4()}/{uuid.uuid4()}.jpg")).status_code == 404


async def test_path_traversal_hors_du_stockage_404(client):
    # Encode : httpx normaliserait des ".." en clair avant l'envoi.
    # Starlette les decode, la route recoit bien "../../etc/passwd".
    for cle in ("%2e%2e/%2e%2e/%2e%2e/etc/passwd", "..%2f..%2f..%2fetc%2fpasswd",
                "%2fetc%2fpasswd"):
        r = await _fichier(client, cle)
        assert r.status_code == 404, cle
        assert b"root:" not in r.content


async def test_path_traversal_vers_un_dossier_voisin_au_prefixe_commun(client):
    racine = Path(settings.LOCAL_STORAGE_DIR).resolve()
    voisin = racine.parent / f"{racine.name}_voisin"
    voisin.mkdir(parents=True, exist_ok=True)
    (voisin / "secret.txt").write_text("donnee-hors-stockage")
    try:
        r = await _fichier(client, f"%2e%2e/{voisin.name}/secret.txt")
        assert r.status_code == 404
    finally:
        (voisin / "secret.txt").unlink()
        voisin.rmdir()
