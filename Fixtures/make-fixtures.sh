#!/bin/zsh
# Régénère les bases Gramps de test à partir des fichiers XML de Fixtures/sources,
# en les important avec Gramps lui-même (la base produite est donc exactement celle de Gramps).
#
# Usage : Fixtures/make-fixtures.sh [chemin de Gramps.app]
# Ne touche pas à la configuration Gramps de l'utilisateur (GRAMPSHOME temporaire).
set -euo pipefail

HERE=${0:A:h}
GRAMPS_APP=${1:-/Applications/Gramps.app}
GRAMPS="$GRAMPS_APP/Contents/MacOS/Gramps"
EXAMPLES="$GRAMPS_APP/Contents/Resources/share/doc/gramps/example/gramps"

[[ -x $GRAMPS ]] || { echo "Gramps introuvable : $GRAMPS" >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export GRAMPSHOME=$TMP

import_tree() {   # $1 = nom de l'arbre, $2 = fichier .gramps
  local name=$1 src=$2
  "$GRAMPS" -y -C "$name" -i "$src" >/dev/null 2>&1
  local dir
  dir=$(grep -lx "$name" "$TMP"/gramps/grampsdb/*/name.txt | head -1)
  dir=${dir:h}
  rm -rf "$HERE/db/$name"
  mkdir -p "$HERE/db/$name"
  cp "$dir"/{sqlite.db,name.txt,database.txt} "$HERE/db/$name/"
  echo "$name : $(sqlite3 "$HERE/db/$name/sqlite.db" 'select count(*) from person') personnes"
}

import_tree cases   "$HERE/sources/cases.gramps"
import_tree data    "$EXAMPLES/data.gramps"
import_tree example "$EXAMPLES/example.gramps"

# Vérification par Gramps (outil « Vérifier et réparer »). Les médias à chemin relatif
# ne sont pas trouvés depuis le GRAMPSHOME temporaire : ce message est attendu.
for t in cases data example; do
  echo "$t : vérification Gramps :"
  "$GRAMPS" -y -O "$t" -a tool -p name=check 2>&1 | grep -v "^Ouverture\|^Action\|^Utilisation\|^Nettoyage\|^$" | sed "s/^/    /"
done
