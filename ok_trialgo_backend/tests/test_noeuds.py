# =============================================================
# FICHIER : tests/test_noeuds.py
# ROLE    : Le graphe des fusions (module app/nodes)
# =============================================================
#
# Un noeud est l'unite atomique du jeu : E + C = R. Toute la
# combinatoire D1..D5 de l'app joueur se calcule a partir de ces
# lignes ; une ligne incoherente en base donne des questions
# fausses chez TOUS les joueurs, sans aucune erreur visible.
#
# Ces tests verrouillent donc les invariants que l'API doit tenir
# a l'ecriture :
#   - le XOR racine / enfant : une racine porte son emettrice, un
#     enfant l'herite de son parent (N2.E = N1.R), jamais les deux ;
#   - depth = parent.depth + 1, et le plafond D5 ;
#   - trois cartes DISTINCTES, y compris contre l'emettrice heritee
#     (regle |T| = 3, defaut deja rencontre une fois, cf. CLAUDE.md) ;
#   - l'etancheite entre jeux (cartes et parent du meme jeu) ;
#   - la suppression en cascade des descendants.
#
# Et les droits : ecrire est reserve a l'admin, lire la liste est
# ouvert a tout compte connecte. Ce second point est VOULU
# (CLAUDE.md §4 : le gameplay est calcule cote client) ; le test le
# fige pour qu'un « durcissement » isole ne casse pas l'app joueur
# sans que personne ne s'en apercoive.
# =============================================================

from uuid import uuid4

from sqlalchemy import select

from app.nodes.models import GameNode

from .conftest import creer_carte, creer_jeu, creer_noeud


def _url(game_id) -> str:
    return f"/api/games/{game_id}/nodes"


# -------------------------------------------------------------
# Creation : le chemin nominal
# -------------------------------------------------------------
async def test_chaine_racine_puis_enfant(client, chaine, cartes):
    n1, n2 = chaine["N1"], chaine["N2"]
    # La racine porte son emettrice, n'a pas de parent, vaut D1.
    assert n1["emettrice_id"] == cartes["A"]["id"]
    assert n1["parent_node_id"] is None
    assert n1["depth"] == 1
    # L'enfant n'a PAS d'emettrice en base : elle se deduit du parent.
    assert n2["emettrice_id"] is None
    assert n2["parent_node_id"] == n1["id"]
    assert n2["depth"] == 2
    # node_index : numerotation dense attribuee par le serveur.
    assert (n1["node_index"], n2["node_index"]) == (1, 2)


async def test_next_index_suit_le_maximum(client, admin, jeu, chaine):
    r = await client.get(f"{_url(jeu['id'])}/next-index", headers=admin.headers)
    assert r.status_code == 200
    assert r.json() == {"next_index": 3}


async def test_next_index_d_un_jeu_vide_vaut_1(client, admin, jeu):
    r = await client.get(f"{_url(jeu['id'])}/next-index", headers=admin.headers)
    assert r.json() == {"next_index": 1}


async def test_node_index_ne_reutilise_pas_un_trou(client, admin, jeu, cartes):
    # Supprimer un noeud du milieu laisse un trou : le suivant prend
    # MAX + 1, il ne recycle pas le numero libere. Le mode collectif
    # annonce des trios par numero (« T17 ») : un numero ne doit pas
    # changer de sens tant que le maximum existe.
    gid = jeu["id"]
    c = cartes
    n1 = await creer_noeud(client, admin, gid, emettrice_id=c["A"]["id"],
                           cable_id=c["B"]["id"], receptrice_id=c["C"]["id"])
    await creer_noeud(client, admin, gid, emettrice_id=c["B"]["id"],
                      cable_id=c["C"]["id"], receptrice_id=c["D"]["id"])
    await client.delete(f"/api/nodes/{n1['id']}", headers=admin.headers)
    n3 = await creer_noeud(client, admin, gid, emettrice_id=c["C"]["id"],
                           cable_id=c["D"]["id"], receptrice_id=c["E"]["id"])
    assert n3["node_index"] == 3


# -------------------------------------------------------------
# Le XOR racine / enfant
# -------------------------------------------------------------
async def test_racine_sans_emettrice_refusee_422(client, admin, jeu, cartes):
    r = await client.post(_url(jeu["id"]), headers=admin.headers, json={
        "cable_id": cartes["B"]["id"], "receptrice_id": cartes["C"]["id"], "depth": 1})
    assert r.status_code == 422
    assert "emettrice_id obligatoire" in r.text


async def test_racine_hors_d1_refusee_400(client, admin, jeu, cartes):
    # Une racine est toujours en D1 : posee en D3, elle n'aurait rien
    # au-dessus d'elle et ses enfants seraient comptes en D4/D5.
    for depth in (2, 3, 5):
        r = await client.post(_url(jeu["id"]), headers=admin.headers, json={
            "emettrice_id": cartes["A"]["id"], "cable_id": cartes["B"]["id"],
            "receptrice_id": cartes["C"]["id"], "depth": depth})
        assert r.status_code == 400, depth
        assert "depth doit valoir 1" in r.json()["detail"]


async def test_enfant_avec_emettrice_explicite_refuse_422(client, admin, jeu, cartes, chaine):
    # Les deux a la fois violerait le CHECK
    # (emettrice_id IS NULL) = (parent_node_id IS NOT NULL) : le
    # schema Pydantic le refuse avant d'atteindre la base, avec un
    # message lisible plutot qu'une erreur SQL.
    r = await client.post(_url(jeu["id"]), headers=admin.headers, json={
        "parent_node_id": chaine["N2"]["id"], "emettrice_id": cartes["E"]["id"],
        "cable_id": cartes["A"]["id"], "receptrice_id": cartes["B"]["id"], "depth": 3})
    assert r.status_code == 422
    assert "doit etre null" in r.text


async def test_xor_tenu_en_base_pour_chaque_noeud(client, session, chaine):
    noeuds = list(await session.scalars(select(GameNode)))
    assert len(noeuds) == 2
    for n in noeuds:
        assert (n.emettrice_id is None) == (n.parent_node_id is not None)


# -------------------------------------------------------------
# Profondeur
# -------------------------------------------------------------
async def test_enfant_profondeur_incoherente_400(client, admin, jeu, cartes, chaine):
    r = await client.post(_url(jeu["id"]), headers=admin.headers, json={
        "parent_node_id": chaine["N1"]["id"],
        "cable_id": cartes["A"]["id"], "receptrice_id": cartes["D"]["id"], "depth": 3})
    assert r.status_code == 400
    assert "depth doit valoir 2" in r.json()["detail"]


async def test_profondeur_hors_bornes_422(client, admin, jeu, cartes):
    for depth in (0, 6):
        r = await client.post(_url(jeu["id"]), headers=admin.headers, json={
            "emettrice_id": cartes["A"]["id"], "cable_id": cartes["B"]["id"],
            "receptrice_id": cartes["C"]["id"], "depth": depth})
        assert r.status_code == 422, depth


async def test_chaine_jusqu_a_d5_et_pas_au_dela(client, admin, jeu):
    # Une chaine complete D1..D5, puis un D6 refuse : le jeu s'arrete
    # a cinq distances (CLAUDE.md §1).
    gid = jeu["id"]
    # E1 + 5 cables + 5 receptrices = 2k + 1 = 11 cartes.
    k = [await creer_carte(client, admin, gid, f"K{i}", couleur=(20 * i, 10, 200 - 15 * i))
         for i in range(11)]
    parent = await creer_noeud(client, admin, gid, emettrice_id=k[0]["id"],
                               cable_id=k[1]["id"], receptrice_id=k[2]["id"])
    for depth in range(2, 6):
        parent = await creer_noeud(client, admin, gid, parent_node_id=parent["id"],
                                   depth=depth, cable_id=k[2 * depth - 1]["id"],
                                   receptrice_id=k[2 * depth]["id"])
    assert parent["depth"] == 5
    r = await client.post(_url(gid), headers=admin.headers, json={
        "parent_node_id": parent["id"], "cable_id": k[0]["id"],
        "receptrice_id": k[1]["id"], "depth": 6})
    assert r.status_code == 422


# -------------------------------------------------------------
# Trois cartes distinctes (|T| = 3)
# -------------------------------------------------------------
async def test_racine_avec_deux_cartes_identiques_400(client, admin, jeu, cartes):
    a, b = cartes["A"]["id"], cartes["B"]["id"]
    doublons = [
        {"emettrice_id": a, "cable_id": a, "receptrice_id": b},
        {"emettrice_id": a, "cable_id": b, "receptrice_id": a},
        {"emettrice_id": a, "cable_id": b, "receptrice_id": b},
    ]
    for corps in doublons:
        r = await client.post(_url(jeu["id"]), headers=admin.headers, json={**corps, "depth": 1})
        assert r.status_code == 400, corps
        # Le message parle bien de cartes differentes, pas d'une carte
        # « introuvable » (ancien faux diagnostic, cf. routes.py).
        assert "trois cartes differentes" in r.json()["detail"]


async def test_enfant_reutilisant_l_emettrice_heritee_400(client, admin, jeu, cartes, chaine):
    # L'emettrice de N3 serait E (receptrice de N2) : la reprendre en
    # cable ou en receptrice donnerait un trio de deux images.
    n2 = chaine["N2"]
    for corps in ({"cable_id": cartes["E"]["id"], "receptrice_id": cartes["A"]["id"]},
                  {"cable_id": cartes["A"]["id"], "receptrice_id": cartes["E"]["id"]}):
        r = await client.post(_url(jeu["id"]), headers=admin.headers,
                              json={**corps, "parent_node_id": n2["id"], "depth": 3})
        assert r.status_code == 400, corps
        assert "herite du parent" in r.json()["detail"]


async def test_enfant_peut_reutiliser_une_carte_d_un_ancetre(client, admin, jeu, cartes, chaine):
    # Une carte est neutre : rien n'interdit qu'un cable deja vu plus
    # haut dans la chaine resserve. Seul le trio du noeud lui-meme
    # doit etre fait de trois cartes distinctes.
    n3 = await creer_noeud(client, admin, jeu["id"], parent_node_id=chaine["N2"]["id"],
                           depth=3, cable_id=cartes["B"]["id"],
                           receptrice_id=cartes["A"]["id"])
    assert n3["depth"] == 3


# -------------------------------------------------------------
# Etancheite entre jeux
# -------------------------------------------------------------
async def test_carte_d_un_autre_jeu_refusee_400(client, admin, jeu, cartes):
    autre = await creer_jeu(client, admin, "Autre jeu")
    etrangere = await creer_carte(client, admin, autre["id"], "Etrangere")
    for place in ("emettrice_id", "cable_id", "receptrice_id"):
        corps = {"emettrice_id": cartes["A"]["id"], "cable_id": cartes["B"]["id"],
                 "receptrice_id": cartes["C"]["id"], "depth": 1, place: etrangere["id"]}
        r = await client.post(_url(jeu["id"]), headers=admin.headers, json=corps)
        assert r.status_code == 400, place
        assert "hors-jeu" in r.json()["detail"]


async def test_carte_inexistante_refusee_400(client, admin, jeu, cartes):
    r = await client.post(_url(jeu["id"]), headers=admin.headers, json={
        "emettrice_id": str(uuid4()), "cable_id": cartes["B"]["id"],
        "receptrice_id": cartes["C"]["id"], "depth": 1})
    assert r.status_code == 400


async def test_parent_d_un_autre_jeu_refuse_400(client, admin, jeu, cartes):
    autre = await creer_jeu(client, admin, "Autre jeu")
    x = [await creer_carte(client, admin, autre["id"], f"X{i}", couleur=(i * 60, 90, 90))
         for i in range(3)]
    parent_etranger = await creer_noeud(client, admin, autre["id"], emettrice_id=x[0]["id"],
                                        cable_id=x[1]["id"], receptrice_id=x[2]["id"])
    r = await client.post(_url(jeu["id"]), headers=admin.headers, json={
        "parent_node_id": parent_etranger["id"], "cable_id": cartes["A"]["id"],
        "receptrice_id": cartes["B"]["id"], "depth": 2})
    assert r.status_code == 400
    assert "Parent introuvable ou hors-jeu" in r.json()["detail"]


async def test_parent_inexistant_400(client, admin, jeu, cartes):
    r = await client.post(_url(jeu["id"]), headers=admin.headers, json={
        "parent_node_id": str(uuid4()), "cable_id": cartes["A"]["id"],
        "receptrice_id": cartes["B"]["id"], "depth": 2})
    assert r.status_code == 400


async def test_jeu_inexistant_404(client, admin, cartes):
    r = await client.post(_url(uuid4()), headers=admin.headers, json={
        "emettrice_id": cartes["A"]["id"], "cable_id": cartes["B"]["id"],
        "receptrice_id": cartes["C"]["id"], "depth": 1})
    assert r.status_code == 404


# -------------------------------------------------------------
# Lecture
# -------------------------------------------------------------
async def test_liste_ouverte_au_joueur_connecte_triee_par_index(client, joueur, jeu, chaine):
    # Voulu (CLAUDE.md §4) : l'app joueur fabrique ses questions a
    # partir de ce graphe. Ne pas passer cette route en admin-only
    # sans repenser le gameplay.
    r = await client.get(_url(jeu["id"]), headers=joueur.headers)
    assert r.status_code == 200
    assert [n["id"] for n in r.json()] == [chaine["N1"]["id"], chaine["N2"]["id"]]


async def test_liste_refusee_aux_anonymes_401(client, jeu, chaine):
    r = await client.get(_url(jeu["id"]))
    assert r.status_code == 401


async def test_liste_jeu_inexistant_404(client, joueur):
    r = await client.get(_url(uuid4()), headers=joueur.headers)
    assert r.status_code == 404


async def test_liste_ne_melange_pas_les_jeux(client, admin, jeu, chaine):
    autre = await creer_jeu(client, admin, "Autre jeu")
    r = await client.get(_url(autre["id"]), headers=admin.headers)
    assert r.json() == []


# -------------------------------------------------------------
# Droits d'ecriture
# -------------------------------------------------------------
async def test_ecritures_reservees_a_l_admin(client, joueur, jeu, cartes, chaine):
    gid = jeu["id"]
    corps = {"emettrice_id": cartes["A"]["id"], "cable_id": cartes["C"]["id"],
             "receptrice_id": cartes["E"]["id"], "depth": 1}
    appels = [
        ("post", _url(gid), corps),
        ("get", f"{_url(gid)}/next-index", None),
        ("delete", f"/api/nodes/{chaine['N1']['id']}", None),
        ("post", f"{_url(gid)}/analyze",
         {"card_ids": [cartes["A"]["id"], cartes["B"]["id"], cartes["C"]["id"]]}),
    ]
    for methode, url, json in appels:
        kwargs = {"json": json} if json is not None else {}
        r = await client.request(methode.upper(), url, **kwargs)
        assert r.status_code == 401, (methode, url)
        r = await client.request(methode.upper(), url, headers=joueur.headers, **kwargs)
        assert r.status_code == 403, (methode, url)


# -------------------------------------------------------------
# Suppression
# -------------------------------------------------------------
async def test_suppression_emporte_les_descendants(client, admin, session, jeu, cartes, chaine):
    # N3 sous N2 sous N1 : supprimer N1 doit tout emporter (FK ON
    # DELETE CASCADE). Un enfant orphelin violerait le XOR : il n'a
    # pas d'emettrice propre et n'aurait plus de parent ou la lire.
    await creer_noeud(client, admin, jeu["id"], parent_node_id=chaine["N2"]["id"], depth=3,
                      cable_id=cartes["A"]["id"], receptrice_id=cartes["B"]["id"])
    r = await client.delete(f"/api/nodes/{chaine['N1']['id']}", headers=admin.headers)
    assert r.status_code == 204
    assert list(await session.scalars(select(GameNode))) == []


async def test_suppression_d_un_enfant_epargne_le_parent(client, admin, jeu, chaine):
    r = await client.delete(f"/api/nodes/{chaine['N2']['id']}", headers=admin.headers)
    assert r.status_code == 204
    restants = (await client.get(_url(jeu["id"]), headers=admin.headers)).json()
    assert [n["id"] for n in restants] == [chaine["N1"]["id"]]


async def test_suppression_noeud_inexistant_404(client, admin):
    r = await client.delete(f"/api/nodes/{uuid4()}", headers=admin.headers)
    assert r.status_code == 404


# -------------------------------------------------------------
# Analyse d'un trio (outil du studio)
# -------------------------------------------------------------
async def _analyser(client, admin, gid, *ids):
    r = await client.post(f"{_url(gid)}/analyze", headers=admin.headers,
                          json={"card_ids": list(ids)})
    assert r.status_code == 200, r.text
    return r.json()


async def test_analyse_fusion_directe_racine(client, admin, jeu, cartes, chaine):
    c = cartes
    # L'ordre de selection n'importe pas.
    res = await _analyser(client, admin, jeu["id"], c["C"]["id"], c["A"]["id"], c["B"]["id"])
    assert res["kind"] == "direct_link"
    assert res["involved_node_ids"] == [chaine["N1"]["id"]]
    assert res["detail"] == "A + B = C"


async def test_analyse_fusion_directe_enfant_avec_emettrice_heritee(client, admin, jeu,
                                                                    cartes, chaine):
    # {C, D, E} est le trio natif de N2, dont l'emettrice C n'est
    # stockee nulle part sur N2 : l'analyse doit la deduire du parent.
    c = cartes
    res = await _analyser(client, admin, jeu["id"], c["C"]["id"], c["D"]["id"], c["E"]["id"])
    assert res["kind"] == "direct_link"
    assert res["involved_node_ids"] == [chaine["N2"]["id"]]
    assert res["detail"] == "(deduit) + D = E"


async def test_analyse_chainage(client, admin, jeu, cartes, chaine):
    c = cartes
    res = await _analyser(client, admin, jeu["id"], c["A"]["id"], c["B"]["id"], c["E"]["id"])
    assert res["kind"] == "chained_link"
    assert res["involved_node_ids"] == [chaine["N1"]["id"], chaine["N2"]["id"]]


async def test_analyse_chainage_sans_receptrice_finale_sans_lien(client, admin, jeu, cartes,
                                                                 chaine):
    # {A, B, D} : deux cartes du parent et le cable de l'enfant. Toutes
    # sont dans la chaine, mais pas E, la receptrice finale : ce trio
    # ne mene a rien (regle R_k du CORE).
    c = cartes
    res = await _analyser(client, admin, jeu["id"], c["A"]["id"], c["B"]["id"], c["D"]["id"])
    assert res["kind"] == "no_link"


async def test_analyse_sans_lien(client, admin, jeu, cartes, chaine):
    f = await creer_carte(client, admin, jeu["id"], "F", couleur=(120, 120, 120))
    c = cartes
    res = await _analyser(client, admin, jeu["id"], c["A"]["id"], c["B"]["id"], f["id"])
    assert res["kind"] == "no_link"
    assert res["involved_node_ids"] == []


async def test_analyse_cartes_dupliquees_sans_lien(client, admin, jeu, cartes, chaine):
    a = cartes["A"]["id"]
    res = await _analyser(client, admin, jeu["id"], a, a, cartes["B"]["id"])
    assert res["kind"] == "no_link"
    assert "distinctes" in res["summary"]


async def test_analyse_exige_exactement_trois_cartes_422(client, admin, jeu, cartes):
    ids = [c["id"] for c in cartes.values()]
    for n in (2, 4):
        r = await client.post(f"{_url(jeu['id'])}/analyze", headers=admin.headers,
                              json={"card_ids": ids[:n]})
        assert r.status_code == 422, n


async def test_analyse_jeu_inexistant_404(client, admin, cartes):
    ids = [c["id"] for c in list(cartes.values())[:3]]
    r = await client.post(f"{_url(uuid4())}/analyze", headers=admin.headers,
                          json={"card_ids": ids})
    assert r.status_code == 404
