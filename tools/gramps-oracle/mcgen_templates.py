"""Exporte en JSON les modèles des classes Gramps (fichier : $MCGEN_TEMPLATES_OUT)."""
import inspect
import json
import os

import orjson
import gramps.gen.lib as lib
from gramps.gen.lib.baseobj import BaseObject
from gramps.gen.lib.grampstype import GrampsType
from gramps.gen.lib.json_utils import object_to_string
from gramps.gui.plug import tool


class McGenTemplates(tool.Tool):
    def __init__(self, dbstate, user, options_class, name, callback=None):
        tool.Tool.__init__(self, dbstate, options_class, name)
        result = {}
        for name, cls in inspect.getmembers(lib, inspect.isclass):
            if not issubclass(cls, (BaseObject, GrampsType)):
                continue
            try:
                obj = cls()
                state = obj.get_object_state()
                string = object_to_string(obj)
            except Exception:
                continue
            entry = {"keys": list(state.keys()), "json": string}
            if issubclass(cls, GrampsType):
                entry["default"] = cls._DEFAULT
                entry["custom"] = cls._CUSTOM
            result[cls.__name__] = entry
        with open(os.environ["MCGEN_TEMPLATES_OUT"], "w", encoding="utf-8") as f:
            json.dump(result, f, ensure_ascii=False, indent=1, sort_keys=True)


class McGenTemplatesOptions(tool.ToolOptions):
    def __init__(self, name, person_id=None):
        tool.ToolOptions.__init__(self, name, person_id)
