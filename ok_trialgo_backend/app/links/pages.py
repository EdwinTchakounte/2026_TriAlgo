# =============================================================
# FICHIER : app/links/pages.py
# ROLE    : Gabarits HTML des pages servies par l'API (hors /api)
# =============================================================
#
# Pourquoi du HTML ecrit a la main plutot que Jinja2, deja present
# dans le projet pour les emails : l'environnement Jinja de
# app/mail est configure sur son propre repertoire de gabarits, et
# ces pages n'ont ni boucle, ni condition, ni heritage. Une
# f-string suffit et evite un second chargeur de gabarits.
#
# Contraintes de rendu volontaires :
#   - AUCUNE ressource externe (police, feuille de style, script).
#     Ces pages s'ouvrent souvent depuis le navigateur integre d'une
#     application de messagerie, sur un reseau mediocre. Tout est
#     inline, la page pese quelques kilo-octets.
#   - Rendu correct sans JavaScript. Le seul script present tente
#     d'ouvrir l'application ; s'il ne s'execute pas, le bouton
#     manuel reste la et fait exactement la meme chose.
# =============================================================

import json
from html import escape


def _chaine_js(valeur: str) -> str:
    """Litteral JavaScript SUR a poser dans un bloc <script>.

    POURQUOI PAS repr() NI escape()
    -------------------------------
    repr() produit une chaine PYTHON : elle n'echappe ni '</script>'
    ni les sauts de ligne Unicode, et un jeton forge
    '</script><script>alert(1)</script>' fermait le bloc pour en
    ouvrir un autre : du JavaScript arbitraire, execute sur le
    domaine de l'API (faille XSS reflechie, corrigee le 2026-11-30).

    escape() ne convient pas non plus : le contenu d'un <script>
    n'est pas du HTML, &lt; y resterait litteralement &lt;.

    json.dumps donne une chaine JavaScript valide ; on y code en plus
    '<', '>' et '&' en \\u003c... : le navigateur relit la meme
    valeur, mais aucune sequence '</script>' ou '<!--' ne peut plus
    apparaitre dans le source. U+2028 et U+2029 sont deja echappes
    par json.dumps (ensure_ascii).
    """
    return (
        json.dumps(valeur)
        .replace("<", "\\u003c")
        .replace(">", "\\u003e")
        .replace("&", "\\u0026")
    )

# Palette reprise du studio admin (app_colors.dart) pour que les
# pages ne paraissent pas etrangeres au produit.
_STYLE = """
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body {
    margin: 0; min-height: 100vh;
    display: flex; align-items: center; justify-content: center;
    background: #121419; color: #F3F5F9;
    font-family: system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
    padding: 24px; line-height: 1.55;
  }
  .carte {
    background: #1C1F26; border: 1px solid #323845; border-radius: 16px;
    padding: 32px 28px; max-width: 460px; width: 100%; text-align: center;
  }
  .pastille { font-size: 44px; line-height: 1; margin-bottom: 12px; }
  h1 { font-size: 21px; margin: 0 0 10px; }
  p { color: #9AA1AE; font-size: 15px; margin: 0 0 16px; }
  .bouton {
    display: inline-block; background: #FF6B35; color: #fff;
    text-decoration: none; padding: 13px 26px; border-radius: 10px;
    font-weight: 600; font-size: 15px; margin-top: 4px;
  }
  .discret { font-size: 13px; color: #6B7280; margin-top: 22px; }
  code {
    background: #252932; padding: 3px 7px; border-radius: 5px;
    font-size: 12px; word-break: break-all; color: #9AA1AE;
  }
  .succes { color: #10B981; } .echec { color: #EF4444; }
  .bouton--second { background: transparent; border: 1px solid #323845; color: #F3F5F9; }
  .bouton--danger { background: #EF4444; border: 0; cursor: pointer; width: 100%; }
  .formulaire { text-align: left; margin: 8px 0 0; }
  .formulaire label { display: block; font-size: 14px; color: #9AA1AE; margin: 0 0 14px; }
  .formulaire input[type=email], .formulaire input[type=password] {
    display: block; width: 100%; margin-top: 6px; padding: 12px;
    background: #121419; color: #F3F5F9; border: 1px solid #323845;
    border-radius: 10px; font-size: 15px;
  }
  .formulaire .case { display: flex; gap: 8px; align-items: flex-start; }
  button.bouton { font-family: inherit; cursor: pointer; border: 0; }
"""


def _page(*, titre: str, corps: str) -> str:
    """Enveloppe commune a toutes les pages."""
    return (
        "<!doctype html><html lang=\"fr\"><head>"
        "<meta charset=\"utf-8\">"
        "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
        # Ces pages portent parfois un jeton ou un formulaire de compte :
        # rien a faire dans un moteur de recherche.
        "<meta name=\"robots\" content=\"noindex\">"
        f"<title>{escape(titre)}</title>"
        f"<style>{_STYLE}</style>"
        "</head><body><div class=\"carte\">"
        f"{corps}"
        "</div></body></html>"
    )


# -------------------------------------------------------------
# PAGE 1 : rebond vers l'application pour le mot de passe
# -------------------------------------------------------------
def page_reinitialisation(*, lien_application: str, lien_web: str, jeton: str) -> str:
    """Page qui renvoie le porteur du jeton vers l'application.

    POURQUOI UNE PAGE INTERMEDIAIRE
    -------------------------------
    Le jeton doit atterrir dans l'application, seul endroit ou le
    nouveau mot de passe peut etre saisi. Un lien `trialgo://...`
    place directement dans un courriel est peu fiable : beaucoup de
    clients de messagerie refusent d'afficher, voire suppriment, les
    liens dont le schema leur est inconnu.

    On envoie donc un lien https ordinaire, que tout client affiche,
    et c'est cette page qui effectue la bascule vers le schema
    applicatif -- automatiquement, puis manuellement si besoin.

    DEUX BOUTONS DEPUIS DECEMBRE 2026
    ---------------------------------
    Sur ordinateur, le schema `trialgo://` ne mene nulle part. Le
    second bouton ouvre l'app web (mixalgo.com/jouer) avec le meme
    jeton, qui y affiche directement l'ecran du nouveau mot de passe.
    """
    lien = escape(lien_application, quote=True)
    web = escape(lien_web, quote=True)
    return _page(
        titre="Réinitialisation du mot de passe - MIXALGO",
        corps=(
            "<div class=\"pastille\">&#128273;</div>"
            "<h1>Choisir un nouveau mot de passe</h1>"
            "<p>Sur votre téléphone, l'application MIXALGO va s'ouvrir.</p>"
            f"<a class=\"bouton\" href=\"{lien}\">Ouvrir l'application</a>"
            f"<p style=\"margin-top:18px\"><a class=\"bouton bouton--second\" href=\"{web}\">"
            "Sur ordinateur : continuer dans le navigateur</a></p>"
            "<p class=\"discret\">Votre code de réinitialisation, à coller si "
            f"l'application le demande :<br><code>{escape(jeton)}</code></p>"
            # La tentative automatique se fait apres l'affichage, pour
            # que les boutons soient deja visibles si la bascule echoue.
            # Sur ordinateur elle echoue sans bruit, et le second bouton
            # est la.
            f"<script>setTimeout(function(){{location.href={_chaine_js(lien_application)}}},400)</script>"
        ),
    )


# -------------------------------------------------------------
# PAGE 2 : resultat de la confirmation d'adresse
# -------------------------------------------------------------
def page_confirmation(*, reussi: bool, message: str) -> str:
    """Page affichee apres consommation du jeton de confirmation."""
    if reussi:
        return _page(
            titre="Adresse confirmée - MIXALGO",
            corps=(
                "<div class=\"pastille succes\">&#10003;</div>"
                "<h1>Adresse confirmée</h1>"
                f"<p>{escape(message)}</p>"
                "<p class=\"discret\">Vous pouvez fermer cette page et "
                "retourner dans l'application.</p>"
            ),
        )
    return _page(
        titre="Lien invalide - MIXALGO",
        corps=(
            "<div class=\"pastille echec\">&#33;</div>"
            "<h1>Ce lien n'est plus valable</h1>"
            f"<p>{escape(message)}</p>"
            "<p class=\"discret\">Depuis l'application, demandez l'envoi "
            "d'un nouveau lien de confirmation.</p>"
        ),
    )


# -------------------------------------------------------------
# PAGE 3 : supprimer son compte sans l'application
# -------------------------------------------------------------
# Exigence Google Play : une app qui cree des comptes doit offrir
# une page WEB de suppression, utilisable sans installer l'app (son
# adresse est declaree dans la Play Console). La suppression depuis
# l'app passe, elle, par POST /api/auth/delete-account. Les deux
# appellent app/auth/suppression.py.
def page_suppression_formulaire(*, erreur: str | None = None, email: str = "") -> str:
    message = (
        f"<p class=\"echec\">{escape(erreur)}</p>" if erreur else ""
    )
    return _page(
        titre="Supprimer mon compte - MIXALGO",
        corps=(
            "<div class=\"pastille\">&#128465;</div>"
            "<h1>Supprimer mon compte MIXALGO</h1>"
            "<p>La suppression est <strong>définitive</strong> : votre compte, "
            "votre progression, vos scores et votre historique sont effacés. "
            "Le code d'activation de votre jeu est libéré : vous pourrez "
            "l'utiliser avec un nouveau compte, en repartant du début.</p>"
            f"{message}"
            "<form method=\"post\" action=\"/supprimer-mon-compte\" class=\"formulaire\">"
            "<label>Adresse e-mail"
            f"<input type=\"email\" name=\"email\" required autocomplete=\"email\" value=\"{escape(email, quote=True)}\"></label>"
            "<label>Mot de passe"
            "<input type=\"password\" name=\"password\" required autocomplete=\"current-password\"></label>"
            "<label class=\"case\"><input type=\"checkbox\" name=\"confirmation\" value=\"oui\" required> "
            "Je comprends que cette suppression est définitive.</label>"
            "<button class=\"bouton bouton--danger\" type=\"submit\">Supprimer définitivement</button>"
            "</form>"
            "<p class=\"discret\">Vous pouvez aussi supprimer votre compte depuis "
            "l'application : Paramètres, puis « Supprimer mon compte ».</p>"
        ),
    )


def page_suppression_faite() -> str:
    return _page(
        titre="Compte supprimé - MIXALGO",
        corps=(
            "<div class=\"pastille succes\">&#10003;</div>"
            "<h1>Votre compte a été supprimé</h1>"
            "<p>Toutes vos données ont été effacées. Les sauvegardes du "
            "serveur qui les contiendraient encore sont écrasées au fil de "
            "leur rotation.</p>"
            "<p class=\"discret\">Sur vos appareils, l'application vous "
            "demandera de vous reconnecter.</p>"
        ),
    )


# -------------------------------------------------------------
# PAGE 4 : se desabonner des courriels de notification
# -------------------------------------------------------------
# Les recapitulatifs de partie et les annonces de nouveau jeu sont
# envoyes par defaut, et l'app n'a pas d'ecran de preferences : sans
# ce lien, un joueur n'avait AUCUN moyen de les arreter. Le lien
# porte une signature (app/mail/desabonnement.py) ; l'action passe
# par un bouton (POST) pour qu'un antivirus de messagerie qui
# « visite » les liens ne desabonne personne a sa place.
def page_desabonnement(*, u: str, s: str, fait: bool = False, invalide: bool = False) -> str:
    if invalide:
        return _page(
            titre="Lien invalide - MIXALGO",
            corps=(
                "<div class=\"pastille echec\">&#33;</div>"
                "<h1>Ce lien n'est pas valable</h1>"
                "<p>Utilisez le lien du dernier courriel reçu.</p>"
            ),
        )
    if fait:
        return _page(
            titre="Désabonnement confirmé - MIXALGO",
            corps=(
                "<div class=\"pastille succes\">&#10003;</div>"
                "<h1>Vous ne recevrez plus ces courriels</h1>"
                "<p>Récapitulatifs de partie, annonces de nouveaux jeux et "
                "actualités sont désactivés. Les courriels liés à la sécurité "
                "de votre compte (mot de passe, confirmation) restent envoyés.</p>"
            ),
        )
    return _page(
        titre="Se désabonner - MIXALGO",
        corps=(
            "<div class=\"pastille\">&#9993;</div>"
            "<h1>Ne plus recevoir les notifications</h1>"
            "<p>Récapitulatifs de partie, annonces de nouveaux jeux et "
            "actualités. Les courriels de sécurité restent envoyés.</p>"
            "<form method=\"post\" action=\"/desabonnement\">"
            f"<input type=\"hidden\" name=\"u\" value=\"{escape(u, quote=True)}\">"
            f"<input type=\"hidden\" name=\"s\" value=\"{escape(s, quote=True)}\">"
            "<button class=\"bouton\" type=\"submit\">Me désabonner</button>"
            "</form>"
        ),
    )
