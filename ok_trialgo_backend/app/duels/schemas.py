# =============================================================
# FICHIER : app/duels/schemas.py
# ROLE    : Formes JSON des duels
# =============================================================

from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, model_validator

Nom = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=20)]
Difficulte = Literal["facile", "moyen", "difficile"]


class _Entree(BaseModel):
    model_config = ConfigDict(extra="forbid")


class DuelCreateIn(_Entree):
    game_id: UUID
    name: Nom
    difficulty: Difficulte = "facile"


class DuelJoinIn(_Entree):
    name: Nom


class DuelQuestionIn(_Entree):
    """Une question fabriquee par l'app du createur (meme generateur
    que le solo : variete des cartes et pieges equitables)."""

    trio: list[UUID] = Field(min_length=3, max_length=3)
    roles: list[Annotated[int, Field(ge=0, le=2)]] = Field(min_length=3, max_length=3)
    masked: int = Field(ge=0, le=2)
    choices: list[UUID] = Field(min_length=3, max_length=6)
    valid: list[UUID] = Field(min_length=1, max_length=6)
    distance: int = Field(ge=1, le=5)

    @model_validator(mode="after")
    def _coherente(self) -> "DuelQuestionIn":
        choix = set(self.choices)
        if len(set(self.trio)) != 3 or len(choix) != len(self.choices):
            raise ValueError("cartes en double")
        if self.trio[self.masked] not in self.valid or not set(self.valid) <= choix:
            raise ValueError("la bonne réponse doit figurer parmi les choix")
        visibles = {c for i, c in enumerate(self.trio) if i != self.masked}
        if visibles & choix:
            raise ValueError("une carte visible figure parmi les choix")
        return self


class DuelStartIn(_Entree):
    seconds: int = Field(ge=10, le=60)
    questions: list[DuelQuestionIn] = Field(min_length=3, max_length=20)


class DuelAnswerIn(_Entree):
    round: int = Field(ge=1)
    question: int = Field(ge=0)
    card_id: UUID


class DuelCardOut(BaseModel):
    id: UUID
    label: str
    image_url: str
    thumb_url: str


class DuelImageOut(BaseModel):
    image_url: str
    thumb_url: str


class DuelPlayerOut(BaseModel):
    seat: int
    name: str
    is_me: bool
    is_host: bool
    online: bool
    score: int
    correct: int
    # A-t-il repondu a la question en cours ? (sans dire quoi)
    answered: bool
    # Renseignes a la revelation seulement.
    gained: int | None = None
    was_correct: bool | None = None


class DuelQuestionOut(BaseModel):
    number: int
    total: int
    distance: int
    roles: list[int]
    masked: int
    # La place masquee vaut null tant que la reponse n'est pas revelee.
    trio: list[DuelCardOut | None]
    choices: list[DuelCardOut]
    my_choice: UUID | None
    valid: list[UUID] | None


class DuelStateOut(BaseModel):
    code: str
    game_name: str
    difficulty: Difficulte
    phase: Literal["lobby", "countdown", "question", "reveal", "finished"]
    round: int
    seconds: int
    # Temps restant avant la fin de la phase, calcule par le serveur :
    # l'horloge de l'appareil n'intervient jamais.
    remaining_ms: int
    max_players: int
    players: list[DuelPlayerOut]
    question: DuelQuestionOut | None = None
    # Au compte a rebours : les images de la partie, celles de la
    # premiere question d'abord. L'appareil choisit la taille utile.
    preload: list[DuelImageOut] = Field(default_factory=list)
