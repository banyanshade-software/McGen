#!/bin/zsh
# Banc de compatibilité du moteur d'écriture (L1.1) :
#  0. Gramps analyse les dates de Fixtures/dates/inputs.json (en français) : référence de
#     l'analyseur de dates de McGen (Fixtures/dates/gramps-fr.json).
#  1. Gramps exécute les actions de Fixtures/bench/actions.json sur une copie de la base « cases » :
#     le résultat est enregistré dans Fixtures/bench/gramps (référence des tests de McGen).
#  2. Si McGen a produit sa propre base pour les mêmes actions (test MGCompatibilityBenchTests,
#     avec MCGEN_BENCH_OUT), l'outil « Vérifier et réparer » de Gramps l'examine.
#
# Usage : Fixtures/make-bench.sh [chemin de Gramps.app]
set -euo pipefail

HERE=${0:A:h}
GRAMPS_APP=${1:-/Applications/Gramps.app}
GRAMPS="$GRAMPS_APP/Contents/MacOS/Gramps"
[[ -x $GRAMPS ]] || { echo "Gramps introuvable : $GRAMPS" >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export GRAMPSHOME=$TMP LANG=fr_FR.UTF-8 LANGUAGE=fr
mkdir -p "$TMP/gramps/gramps60/plugins/mcgen_bench" "$TMP/gramps/grampsdb"
cp "$HERE/../tools/gramps-oracle/"mcgen_bench*.py "$TMP/gramps/gramps60/plugins/mcgen_bench/"

# 1. Référence Gramps.
cp -R "$HERE/db/cases" "$TMP/gramps/grampsdb/bench"
echo bench > "$TMP/gramps/grampsdb/bench/name.txt"
cp "$HERE/bench/actions.json" "$TMP/actions.json"
MCGEN_DATES_IN="$HERE/dates/inputs.json" MCGEN_DATES_OUT="$HERE/dates/gramps-fr.json" \
MCGEN_BENCH_FILES="$HERE/bench" MCGEN_BENCH_ACTIONS="$TMP/actions.json" "$GRAMPS" -y -O bench -a tool -p name=mcgen_bench >"$TMP/bench.log" 2>&1 || { cat "$TMP/bench.log" >&2; exit 1; }
if [[ -f "$TMP/actions.json.error" ]]; then echo "échec d'une action dans Gramps :" >&2; cat "$TMP/actions.json.error" >&2; exit 1; fi
rm -rf "$HERE/bench/gramps"
mkdir -p "$HERE/bench/gramps"
cp "$TMP/gramps/grampsdb/bench/"{sqlite.db,name.txt,database.txt} "$HERE/bench/gramps/"
echo "référence Gramps : $(sqlite3 "$HERE/bench/gramps/sqlite.db" 'select count(*) from person') personnes"

# 2. Vérification par Gramps de la base produite par McGen.
OUT="$TMP/mcgen"
(cd "$HERE/.." && TEST_RUNNER_MCGEN_BENCH_OUT="$OUT" xcodebuild test -project McGen.xcodeproj -scheme McGen \
    -only-testing:McGenCoreTests/MGCompatibilityBenchTests -derivedDataPath "$TMP/dd" >"$TMP/xc.log" 2>&1) \
  || { grep -E "error: |TEST FAILED" "$TMP/xc.log" | grep -v -- "-Werror" | cut -c1-400 | head -20 >&2; exit 1; }
if [[ -f "$OUT/sqlite.db" ]]; then
  cp -R "$OUT" "$TMP/gramps/grampsdb/mcgen"
  echo mcgen > "$TMP/gramps/grampsdb/mcgen/name.txt"
  echo "vérification Gramps de la base McGen :"
  "$GRAMPS" -y -O mcgen -a tool -p name=check 2>&1 | grep -v "^Ouverture\|^Action\|^Utilisation\|^Nettoyage\|^$" | sed "s/^/    /"
fi
