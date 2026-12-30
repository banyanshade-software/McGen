#!/bin/zsh
# Banc de compatibilité du moteur d'écriture (L1.1) :
#  0. Gramps analyse les dates de Fixtures/dates/inputs.json (en français) : référence de
#     l'analyseur de dates de McGen (Fixtures/dates/gramps-fr.json).
#  1. Gramps exécute les actions de Fixtures/bench/actions.json sur une copie de la base « cases » :
#     le résultat est enregistré dans Fixtures/bench/gramps (référence des tests de McGen).
#  2. Si McGen a produit sa propre base pour les mêmes actions (test MGCompatibilityBenchTests,
#     avec MCGEN_BENCH_OUT), l'outil « Vérifier et réparer » de Gramps l'examine.
#  3. (L1.5) Gramps ouvre et vérifie une base vide créée par McGen, et relit le gramps.ini qu'il
#     a écrit puis que McGen a modifié (MGTreeCreationTests).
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
MCGEN_CONFIG_SAVE=1 MCGEN_DATES_IN="$HERE/dates/inputs.json" MCGEN_DATES_OUT="$HERE/dates/gramps-fr.json" \
MCGEN_BENCH_FILES="$HERE/bench" MCGEN_BENCH_ACTIONS="$TMP/actions.json" "$GRAMPS" -y -O bench -a tool -p name=mcgen_bench >"$TMP/bench.log" 2>&1 || { cat "$TMP/bench.log" >&2; exit 1; }
if [[ -f "$TMP/actions.json.error" ]]; then echo "échec d'une action dans Gramps :" >&2; cat "$TMP/actions.json.error" >&2; exit 1; fi
rm -rf "$HERE/bench/gramps"
mkdir -p "$HERE/bench/gramps"
cp "$TMP/gramps/grampsdb/bench/"{sqlite.db,name.txt,database.txt} "$HERE/bench/gramps/"
echo "référence Gramps : $(sqlite3 "$HERE/bench/gramps/sqlite.db" 'select count(*) from person') personnes"

# 2. Vérification par Gramps de la base produite par McGen.
OUT="$TMP/mcgen"
INI="$TMP/gramps/gramps60/gramps.ini"
[[ -f $INI ]] || { echo "Gramps n'a pas écrit $INI" >&2; exit 1; }
(cd "$HERE/.." && TEST_RUNNER_MCGEN_BENCH_OUT="$OUT" TEST_RUNNER_MCGEN_NEWBASE_OUT="$TMP/newbase" TEST_RUNNER_MCGEN_CONFIG_OUT="$INI" \
    xcodebuild test -project McGen.xcodeproj -scheme McGen \
    -only-testing:McGenCoreTests/MGCompatibilityBenchTests -only-testing:McGenCoreTests/MGTreeCreationTests \
    -derivedDataPath "$TMP/dd" >"$TMP/xc.log" 2>&1) \
  || { grep -E "error: |TEST FAILED" "$TMP/xc.log" | grep -v -- "-Werror" | cut -c1-400 | head -20 >&2; exit 1; }
if [[ -f "$OUT/sqlite.db" ]]; then
  cp -R "$OUT" "$TMP/gramps/grampsdb/mcgen"
  echo mcgen > "$TMP/gramps/grampsdb/mcgen/name.txt"
  echo "vérification Gramps de la base McGen :"
  "$GRAMPS" -y -O mcgen -a tool -p name=check 2>&1 | grep -v "^Ouverture\|^Action\|^Utilisation\|^Nettoyage\|^$" | sed "s/^/    /"
fi

# 3. Base vide créée par McGen, et gramps.ini modifié par McGen, relus par Gramps.
if [[ -f "$TMP/newbase/sqlite.db" ]]; then
  cp -R "$TMP/newbase" "$TMP/gramps/grampsdb/newbase"
  echo "vérification Gramps d'une base vide créée par McGen :"
  "$GRAMPS" -y -O "Ma base" -a tool -p name=check 2>&1 | grep -v "^Ouverture\|^Action\|^Utilisation\|^Nettoyage\|^$" | sed "s/^/    /"
fi
echo '[]' > "$TMP/none.json"
KEYS="preferences.date-format,preferences.name-format,behavior.addmedia-relative-path,behavior.addmedia-image-dir,researcher.researcher-name,preferences.iprefix"
MCGEN_CONFIG_DUMP="$TMP/config.json" MCGEN_CONFIG_KEYS="$KEYS" MCGEN_BENCH_ACTIONS="$TMP/none.json" \
  "$GRAMPS" -y -O bench -a tool -p name=mcgen_bench >"$TMP/config.log" 2>&1 || { cat "$TMP/config.log" >&2; exit 1; }
python3 - "$TMP/config.json" <<'PY'
import json, sys
got = json.load(open(sys.argv[1]))
want = {"preferences.date-format": 2, "preferences.name-format": 2, "behavior.addmedia-relative-path": True,
        "behavior.addmedia-image-dir": "/Users/exemple/Généalogie/l'été", "researcher.researcher-name": 'Chercheur "Fictif"',
        "preferences.iprefix": "I%04d"}
bad = {k: (got.get(k), v) for k, v in want.items() if got.get(k) != v}
print("gramps.ini modifié par McGen, relu par Gramps :", "identique" if not bad else bad)
sys.exit(1 if bad else 0)
PY
