"""duels en reseau : salles, joueurs, reponses

Revision ID: 0012_duels
Revises: 0011_site_content
Create Date: 2026-12-19

Trois tables neuves, aucune table existante modifiee : la migration
est sans effet sur les parties solo, et son retour arriere aussi.
Les salles sont ephemeres (purgees apres quelques heures).
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "0012_duels"
down_revision: Union[str, None] = "0011_site_content"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

UUID = postgresql.UUID(as_uuid=True)


def _instant(nom: str) -> sa.Column:
    return sa.Column(
        nom, sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()
    )


def upgrade() -> None:
    op.create_table(
        "duel_rooms",
        sa.Column("id", UUID, primary_key=True),
        sa.Column("code", sa.String(8), nullable=False, unique=True),
        sa.Column("game_id", UUID,
                  sa.ForeignKey("games.id", ondelete="CASCADE"), nullable=False),
        sa.Column("host_id", UUID,
                  sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("difficulty", sa.String(12), nullable=False),
        sa.Column("phase", sa.String(12), nullable=False, server_default="lobby"),
        _instant("phase_at"),
        sa.Column("round", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("question_index", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("seconds", sa.Integer(), nullable=False, server_default="30"),
        sa.Column("questions", postgresql.JSONB(), nullable=False,
                  server_default=sa.text("'[]'::jsonb")),
        _instant("last_activity"),
        sa.CheckConstraint(
            "phase IN ('lobby','question','reveal','finished')", name="ck_duel_rooms_phase"
        ),
    )
    op.create_index("ix_duel_rooms_last_activity", "duel_rooms", ["last_activity"])
    op.create_table(
        "duel_players",
        sa.Column("room_id", UUID,
                  sa.ForeignKey("duel_rooms.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("user_id", UUID,
                  sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("seat", sa.Integer(), nullable=False),
        sa.Column("name", sa.String(20), nullable=False),
        sa.Column("has_left", sa.Boolean(), nullable=False, server_default=sa.false()),
        _instant("last_seen"),
        sa.UniqueConstraint("room_id", "seat", name="uq_duel_players_seat"),
        sa.CheckConstraint("seat BETWEEN 1 AND 3", name="ck_duel_players_seat"),
    )
    op.create_table(
        "duel_answers",
        sa.Column("room_id", UUID,
                  sa.ForeignKey("duel_rooms.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("user_id", UUID,
                  sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("question_index", sa.Integer(), primary_key=True),
        sa.Column("card_id", UUID, nullable=False),
        sa.Column("is_correct", sa.Boolean(), nullable=False),
        sa.Column("points", sa.Integer(), nullable=False),
    )


def downgrade() -> None:
    op.drop_table("duel_answers")
    op.drop_table("duel_players")
    op.drop_index("ix_duel_rooms_last_activity", table_name="duel_rooms")
    op.drop_table("duel_rooms")
