# =============================================================
# FICHIER : app/duels/service.py
# ROLE    : Regles du duel : deroulement, chrono, points, purge
# =============================================================
#
# QUI FAIT AVANCER LA PARTIE ?
# ----------------------------
# Personne en particulier. Aucune tache de fond, aucune connexion
# permanente : chaque appareil demande l'etat de la salle environ une
# fois par seconde, et `avancer` deduit des horodatages ce qui aurait
# du se passer depuis. Le resultat ne depend ni du worker qui repond
# (l'API en a deux), ni du joueur qui demande. Une coupure reseau ne
# bloque donc jamais les autres.
#
# Les transitions se font sous verrou de ligne (FOR UPDATE) : deux
# requetes simultanees ne peuvent pas faire avancer deux fois.
# =============================================================

import secrets
import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from .models import DuelAnswer, DuelPlayer, DuelRoom

JOUEURS_MIN = 2
JOUEURS_MAX = 3

# Sans 0/O, 1/I/L, 5/S, 8/B : le code se dicte a voix haute.
ALPHABET = "ACDEFGHJKMNPQRTUVWXY234679"
LONGUEUR_CODE = 4

COMPTE_A_REBOURS = timedelta(seconds=5)
REVELATION = timedelta(seconds=5)
# Une reponse partie a temps peut arriver un peu tard.
TOLERANCE_RESEAU = timedelta(milliseconds=800)
# Au-dela, on n'attend plus ce joueur pour passer a la suite.
ABSENCE = timedelta(seconds=8)
DUREE_VIE = timedelta(hours=3)

POINTS_JUSTE = 100
POINTS_VITESSE = 100


def maintenant() -> datetime:
    return datetime.now(timezone.utc)


def nouveau_code() -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(LONGUEUR_CODE))


def calculer_points(restant: timedelta, duree: int) -> int:
    """100 pour une bonne reponse, jusqu'a 100 de plus selon la rapidite."""
    part = max(0.0, min(1.0, restant.total_seconds() / duree))
    return POINTS_JUSTE + round(POINTS_VITESSE * part)


async def charger_salle(
    db: AsyncSession, code: str, *, verrou: bool = False
) -> DuelRoom | None:
    requete = select(DuelRoom).where(DuelRoom.code == code.strip().upper())
    if verrou:
        requete = requete.with_for_update().execution_options(populate_existing=True)
    return await db.scalar(requete)


async def charger_joueurs(db: AsyncSession, room_id: uuid.UUID) -> list[DuelPlayer]:
    return list(
        await db.scalars(
            select(DuelPlayer)
            .where(DuelPlayer.room_id == room_id)
            .order_by(DuelPlayer.seat)
            .execution_options(populate_existing=True)
        )
    )


async def reponses_de(
    db: AsyncSession, room_id: uuid.UUID, question: int
) -> dict[uuid.UUID, DuelAnswer]:
    lignes = await db.scalars(
        select(DuelAnswer).where(
            DuelAnswer.room_id == room_id, DuelAnswer.question_index == question
        )
    )
    return {r.user_id: r for r in lignes}


async def toutes_les_reponses(db: AsyncSession, room_id: uuid.UUID) -> list[DuelAnswer]:
    return list(
        await db.scalars(select(DuelAnswer).where(DuelAnswer.room_id == room_id))
    )


def est_present(joueur: DuelPlayer, instant: datetime) -> bool:
    return not joueur.has_left and instant - joueur.last_seen < ABSENCE


def _tous_ont_repondu(
    joueurs: list[DuelPlayer], reponses: dict, instant: datetime
) -> bool:
    attendus = [j for j in joueurs if est_present(j, instant)]
    return bool(attendus) and all(j.user_id in reponses for j in attendus)


def _transition(
    salle: DuelRoom, joueurs: list[DuelPlayer], reponses: dict, instant: datetime
) -> bool:
    """Applique UNE transition due. Renvoie False s'il n'y en a pas."""
    if salle.phase == "question":
        if instant < salle.phase_at:  # compte a rebours
            return False
        fin = salle.phase_at + timedelta(seconds=salle.seconds)
        if instant >= fin + TOLERANCE_RESEAU:
            salle.phase, salle.phase_at = "reveal", fin + TOLERANCE_RESEAU
            return True
        if _tous_ont_repondu(joueurs, reponses, instant):
            salle.phase, salle.phase_at = "reveal", instant
            return True
        return False

    if salle.phase == "reveal" and instant >= salle.phase_at + REVELATION:
        if salle.question_index + 1 >= len(salle.questions):
            salle.phase = "finished"
        else:
            salle.phase = "question"
            salle.question_index += 1
        salle.phase_at += REVELATION
        return True
    return False


async def avancer(
    db: AsyncSession, salle: DuelRoom, joueurs: list[DuelPlayer], instant: datetime
) -> DuelRoom:
    """Amene la salle a son etat exact pour `instant`. Ne commit pas."""
    if salle.phase not in ("question", "reveal"):
        return salle

    # Premier passage sans verrou : neuf fois sur dix il n'y a rien a
    # faire. L'objet est modifie en memoire puis relu sous verrou.
    reponses = await reponses_de(db, salle.id, salle.question_index)
    with db.no_autoflush:
        avant = (salle.phase, salle.phase_at, salle.question_index)
        if not _transition(salle, joueurs, reponses, instant):
            return salle
        salle.phase, salle.phase_at, salle.question_index = avant

    verrouillee = await charger_salle(db, salle.code, verrou=True)
    if verrouillee is None:
        return salle
    while True:
        reponses = await reponses_de(db, verrouillee.id, verrouillee.question_index)
        if not _transition(verrouillee, joueurs, reponses, instant):
            return verrouillee


async def purger_salles_inactives(db: AsyncSession) -> int:
    resultat = await db.execute(
        delete(DuelRoom).where(DuelRoom.last_activity < maintenant() - DUREE_VIE)
    )
    await db.commit()
    return resultat.rowcount or 0
