# =============================================================
# FICHIER : app/auth/suppression.py
# ROLE    : Supprimer un compte et tout ce qui lui appartient
# =============================================================
#
# POURQUOI CE MODULE
# ------------------
# Google Play exige qu'une app qui cree des comptes permette de les
# SUPPRIMER, dans l'app ET par une page web accessible sans l'app.
# Les deux chemins (POST /api/auth/delete-account depuis l'app,
# page /supprimer-mon-compte de app/links) appellent cette seule
# fonction : la regle ne peut pas diverger entre eux.
#
# CE QUI DISPARAIT
# ----------------
# La ligne `users`, et par les cascades SQL (ON DELETE CASCADE) :
# parties (user_games), historique (user_sessions), fusions vues,
# cartes debloquees, jetons de courriel, preferences de courriel.
# Rien n'est conserve « au cas ou » : supprimer veut dire supprimer.
#
# CE QUI EST LIBERE : LE CODE D'ACTIVATION
# ----------------------------------------
# Le code a ete ACHETE avec le jeu de cartes. La cascade SQL le
# detacherait seulement (assigned_to -> NULL) en lui laissant son
# appareil et son compteur de changements : un code a moitie remis a
# zero. On le remet donc dans l'etat « jamais active », comme un
# reset SAV. Consequence voulue : l'acheteur qui supprime son compte
# puis en recree un retrouve l'usage de son code (sans sa
# progression, qui a ete effacee avec l'ancien compte).
#
# GARDE-FOU : LE DERNIER ADMIN
# ----------------------------
# Supprimer le seul administrateur actif fermerait le studio a tout
# le monde, sans recours autre qu'une intervention en base. Refuse,
# comme la retrogradation du dernier admin (app/admin_users).
# =============================================================

from sqlalchemy import func, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from ..codes.models import ActivationCode
from .models import User


class DernierAdmin(Exception):
    """Le compte est le dernier administrateur actif."""


async def supprimer_compte(db: AsyncSession, user: User) -> None:
    """Supprime `user` et ses donnees ; libere ses codes. Commit inclus."""
    if user.is_admin:
        autres = await db.scalar(
            select(func.count(User.id)).where(
                User.is_admin.is_(True),
                User.is_active.is_(True),
                User.id != user.id,
            )
        )
        if not autres:
            raise DernierAdmin()

    # L'id est capture AVANT toute ecriture : apres le commit, l'objet
    # serait expire, et le relire declencherait un chargement
    # paresseux hors contexte asynchrone (voir CLAUDE.md, « ne jamais
    # lire un attribut ORM apres un rollback »).
    user_id = user.id

    await db.execute(
        update(ActivationCode)
        .where(ActivationCode.assigned_to == user_id)
        .values(
            assigned_to=None,
            device_id=None,
            device_changes_count=0,
            is_blocked=False,
            activated_at=None,
        )
    )
    await db.delete(user)
    await db.commit()
