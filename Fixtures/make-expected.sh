#!/bin/zsh
# Fait calculer par Gramps lui-même les textes qu'il affiche (dates dans les 9 formats,
# noms dans tous les formats, lieux) pour chaque base de Fixtures/db, en français.
# Résultat : Fixtures/expected/<base>.json, référence des tests de MGDisplayFormatter.
#
# Usage : Fixtures/make-expected.sh [chemin de Gramps.app]
# GRAMPSHOME temporaire : ni la configuration ni les bases de l'utilisateur ne sont lues.
set -euo pipefail

HERE=${0:A:h}
GRAMPS_APP=${1:-/Applications/Gramps.app}
GRAMPS="$GRAMPS_APP/Contents/MacOS/Gramps"
[[ -x $GRAMPS ]] || { echo "Gramps introuvable : $GRAMPS" >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export GRAMPSHOME=$TMP LANG=fr_FR.UTF-8 LANGUAGE=fr
mkdir -p "$TMP/gramps/gramps60/plugins/mcgen_oracle" "$TMP/gramps/grampsdb" "$HERE/expected"
cp "$HERE/../tools/gramps-oracle/"mcgen_oracle*.py "$TMP/gramps/gramps60/plugins/mcgen_oracle/"

for t in cases data example; do
  cp -R "$HERE/db/$t" "$TMP/gramps/grampsdb/$t"
  MCGEN_ORACLE_OUT="$HERE/expected/$t.json" "$GRAMPS" -y -O "$t" -a tool -p name=mcgen_oracle >"$TMP/$t.log" 2>&1 || true
  [[ -s "$HERE/expected/$t.json" ]] || { echo "$t : échec" >&2; cat "$TMP/$t.log" >&2; exit 1; }
  echo "$t : $(grep -c '"date"' "$HERE/expected/$t.json") dates"
done
