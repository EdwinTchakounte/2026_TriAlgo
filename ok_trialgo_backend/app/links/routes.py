# =============================================================
# FICHIER : app/links/routes.py
# ROLE    : Pages de rebond des liens envoyes par courriel
# =============================================================
#
# Endpoints (hors /api, ce sont des pages, pas des ressources) :
#   GET /reset-password?token=...   rebond vers l'application
#   GET /confirm-email?token=...    consomme le jeton et affiche le resultat
#
# LE PROBLEME QUE CES DEUX PAGES RESOLVENT
# ----------------------------------------
# Le backend envoyait deja les courriels, creait deja les jetons...
# et les liens ne menaient nulle part. Ils etaient construits sur
# APP_FRONTEND_URL, qui vaut `https://dashboard.mixalgo.com` en
# production : le studio d'administration, dont le routage renvoie
# index.html pour toute route inconnue. Un joueur ayant oublie son
# mot de passe atterrissait donc sur la page de connexion de
# l'administration, et personne ne consommait son jeton.
#
# Autrement dit : la reinitialisation de mot de passe etait
# inutilisable, sans qu'aucune erreur ne le signale nulle part.
#
# POURQUOI CES PAGES VIVENT SUR LE DOMAINE DE L'API
# -------------------------------------------------
# Parce que c'est le seul service de la topologie qui sache
# executer du code. La vitrine est hors de ce depot, et le studio
# est un binaire Flutter web sans routes serveur. Caddy transmet
# deja tout ce qui n'est pas /files a l'API : ces deux chemins
# arrivent donc ici sans une ligne de configuration supplementaire.
#
# Les deux emplacements des liens changent donc de APP_FRONTEND_URL
# vers PUBLIC_BASE_URL (cf. app/mail/sender.py). Les autres liens
# des courriels -- classement, jeu, administration -- continuent de
# viser APP_FRONTEND_URL, ce qui reste correct pour eux.
# =============================================================

from datetime import datetime, timezone
from typing import Annotated

from uuid import UUID

from fastapi import APIRouter, BackgroundTasks, Depends, Form, Query
from fastapi.responses import HTMLResponse
from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from ..auth.models import User
from ..auth.security import verify_password
from ..auth.suppression import DernierAdmin, supprimer_compte
from ..config import settings
from ..core.rate_limit import RateLimit, verifier_quota
from ..db import get_db
from ..mail.desabonnement import signature_valide
from ..mail.models import EMAIL_PURPOSE_CONFIRM, EmailPreferences
from ..mail.sender import send_welcome_confirmed
from ..mail.tokens import verify_and_consume
from .pages import (
    page_confirmation,
    page_desabonnement,
    page_reinitialisation,
    page_suppression_faite,
    page_suppression_formulaire,
)

# Aucune de ces pages ne doit rester dans un cache partage : elles
# portent un jeton, un formulaire de compte, ou un resultat personnel.
#
# Ni etre affichee DANS UN CADRE d'un autre site : la page de
# suppression contient un formulaire avec mot de passe. Encadree de
# facon invisible par une page piegee, elle pourrait faire cliquer un
# joueur sur « Supprimer » sans qu'il le voie (clickjacking).
# frame-ancestors est la regle moderne, X-Frame-Options la meme pour
# les vieux navigateurs.
_SANS_CACHE = {
    "Cache-Control": "no-store",
    "X-Frame-Options": "DENY",
    "Content-Security-Policy": "frame-ancestors 'none'",
}

router = APIRouter()


# -------------------------------------------------------------
# GET /reset-password
# -------------------------------------------------------------
@router.get(
    "/reset-password",
    response_class=HTMLResponse,
    include_in_schema=False,
    summary="Page de rebond vers l'application (reinitialisation)",
)
async def page_de_reinitialisation(
    token: Annotated[str, Query(min_length=8, max_length=512)],
) -> HTMLResponse:
    # On NE consomme PAS le jeton ici : cette page ne fait que
    # transmettre. C'est l'application qui appellera
    # POST /api/auth/reset-password avec le nouveau mot de passe.
    #
    # La distinction compte : un aspirateur de liens (antivirus de
    # messagerie, previsualisation) qui suivrait ce lien brulerait
    # le jeton avant meme que le joueur ne clique.
    lien = f"{settings.APP_DEEP_LINK_SCHEME}://reset-password?token={token}"
    # Meme jeton, ouvert dans l'app web (mixalgo.com/jouer) : le
    # chemin « reset-password » y est reconnu par DeepLinkService.
    lien_web = f"{settings.JOUER_URL.rstrip('/')}/reset-password?token={token}"

    return HTMLResponse(
        page_reinitialisation(lien_application=lien, lien_web=lien_web, jeton=token),
        # Une page portant un jeton dans son URL n'a rien a faire
        # dans un cache partage.
        headers=_SANS_CACHE,
    )


# -------------------------------------------------------------
# GET /confirm-email
# -------------------------------------------------------------
@router.get(
    "/confirm-email",
    response_class=HTMLResponse,
    include_in_schema=False,
    summary="Confirme l'adresse et affiche le resultat",
)
async def page_de_confirmation(
    token: Annotated[str, Query(min_length=8, max_length=512)],
    db: Annotated[AsyncSession, Depends(get_db)],
    background: BackgroundTasks,
) -> HTMLResponse:
    # Ici, a l'inverse, on consomme le jeton directement.
    #
    # POURQUOI CETTE ASYMETRIE AVEC LA PAGE PRECEDENTE
    # ------------------------------------------------
    # Confirmer une adresse ne demande aucune saisie : le clic EST
    # l'action. Renvoyer vers l'application ajouterait une etape
    # sans rien apporter, et echouerait pour qui ouvre son courriel
    # depuis un ordinateur.
    #
    # Le risque connu : un aspirateur de liens confirmerait
    # l'adresse a la place du destinataire. La consequence est
    # benigne -- l'adresse est marquee verifiee, ce que le
    # destinataire s'appretait de toute facon a faire -- et c'est le
    # compromis retenu par la plupart des services.
    #
    # La logique reproduit celle de POST /api/auth/confirm-email,
    # qui reste en place pour les clients souhaitant confirmer
    # eux-memes.
    user_id = await verify_and_consume(db, token, EMAIL_PURPOSE_CONFIRM)
    if user_id is None:
        return HTMLResponse(
            page_confirmation(
                reussi=False,
                message="Ce lien de confirmation est invalide ou a expiré.",
            ),
            status_code=400,
            headers=_SANS_CACHE,
        )

    user = await db.get(User, user_id)
    if user is None:
        return HTMLResponse(
            page_confirmation(
                reussi=False,
                message="Ce compte n'existe plus.",
            ),
            status_code=400,
            headers=_SANS_CACHE,
        )

    # Idempotent : une seconde visite ne doit pas ecraser la date
    # d'origine, ni renvoyer un second courriel de bienvenue.
    premiere_confirmation = user.email_confirmed_at is None
    if premiere_confirmation:
        user.email_confirmed_at = datetime.now(timezone.utc)
        await db.commit()
        background.add_task(
            send_welcome_confirmed,
            to_email=user.email,
            to_name=None,
        )

    return HTMLResponse(
        page_confirmation(
            reussi=True,
            message=(
                "Votre adresse est vérifiée, votre compte est actif."
                if premiere_confirmation
                else "Cette adresse était déjà confirmée."
            ),
        ),
        headers=_SANS_CACHE,
    )



# =============================================================
# SUPPRIMER SON COMPTE SANS L'APPLICATION (exigence Google Play)
# =============================================================
# Adresse declaree dans la Play Console. Courte et lisible :
# mixalgo.com/supprimer-mon-compte redirige ici (vhost nginx).
@router.get(
    "/supprimer-mon-compte",
    response_class=HTMLResponse,
    include_in_schema=False,
)
async def suppression_formulaire() -> HTMLResponse:
    return HTMLResponse(page_suppression_formulaire(), headers=_SANS_CACHE)


@router.post(
    "/supprimer-mon-compte",
    response_class=HTMLResponse,
    include_in_schema=False,
    # Meme protection que la connexion : un mot de passe est essaye.
    dependencies=[Depends(RateLimit("suppression-web", limite=10, fenetre_secondes=3600))],
)
async def suppression_action(
    db: Annotated[AsyncSession, Depends(get_db)],
    email: Annotated[str, Form(max_length=320)],
    password: Annotated[str, Form(max_length=128)],
    confirmation: Annotated[str, Form()] = "",
) -> HTMLResponse:
    email = email.strip()
    if confirmation != "oui":
        return HTMLResponse(
            page_suppression_formulaire(
                erreur="Cochez la case de confirmation.", email=email
            ),
            status_code=400,
            headers=_SANS_CACHE,
        )
    # Second quota, par COMPTE vise : comme a la connexion, une attaque
    # repartie sur de nombreuses IP ne doit pas pouvoir essayer des
    # mots de passe sans fin contre une seule adresse.
    await verifier_quota(
        db, cle=f"suppression:compte:{email.lower()}", limite=10, fenetre_secondes=3600
    )
    user = await db.scalar(select(User).where(User.email == email))
    # Message volontairement identique pour « compte inconnu » et
    # « mauvais mot de passe » : la page ne doit pas servir a tester
    # quelles adresses sont inscrites.
    if not user or not verify_password(password, user.password_hash):
        return HTMLResponse(
            page_suppression_formulaire(
                erreur="Adresse ou mot de passe incorrect.", email=email
            ),
            status_code=401,
            headers=_SANS_CACHE,
        )
    try:
        await supprimer_compte(db, user)
    except DernierAdmin:
        return HTMLResponse(
            page_suppression_formulaire(
                erreur="Ce compte est le dernier administrateur : nommez-en un "
                "autre depuis le studio avant de le supprimer.",
                email=email,
            ),
            status_code=409,
            headers=_SANS_CACHE,
        )
    return HTMLResponse(page_suppression_faite(), headers=_SANS_CACHE)


# =============================================================
# SE DESABONNER DES NOTIFICATIONS
# =============================================================
def _uuid_ou_none(valeur: str) -> UUID | None:
    try:
        return UUID(valeur)
    except ValueError:
        return None


@router.get("/desabonnement", response_class=HTMLResponse, include_in_schema=False)
async def desabonnement_page(
    u: Annotated[str, Query(max_length=64)],
    s: Annotated[str, Query(max_length=64)],
) -> HTMLResponse:
    # GET n'ecrit RIEN : il affiche le bouton. Un antivirus de
    # messagerie qui suit les liens ne desabonne donc personne.
    valide = _uuid_ou_none(u) is not None and signature_valide(u, s)
    return HTMLResponse(
        page_desabonnement(u=u, s=s, invalide=not valide),
        status_code=200 if valide else 400,
        headers=_SANS_CACHE,
    )


@router.post("/desabonnement", response_class=HTMLResponse, include_in_schema=False)
async def desabonnement_action(
    db: Annotated[AsyncSession, Depends(get_db)],
    u: Annotated[str, Form(max_length=64)],
    s: Annotated[str, Form(max_length=64)],
) -> HTMLResponse:
    user_id = _uuid_ou_none(u)
    if user_id is None or not signature_valide(u, s):
        return HTMLResponse(
            page_desabonnement(u=u, s=s, invalide=True), status_code=400, headers=_SANS_CACHE
        )
    # Les comptes anterieurs a la migration 0003 n'ont pas de ligne de
    # preferences, et sont traites comme ABONNES aux recapitulatifs
    # (sessions_history) : on cree la ligne si elle manque, pour que
    # le desabonnement tienne aussi pour eux.
    prefs = await db.scalar(select(EmailPreferences).where(EmailPreferences.user_id == user_id))
    if prefs is None:
        if await db.get(User, user_id) is not None:
            db.add(EmailPreferences(
                user_id=user_id, marketing=False, session_summary=False, new_game=False
            ))
    else:
        await db.execute(
            update(EmailPreferences)
            .where(EmailPreferences.user_id == user_id)
            .values(marketing=False, session_summary=False, new_game=False)
        )
    await db.commit()
    # Compte deja supprime : rien a desabonner, et rien a reveler non
    # plus. La page de confirmation est la meme.
    return HTMLResponse(page_desabonnement(u=u, s=s, fait=True), headers=_SANS_CACHE)
