#!/bin/zsh
# Fait exporter par Gramps les modèles JSON de ses classes (ordre des clés, objet vide), puis
# génère McGenCore/MGGrampsTemplatesData.m, utilisé par McGen pour créer et enregistrer des
# objets exactement comme Gramps.
#
# Usage : Fixtures/make-templates.sh [chemin de Gramps.app]
set -euo pipefail

HERE=${0:A:h}
GRAMPS_APP=${1:-/Applications/Gramps.app}
GRAMPS="$GRAMPS_APP/Contents/MacOS/Gramps"
[[ -x $GRAMPS ]] || { echo "Gramps introuvable : $GRAMPS" >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export GRAMPSHOME=$TMP
mkdir -p "$TMP/gramps/gramps60/plugins/mcgen_templates" "$TMP/gramps/grampsdb"
cp "$HERE/../tools/gramps-oracle/"mcgen_templates*.py "$TMP/gramps/gramps60/plugins/mcgen_templates/"
cp -R "$HERE/db/cases" "$TMP/gramps/grampsdb/cases"
OUT="$HERE/expected/templates.json"
MCGEN_TEMPLATES_OUT="$OUT" "$GRAMPS" -y -O cases -a tool -p name=mcgen_templates >"$TMP/log" 2>&1 || true
[[ -s "$OUT" ]] || { echo "échec" >&2; cat "$TMP/log" >&2; exit 1; }

python3 - "$OUT" "$HERE/../McGenCore/MGGrampsTemplatesData.m" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
text = json.dumps(data, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
lit = text.replace("\\", "\\\\").replace('"', '\\"')
with open(sys.argv[2], "w", encoding="utf-8") as f:
    f.write("//\n//  MGGrampsTemplatesData.m\n//  McGenCore\n//\n")
    f.write("//  Généré par Fixtures/make-templates.sh à partir de Gramps : ne pas modifier.\n//\n\n")
    f.write('#import <Foundation/Foundation.h>\n\n')
    f.write("NSString *const MGGrampsTemplatesJSON = @\"" + lit + "\";\n")
print(f"{len(data)} classes")
PY
