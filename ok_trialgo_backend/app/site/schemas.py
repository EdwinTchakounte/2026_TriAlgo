# =============================================================
# FICHIER : app/site/schemas.py
# ROLE    : Forme du document "accueil" de la vitrine
# =============================================================
#
# TOUS LES CHAMPS SONT OPTIONNELS
# -------------------------------
# La vitrine embarque son contenu dans le HTML statique : c'est ce
# que voient un robot d'indexation, un visiteur sans JavaScript, ou
# tout le monde si l'API est injoignable. Le document publie ici ne
# fait que REMPLACER ce qu'il renseigne. Un champ absent ou vide =
# le texte du HTML reste en place. On peut donc publier un document
# partiel sans jamais "vider" la page.
#
# extra="forbid" PARTOUT
# ----------------------
# Une faute de frappe dans une cle ("titre_acent") serait sinon
# acceptee puis ignoree par la vitrine : l'administrateur verrait
# "publie" et rien ne changerait a l'ecran, sans aucun indice. Le
# refus (422) rend l'erreur visible au moment ou elle est commise.
#
# LES LONGUEURS MAXIMALES
# -----------------------
# Ce ne sont pas des limites techniques mais des garde-fous de mise
# en page : un titre de hero de 2 000 caracteres casserait l'ecran
# d'accueil sur telephone. Elles sont reprises a l'identique par le
# studio, qui les affiche en compteur sous chaque champ.
# =============================================================

from datetime import datetime
from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, HttpUrl, field_validator


class _Strict(BaseModel):
    """Base commune : refuse toute cle inconnue."""

    model_config = ConfigDict(extra="forbid")


class HeroContent(_Strict):
    surtitre: str | None = Field(default=None, max_length=80)
    titre: str | None = Field(default=None, max_length=120)
    titre_accent: str | None = Field(default=None, max_length=120)
    accroche: str | None = Field(default=None, max_length=400)
    bouton_principal: str | None = Field(default=None, max_length=40)
    bouton_secondaire: str | None = Field(default=None, max_length=40)


class GalleryItem(_Strict):
    # HttpUrl refuse javascript:, data: et les chemins relatifs : la
    # vitrine pose cette valeur dans un <img src>, elle doit etre une
    # vraie URL http(s). Elle est stockee sous sa forme normalisee
    # (model_dump en mode json la rend en chaine).
    image_url: Annotated[HttpUrl, Field(max_length=500)]
    nom: str | None = Field(default=None, max_length=40)
    code: str | None = Field(default=None, max_length=8)


class TrioVitrine(_Strict):
    """Une fusion E + C = R montree sur la vitrine.

    Les trios alimentent trois endroits de la page :
      - l'eventail du hero, qui les fait defiler ;
      - la section « regle », qui les montre un par un ;
      - la partie de demonstration, dont ils sont les manches.

    POURQUOI TROIS IMAGES ET PAS UN IDENTIFIANT DE NOEUD
    ----------------------------------------------------
    La vitrine est publique et sans authentification : elle ne peut
    pas lire le graphe d'un jeu (GET /api/games/{gid}/nodes est
    reserve aux comptes). Le studio choisit donc un vrai noeud, puis
    recopie ici les trois URL et les libelles. Le document se suffit
    a lui-meme, et la vitrine n'a qu'un seul appel a faire.
    """

    emettrice: GalleryItem
    cable: GalleryItem
    receptrice: GalleryItem
    # Une phrase qui explique la fusion, affichee sous la regle. Texte
    # brut : la vitrine la pose par textContent, jamais en HTML.
    lecture: str | None = Field(default=None, max_length=200)

    @field_validator("receptrice")
    @classmethod
    def _trois_cartes_distinctes(cls, v: GalleryItem, info) -> GalleryItem:
        # Regle |T| = 3 du jeu : un trio montrant deux fois la meme
        # image serait un faux trio (meme defaut que celui corrige dans
        # generate_logical_nodes_usecase cote app joueur).
        e = info.data.get("emettrice")
        c = info.data.get("cable")
        urls = {str(x.image_url) for x in (e, c, v) if x is not None}
        if e is not None and c is not None and len(urls) < 3:
            raise ValueError("un trio doit montrer trois images differentes")
        return v


class SectionContent(_Strict):
    titre: str | None = Field(default=None, max_length=120)
    texte: str | None = Field(default=None, max_length=600)


class SectionsContent(_Strict):
    # Liste FERMEE des sections editables : ce sont celles dont la
    # vitrine sait remplacer le titre et le texte. En ajouter une ici
    # sans l'ajouter dans la page n'aurait aucun effet visible.
    demo: SectionContent | None = None
    regle: SectionContent | None = None
    deck: SectionContent | None = None
    collectif: SectionContent | None = None
    telecharger: SectionContent | None = None


class AccueilContent(_Strict):
    """Le document complet. Chaque zone d'images a sa propre liste.

    Zone de la page          Champ        Repli si absent
    ----------------------   ----------   -------------------------
    eventail du hero         trios        galerie[0..2], puis HTML
    section « regle »        trios        fusions du HTML
    partie de demonstration  trios        trios embarques du script
    double bandeau           bandeau      galerie, puis HTML
    grille du deck           galerie      HTML
    mode collectif           collectif    cartes imprimees du HTML
    """

    hero: HeroContent | None = None
    # Historique : avant les trios, les trois premieres images de la
    # galerie formaient l'eventail. Ce repli est conserve pour qu'un
    # document publie avant cette version garde le meme rendu.
    # 40 : la grille du deck en montre 28 aujourd'hui (12 visibles,
    # le reste replie). L'ancienne limite de 24 empechait de publier
    # la page telle qu'elle est (voir app/site/amorcer.py). Meme
    # valeur que kGalerieMax cote studio.
    galerie: list[GalleryItem] | None = Field(default=None, max_length=40)
    trios: list[TrioVitrine] | None = Field(default=None, max_length=30)
    # Duree d'affichage de chaque trio dans le hero, en millisecondes.
    # Bornee : en dessous d'une demi-seconde les images n'ont pas le
    # temps de se charger, au-dela de 20 s ce n'est plus un defilement.
    defilement_ms: int | None = Field(default=None, ge=500, le=20000)
    bandeau: list[GalleryItem] | None = Field(default=None, max_length=40)
    # Les trois cartes imprimees de la section « mode collectif ».
    collectif: list[GalleryItem] | None = Field(default=None, max_length=3)
    sections: SectionsContent | None = None

    @field_validator("galerie", "trios", "bandeau", "collectif")
    @classmethod
    def _liste_non_vide_ou_absente(cls, v: list | None) -> list | None:
        # Une liste vide est ramenee a "absente" : la vitrine garde
        # alors ses cartes statiques au lieu d'afficher un trou.
        return v or None


class SiteContentIn(_Strict):
    """Corps du PUT."""

    contenu: AccueilContent


class SiteContentOut(BaseModel):
    """Reponse de tous les GET et du PUT."""

    contenu: dict
    maj_le: datetime | None


class SiteImageOut(BaseModel):
    object_key: str
    url: str
