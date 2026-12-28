#!/usr/bin/env python3
"""
Génère McGenCore/MGGrampsEnums.m à partir des sources de Gramps (gen/lib/*type.py)
et de leur traduction française (gramps.mo).

Usage : python3 -I tools/gen-enums.py [/Applications/Gramps.app] > McGenCore/MGGrampsEnums.m
Les sources de Gramps sont analysées (ast), jamais importées ni exécutées.
"""
import ast, gettext, os, sys

app = sys.argv[1] if len(sys.argv) > 1 else "/Applications/Gramps.app"
res = os.path.join(app, "Contents/Resources")
lib = os.path.join(res, "lib/python3.13/site-packages/gramps/gen/lib")
mo = os.path.join(res, "share/locale/fr/LC_MESSAGES/gramps.mo")
with open(mo, "rb") as f:
    fr = gettext.GNUTranslations(f)

FILES = ["eventtype", "eventroletype", "notetype", "familyreltype", "childreftype",
         "nametype", "nameorigintype", "placetype", "repotype", "srcmediatype",
         "attrtype", "srcattrtype", "urltype"]

def strip_ctx(s):
    return s.split("|", 1)[1] if "|" in s else s

def objc(s):
    return '@"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'

out = []
for name in FILES:
    tree = ast.parse(open(os.path.join(lib, name + ".py"), encoding="utf8").read())
    for cls in [n for n in tree.body if isinstance(n, ast.ClassDef)]:
        consts, lists, datamap = {}, {}, None
        for st in cls.body:
            if isinstance(st, ast.Assign) and len(st.targets) == 1 and isinstance(st.targets[0], ast.Name):
                tname = st.targets[0].id
                try:
                    val = ast.literal_eval(st.value)
                    if isinstance(val, int):
                        consts[tname] = val
                except Exception:
                    pass
                if isinstance(st.value, (ast.List, ast.BinOp, ast.ListComp)):
                    lists[tname] = st.value
                if tname == "_DATAMAP":
                    datamap = st.value
        if datamap is None:
            continue
        def elements(node):
            if isinstance(node, ast.List):
                return node.elts
            if isinstance(node, ast.BinOp):
                return elements(node.left) + elements(node.right)
            if isinstance(node, ast.Name):
                return elements(lists[node.id])
            if isinstance(node, ast.ListComp):   # [(b[0], _(b[1]), b[2]) for b in _BASEMAP]
                return elements(node.generators[0].iter)
            raise ValueError(ast.dump(node))
        rows = []
        for elt in elements(datamap):
            key, trans, eng = elt.elts
            v = consts[key.id] if isinstance(key, ast.Name) else ast.literal_eval(key)
            if isinstance(trans, ast.Call):
                msgid = trans.args[0].value
                ctx = trans.args[1].value if len(trans.args) == 2 else None
            else:
                msgid, ctx = ast.literal_eval(trans), None
            if not msgid:        # gettext("") renvoie l'en-tête du catalogue
                french = ""
            else:
                french = strip_ctx(fr.pgettext(ctx, msgid) if ctx else fr.gettext(msgid))
            rows.append((v, ast.literal_eval(eng), french))
        out.append((cls.name, consts.get("_CUSTOM", 0), rows))

print("// Fichier généré par tools/gen-enums.py à partir de Gramps — ne pas modifier à la main.")
print('#import "MGGrampsEnums.h"\n')
print("NSDictionary<NSString *, NSDictionary<NSNumber *, NSArray<NSString *> *> *> *MGGrampsEnumTables(void)")
print("{")
print("    static NSDictionary *tables;")
print("    static dispatch_once_t once;")
print("    dispatch_once(&once, ^{")
print("        tables = @{")
for cname, custom, rows in out:
    print(f"            @\"{cname}\": @{{")
    for v, eng, french in rows:
        print(f"                @({v}): @[{objc(eng)}, {objc(french)}],")
    print("            },")
print("        };")
print("    });")
print("    return tables;")
print("}")
