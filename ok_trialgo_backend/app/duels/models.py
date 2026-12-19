# =============================================================
# FICHIER : app/duels/models.py
# ROLE    : Tables des duels en reseau (salle, joueurs, reponses)
# =============================================================
#
# Une SALLE est ephemere : elle vit le temps d'une soiree, puis la
# purge l'efface (cf. service.purger_salles_inactives). Rien de ce
# qui s'y passe ne touche user_games : ni vie perdue, ni niveau
# gagne, ni score ajoute.
#
# Les questions tiennent dans un document JSONB : elles sont ecrites
# d'un bloc au depart et relues d'un bloc, jamais interrogees une
# par une.
# =============================================================

import uuid
from datetime import datetime

from sqlalchemy import Boolean, DateTime, ForeignKey, Integer, String
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column
from sqlalchemy.sql import func

from ..db import Base


class DuelRoom(Base):
    __tablename__ = "duel_rooms"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    code: Mapped[str] = mapped_column(String(8), unique=True, nullable=False)
    game_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("games.id", ondelete="CASCADE"), nullable=False
    )
    host_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    difficulty: Mapped[str] = mapped_column(String(12), nullable=False)
    # lobby | question | reveal | finished
    phase: Mapped[str] = mapped_column(String(12), nullable=False, default="lobby")
    # Debut de la phase. Pour la premiere question il est dans le
    # FUTUR : c'est le compte a rebours de depart.
    phase_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    # Change a chaque depart : distingue une revanche de la partie finie.
    round: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    question_index: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    seconds: Mapped[int] = mapped_column(Integer, nullable=False, default=30)
    questions: Mapped[list] = mapped_column(JSONB, nullable=False, default=list)
    last_activity: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False, index=True
    )


class DuelPlayer(Base):
    __tablename__ = "duel_players"

    room_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("duel_rooms.id", ondelete="CASCADE"),
        primary_key=True,
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    # Place 1..3 : identifie le joueur aux yeux des autres, sans
    # jamais exposer son compte.
    seat: Mapped[int] = mapped_column(Integer, nullable=False)
    name: Mapped[str] = mapped_column(String(20), nullable=False)
    has_left: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    last_seen: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )


class DuelAnswer(Base):
    __tablename__ = "duel_answers"

    room_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("duel_rooms.id", ondelete="CASCADE"),
        primary_key=True,
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    question_index: Mapped[int] = mapped_column(Integer, primary_key=True)
    card_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    is_correct: Mapped[bool] = mapped_column(Boolean, nullable=False)
    points: Mapped[int] = mapped_column(Integer, nullable=False)
