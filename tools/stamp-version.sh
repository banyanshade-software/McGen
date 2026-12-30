#!/bin/sh
# Phase de compilation de McGen : numéro de build et date dans l'Info.plist du produit.
#  - CFBundleVersion = nombre de commits de la branche, +1 si des fichiers suivis sont modifiés
#    (la compilation d'une fonctionnalité en cours porte le numéro qu'aura son commit) ;
#  - MGBuildDate = date de la compilation (AAAA-MM-JJ), MGBuildCommit = commit court.
# Sans git (archive des sources) : numéro de CURRENT_PROJECT_VERSION.
set -e
PLIST="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
[ -f "$PLIST" ] || { echo "stamp-version : $PLIST introuvable" >&2; exit 0; }
BUILD="${CURRENT_PROJECT_VERSION:-1}"
COMMIT=""
if cd "${SRCROOT}" && git rev-parse --git-dir >/dev/null 2>&1; then
  BUILD=$(git rev-list --count HEAD)
  COMMIT=$(git rev-parse --short HEAD)
  if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    BUILD=$((BUILD + 1))
    COMMIT="${COMMIT}+"
  fi
fi
DATE=$(date +%Y-%m-%d)
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$PLIST"
/usr/libexec/PlistBuddy -c "Delete :MGBuildDate" "$PLIST" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :MGBuildDate string $DATE" "$PLIST"
/usr/libexec/PlistBuddy -c "Delete :MGBuildCommit" "$PLIST" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :MGBuildCommit string $COMMIT" "$PLIST"
echo "McGen build $BUILD ($COMMIT) du $DATE"
