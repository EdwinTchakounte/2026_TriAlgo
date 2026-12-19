# =============================================================
# FICHIER : app/duels/routes.py
# ROLE    : Endpoints /api/duels (salles de 2 a 3 joueurs)
# =============================================================
#
#   POST /api/duels                cree une salle (il faut posseder le jeu)
#   POST /api/duels/{code}/join    rejoint, ou revient apres une coupure
#   GET  /api/duels/{code}         etat complet, demande chaque seconde
#   POST /api/duels/{code}/start   lance la partie ou la revanche (createur)
#   POST /api/duels/{code}/answer  repond a la question en cours
#   POST /api/duels/{code}/leave   quitte
#
# INVITES : ils n'ont PAS besoin d'avoir active le jeu (decision
# Algomaat). Ils recoivent les images des questions de la partie et
# rien d'autre : ni le catalogue, ni les trios.
#
# LES BONNES REPONSES ne quittent le serveur qu'a la revelation.
# =============================================================

import random
from datetime import datetime, timedelta
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import delete, select, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from ..auth.deps import get_current_user
from ..auth.models import User
from ..cards.models import Card
from ..core.rate_limit import verifier_quota
from ..db import get_db
from ..games.models import Game
from ..storage import get_storage
from ..user_games.models import UserGame
from . import service
from .models import DuelAnswer, DuelPlayer, DuelRoom
from .schemas import (
    DuelAnswerIn,
    DuelCardOut,
    DuelCreateIn,
    DuelImageOut,
    DuelJoinIn,
    DuelPlayerOut,
    DuelQuestionOut,
    DuelStartIn,
    DuelStateOut,
)

router = APIRouter()

Db = Annotated[AsyncSession, Depends(get_db)]
Joueur = Annotated[User, Depends(get_current_user)]


# -------------------------------------------------------------
# Outils
# -------------------------------------------------------------
async def _salle_et_moi(
    db: AsyncSession, code: str, user_id: UUID, *, verrou: bool = False
) -> tuple[DuelRoom, list[DuelPlayer], DuelPlayer]:
    salle = await service.charger_salle(db, code, verrou=verrou)
    if salle is None:
        raise HTTPException(404, "Cette salle n'existe pas ou a expiré.")
    joueurs = await service.charger_joueurs(db, salle.id)
    moi = next((j for j in joueurs if j.user_id == user_id), None)
    if moi is None:
        raise HTTPException(403, "Vous n'êtes pas dans cette salle.")
    return salle, joueurs, moi


async def _etat(
    db: AsyncSession,
    salle: DuelRoom,
    joueurs: list[DuelPlayer],
    user_id: UUID,
    instant: datetime,
) -> DuelStateOut:
    phase = salle.phase
    fin = salle.phase_at
    if phase == "question":
        if instant < salle.phase_at:
            phase = "countdown"
        else:
            fin = salle.phase_at + timedelta(seconds=salle.seconds)
    elif phase == "reveal":
        fin = salle.phase_at + service.REVELATION
    restant = max(0, int((fin - instant).total_seconds() * 1000))

    en_jeu = phase in ("question", "reveal")
    revele = phase == "reveal"

    # Les scores se CALCULENT depuis les reponses, lues en une fois : rien
    # a tenir a jour ailleurs, donc rien qui puisse etre en retard.
    # Ceux de la question en cours restent caches jusqu'a la revelation :
    # un score qui bouge aussitot dirait aux autres que la reponse donnee
    # est la bonne.
    toutes = await service.toutes_les_reponses(db, salle.id)
    reponses = {
        r.user_id: r for r in toutes
        if en_jeu and r.question_index == salle.question_index
    }
    comptees = [
        r for r in toutes
        if r.question_index < salle.question_index
        or (r.question_index == salle.question_index and phase in ("reveal", "finished"))
    ]

    question = None
    if en_jeu:
        q = salle.questions[salle.question_index]
        question = DuelQuestionOut(
            number=salle.question_index + 1,
            total=len(salle.questions),
            distance=q["distance"],
            roles=q["roles"],
            masked=q["masked"],
            trio=[
                DuelCardOut(**c) if revele or i != q["masked"] else None
                for i, c in enumerate(q["trio"])
            ],
            choices=[DuelCardOut(**c) for c in q["choices"]],
            my_choice=reponses[user_id].card_id if user_id in reponses else None,
            valid=q["valid"] if revele else None,
        )

    prechargement: list[DuelImageOut] = []
    # Au depart : toutes les images. Pendant une revelation : celles de la
    # question suivante, que l'appareil a pu oublier entre-temps (memoire
    # limitee). Elles sont ainsi pretes a l'instant ou le chrono demarre.
    a_charger = (
        salle.questions if phase == "countdown"
        else salle.questions[salle.question_index + 1:salle.question_index + 2]
        if phase == "reveal" else []
    )
    if a_charger:
        vues: set[str] = set()
        for q in a_charger:
            # Melangees dans chaque question : l'ordre ne doit pas
            # designer la carte cachee.
            cartes = [*q["trio"], *q["choices"]]
            for c in random.sample(cartes, len(cartes)):
                if c["id"] not in vues:
                    vues.add(c["id"])
                    prechargement.append(
                        DuelImageOut(image_url=c["image_url"], thumb_url=c["thumb_url"])
                    )

    jeu = await db.get(Game, salle.game_id)
    return DuelStateOut(
        code=salle.code,
        game_name=jeu.name if jeu else "MIXALGO",
        difficulty=salle.difficulty,  # type: ignore[arg-type]
        phase=phase,  # type: ignore[arg-type]
        round=salle.round,
        seconds=salle.seconds,
        remaining_ms=restant,
        max_players=service.JOUEURS_MAX,
        players=[
            DuelPlayerOut(
                seat=j.seat,
                name=j.name,
                is_me=j.user_id == user_id,
                is_host=j.user_id == salle.host_id,
                online=service.est_present(j, instant),
                score=sum(r.points for r in comptees if r.user_id == j.user_id),
                correct=sum(r.is_correct for r in comptees if r.user_id == j.user_id),
                answered=j.user_id in reponses,
                gained=(reponses[j.user_id].points if j.user_id in reponses else 0)
                if revele else None,
                was_correct=(j.user_id in reponses and reponses[j.user_id].is_correct)
                if revele else None,
            )
            # Un joueur parti avant le depart disparait ; parti en cours
            # de partie, il reste au tableau avec ses points.
            for j in joueurs
            if not (j.has_left and salle.phase == "lobby")
        ],
        question=question,
        preload=prechargement,
    )


# -------------------------------------------------------------
# POST /api/duels
# -------------------------------------------------------------
@router.post(
    "",
    response_model=DuelStateOut,
    status_code=201,
    summary="Cree une salle de duel (joueur possedant le jeu)",
)
async def creer(body: DuelCreateIn, db: Db, user: Joueur) -> DuelStateOut:
    user_id = user.id
    possede = await db.get(UserGame, (user_id, body.game_id))
    if possede is None:
        raise HTTPException(403, "Il faut posséder le jeu pour créer une salle.")
    await verifier_quota(db, cle=f"duel-creer:{user_id}", limite=30, fenetre_secondes=3600)

    # Une seule salle ouverte par createur : la precedente est fermee.
    await db.execute(delete(DuelRoom).where(DuelRoom.host_id == user_id))
    await db.commit()

    instant = service.maintenant()
    for _ in range(8):
        salle = DuelRoom(
            code=service.nouveau_code(),
            game_id=body.game_id,
            host_id=user_id,
            difficulty=body.difficulty,
            phase="lobby",
            phase_at=instant,
            last_activity=instant,
        )
        db.add(salle)
        try:
            await db.flush()
            break
        except IntegrityError:  # code deja pris : on en retire un autre
            await db.rollback()
    else:
        raise HTTPException(503, "Création impossible, réessayez.")

    db.add(DuelPlayer(room_id=salle.id, user_id=user_id, seat=1, name=body.name,
                      last_seen=instant))
    await db.commit()
    joueurs = await service.charger_joueurs(db, salle.id)
    return await _etat(db, salle, joueurs, user_id, instant)


# -------------------------------------------------------------
# POST /api/duels/{code}/join
# -------------------------------------------------------------
@router.post(
    "/{code}/join",
    response_model=DuelStateOut,
    summary="Rejoint une salle, ou y revient (tout joueur connecte)",
)
async def rejoindre(code: str, body: DuelJoinIn, db: Db, user: Joueur) -> DuelStateOut:
    user_id = user.id
    # Un code a quatre signes se devine a force d'essais : on borne.
    await verifier_quota(db, cle=f"duel-join:{user_id}", limite=20, fenetre_secondes=60)

    # Le verrou serialise les arrivees : jamais un quatrieme joueur.
    salle = await service.charger_salle(db, code, verrou=True)
    if salle is None:
        raise HTTPException(404, "Aucune salle avec ce code. Vérifiez les quatre signes.")
    joueurs = await service.charger_joueurs(db, salle.id)
    instant = service.maintenant()

    moi = next((j for j in joueurs if j.user_id == user_id), None)
    if moi is None:
        if salle.phase in ("question", "reveal"):
            raise HTTPException(409, "La partie a déjà commencé. Attendez la revanche.")
        # Hors partie, la place d'un joueur parti se libere.
        for parti in [j for j in joueurs if j.has_left]:
            await db.delete(parti)
            joueurs.remove(parti)
        await db.flush()
        if len(joueurs) >= service.JOUEURS_MAX:
            raise HTTPException(409, "La salle est complète.")
        prises = {j.seat for j in joueurs}
        place = next(s for s in range(1, service.JOUEURS_MAX + 1) if s not in prises)
        db.add(DuelPlayer(room_id=salle.id, user_id=user_id, seat=place,
                          name=body.name, last_seen=instant))
    else:
        moi.has_left = False
        moi.last_seen = instant
        moi.name = body.name
    salle.last_activity = instant
    await db.commit()

    joueurs = await service.charger_joueurs(db, salle.id)
    salle = await service.avancer(db, salle, joueurs, instant)
    await db.commit()
    return await _etat(db, salle, joueurs, user_id, instant)


# -------------------------------------------------------------
# GET /api/duels/{code}
# -------------------------------------------------------------
@router.get(
    "/{code}",
    response_model=DuelStateOut,
    summary="Etat de la salle (membre de la salle)",
)
async def etat(code: str, db: Db, user: Joueur) -> DuelStateOut:
    user_id = user.id
    salle, joueurs, moi = await _salle_et_moi(db, code, user_id)
    instant = service.maintenant()
    # Presence ecrite toutes les 2 s au plus : inutile a chaque appel.
    if moi.has_left or instant - moi.last_seen > timedelta(seconds=2):
        # La SALLE d'abord, le joueur ensuite : meme ordre de verrous que
        # /answer. Dans l'ordre inverse, un sondage croisant la reponse du
        # meme joueur se bloquait avec elle et l'un des deux tombait en 500.
        await db.execute(
            update(DuelRoom)
            .where(DuelRoom.id == salle.id)
            .values(last_activity=instant)
            .execution_options(synchronize_session=False)
        )
        moi.last_seen = instant
        moi.has_left = False
        await db.commit()
    salle = await service.avancer(db, salle, joueurs, instant)
    await db.commit()
    return await _etat(db, salle, joueurs, user_id, instant)


# -------------------------------------------------------------
# POST /api/duels/{code}/start
# -------------------------------------------------------------
@router.post(
    "/{code}/start",
    response_model=DuelStateOut,
    summary="Lance la partie ou la revanche (createur)",
)
async def demarrer(code: str, body: DuelStartIn, db: Db, user: Joueur) -> DuelStateOut:
    user_id = user.id
    salle, joueurs, _ = await _salle_et_moi(db, code, user_id, verrou=True)
    if salle.host_id != user_id:
        raise HTTPException(403, "Seul le créateur de la salle peut lancer la partie.")
    if salle.phase in ("question", "reveal"):
        raise HTTPException(409, "La partie est déjà en cours.")

    instant = service.maintenant()
    presents = [j for j in joueurs if j.user_id == user_id or service.est_present(j, instant)]
    if len(presents) < service.JOUEURS_MIN:
        raise HTTPException(409, "Il faut au moins deux joueurs dans la salle.")

    # Les cartes doivent toutes appartenir au jeu de la salle : c'est
    # ce qui empeche d'y montrer une image d'un autre jeu.
    ids = {c for q in body.questions for c in (*q.trio, *q.choices)}
    cartes = {
        c.id: c
        for c in await db.scalars(
            select(Card).where(Card.id.in_(ids), Card.game_id == salle.game_id)
        )
    }
    if len(cartes) != len(ids):
        raise HTTPException(400, "Certaines cartes n'appartiennent pas à ce jeu.")

    stockage = get_storage()
    fiches: dict[UUID, dict] = {}
    for c in cartes.values():
        image = await stockage.public_url(c.object_key)
        fiches[c.id] = {
            "id": str(c.id),
            "label": c.label,
            "image_url": image,
            "thumb_url": await stockage.public_url(c.thumb_key) if c.thumb_key else image,
        }

    salle.questions = [
        {
            "trio": [fiches[c] for c in q.trio],
            "roles": q.roles,
            "masked": q.masked,
            "choices": [fiches[c] for c in q.choices],
            "valid": [str(c) for c in q.valid],
            "distance": q.distance,
        }
        for q in body.questions
    ]
    salle.seconds = body.seconds
    salle.phase = "question"
    salle.phase_at = instant + service.COMPTE_A_REBOURS
    salle.question_index = 0
    salle.round += 1
    salle.last_activity = instant

    await db.execute(delete(DuelAnswer).where(DuelAnswer.room_id == salle.id))
    for j in joueurs:
        if j not in presents:
            await db.delete(j)
    await db.commit()

    joueurs = await service.charger_joueurs(db, salle.id)
    return await _etat(db, salle, joueurs, user_id, instant)


# -------------------------------------------------------------
# POST /api/duels/{code}/answer
# -------------------------------------------------------------
@router.post(
    "/{code}/answer",
    response_model=DuelStateOut,
    summary="Repond a la question en cours (membre de la salle)",
)
async def repondre(code: str, body: DuelAnswerIn, db: Db, user: Joueur) -> DuelStateOut:
    user_id = user.id
    salle, joueurs, moi = await _salle_et_moi(db, code, user_id, verrou=True)
    instant = service.maintenant()
    moi.last_seen = instant
    moi.has_left = False
    salle.last_activity = instant
    await db.flush()
    salle = await service.avancer(db, salle, joueurs, instant)

    # Reponse hors delai, ou a une question deja passee : on ne punit
    # pas, on renvoie simplement l'etat a jour.
    if (
        salle.phase == "question"
        and instant >= salle.phase_at
        and salle.round == body.round
        and salle.question_index == body.question
    ):
        q = salle.questions[salle.question_index]
        if str(body.card_id) not in {c["id"] for c in q["choices"]}:
            raise HTTPException(400, "Cette carte ne fait pas partie des choix.")
        juste = str(body.card_id) in q["valid"]
        fin = salle.phase_at + timedelta(seconds=salle.seconds)
        points = service.calculer_points(fin - instant, salle.seconds) if juste else 0
        # La premiere reponse compte : un double appui ne change rien.
        await db.execute(
            insert(DuelAnswer)
            .values(room_id=salle.id, user_id=user_id,
                    question_index=salle.question_index, card_id=body.card_id,
                    is_correct=juste, points=points)
            .on_conflict_do_nothing()
        )
        salle = await service.avancer(db, salle, joueurs, instant)

    await db.commit()
    return await _etat(db, salle, joueurs, user_id, instant)


# -------------------------------------------------------------
# POST /api/duels/{code}/leave
# -------------------------------------------------------------
@router.post(
    "/{code}/leave",
    status_code=204,
    summary="Quitte la salle (membre de la salle)",
    description="Hors partie, le depart du createur ferme la salle.",
)
async def quitter(code: str, db: Db, user: Joueur) -> None:
    user_id = user.id
    salle = await service.charger_salle(db, code, verrou=True)
    if salle is None:
        return
    if salle.host_id == user_id and salle.phase in ("lobby", "finished"):
        await db.delete(salle)
    else:
        moi = await db.get(DuelPlayer, (salle.id, user_id))
        if moi is not None:
            moi.has_left = True
    await db.commit()
