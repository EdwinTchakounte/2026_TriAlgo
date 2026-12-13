# =============================================================
# FICHIER : app/mail/desabonnement.py
# ROLE    : Signer et verifier les liens « se desabonner »
# =============================================================
#
# Le lien de desabonnement doit marcher SANS connexion : on le clique
# depuis sa messagerie, souvent sur un autre appareil que celui du
# jeu. Il porte donc l'identifiant du compte, et une SIGNATURE qui
# empeche de desabonner quelqu'un d'autre en changeant l'identifiant.
#
# HMAC-SHA256 sur JWT_SECRET, deja secret et deja obligatoire en
# production. Le prefixe « desabonnement: » separe ce domaine de tout
# autre usage du meme secret : une signature fabriquee ici ne vaut
# rien ailleurs, et inversement.
#
# Pas d'expiration : un courriel vieux d'un an doit encore permettre
# de se desabonner. Le pire qu'un lien vole permette est de couper
# les notifications de son proprietaire, ce qu'il voulait faire.
# =============================================================

import hashlib
import hmac
from uuid import UUID

from ..config import settings


def signature(user_id: UUID | str) -> str:
    message = f"desabonnement:{user_id}".encode()
    return hmac.new(settings.JWT_SECRET.encode(), message, hashlib.sha256).hexdigest()[:32]


def signature_valide(user_id: str, sig: str) -> bool:
    # compare_digest : comparaison en temps constant, pour qu'on ne
    # puisse pas deviner la signature caractere par caractere en
    # mesurant le temps de reponse.
    return hmac.compare_digest(signature(user_id), sig)


def url_desabonnement(user_id: UUID | str) -> str:
    return (
        f"{settings.PUBLIC_BASE_URL.rstrip('/')}/desabonnement"
        f"?u={user_id}&s={signature(user_id)}"
    )
