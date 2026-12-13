#!/usr/bin/env bash
# =============================================================
# FICHIER : playstore/construire-aab.sh
# ROLE    : Construire le paquet a televerser sur Google Play
# =============================================================
#
# GOOGLE PLAY N'ACCEPTE PLUS D'APK
# --------------------------------
# Une nouvelle application se publie en Android App Bundle (.aab).
# Google en tire lui-meme un APK par type d'appareil (telephone,
# TV, architecture du processeur). L'APK de mixalgo.com reste a
# construire a part (flutter build apk) pour le telechargement direct.
#
# CE QUE LE SCRIPT VERIFIE AVANT DE CONSTRUIRE
# --------------------------------------------
#   1. android/key.properties existe. Sans lui, Gradle signe avec la
#      cle de DEBUG (simple avertissement) et la Play Console refuse
#      le paquet... ou pire, l'accepte comme premiere version : la cle
#      de debug deviendrait alors la cle d'envoi de l'app.
#   2. La version de pubspec.yaml est affichee : le versionCode (le
#      nombre apres le +) doit etre STRICTEMENT superieur a celui de
#      tout paquet deja envoye, et a celui de l'APK distribue sur
#      mixalgo.com si on veut que Play puisse le mettre a jour.
#
# Usage (depuis la racine du depot) :
#     ./playstore/construire-aab.sh
# =============================================================

set -euo pipefail
cd "$(dirname "$0")/../trialgo"

if [ ! -f android/key.properties ]; then
  echo "ERREUR : trialgo/android/key.properties absent." >&2
  echo "Voir trialgo/android/key.properties.example. Sans cle de signature," >&2
  echo "le paquet serait signe en debug, inutilisable sur Google Play." >&2
  exit 1
fi

VERSION=$(grep -E '^version:' pubspec.yaml | awk '{print $2}')
echo "==> Version : ${VERSION}  (nom+versionCode)"
echo "    Le versionCode doit depasser celui de tout envoi precedent."

# -t est OBLIGATOIRE : l'app joueur n'a pas de lib/main.dart.
# L'URL de production est le defaut en release (ApiConfig).
flutter build appbundle --release -t lib/main_wireframe.dart

AAB=build/app/outputs/bundle/release/app-release.aab
echo
echo "==> Signature du paquet"
# jarsigner sait lire un .aab (c'est un zip signe comme un jar).
if jarsigner -verify "$AAB" >/dev/null 2>&1; then
  keytool -printcert -jarfile "$AAB" | grep -E 'Owner|SHA256:' | head -2
else
  echo "ERREUR : paquet non signe ou signature invalide." >&2
  exit 1
fi
if keytool -printcert -jarfile "$AAB" | grep -q 'CN=Android Debug'; then
  echo "ERREUR : signe avec la cle de DEBUG. Verifier key.properties." >&2
  exit 1
fi

echo
echo "==> Pret : trialgo/${AAB}  ($(du -h "$AAB" | cut -f1))"
echo "    A televerser dans Play Console > Tests > Test interne (ou Production)."
