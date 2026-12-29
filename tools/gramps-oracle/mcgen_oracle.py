"""Exporte en JSON les affichages de Gramps (fichier : $MCGEN_ORACLE_OUT)."""
import json
import os

from gramps.gui.plug import tool
from gramps.gen.datehandler import displayer as date_displayer
from gramps.gen.display.name import displayer as name_displayer
from gramps.gen.display.place import displayer as place_displayer

DATE_FORMATS = range(9)


class McGenOracle(tool.Tool):
    def __init__(self, dbstate, user, options_class, name, callback=None):
        tool.Tool.__init__(self, dbstate, options_class, name)
        db = self.db
        name_displayer.set_name_format(db.name_formats)
        name_formats = [num for (num, *_rest) in name_displayer.get_name_format()]

        def dates(date):
            out = []
            saved = date_displayer.format
            for fmt in DATE_FORMATS:
                date_displayer.set_format(fmt)
                out.append(date_displayer.display(date))
            date_displayer.set_format(saved)
            return out

        result = {"date_formats": list(DATE_FORMATS), "name_formats": name_formats,
                  "events": {}, "citations": {}, "persons": {}, "places": {}}
        for event in db.iter_events():
            result["events"][event.handle] = {
                "date": dates(event.get_date_object()),
                "place": place_displayer.display_event(db, event),
            }
        for citation in db.iter_citations():
            result["citations"][citation.handle] = {"date": dates(citation.get_date_object())}
        for person in db.iter_people():
            entry = {"default": name_displayer.display(person),
                     "formats": {str(n): name_displayer.display_format(person, n) for n in name_formats},
                     "names": [name_displayer.display_name(n) for n in person.get_alternate_names()],
                     "sort": name_displayer.sorted(person)}
            result["persons"][person.handle] = entry
        for place in db.iter_places():
            result["places"][place.handle] = place_displayer.display(db, place)

        dd = date_displayer
        tr = dd._
        result["strings"] = {
            "long_months": [str(m) for m in dd.long_months],
            "short_months": [str(m) for m in dd.short_months],
            "french": list(dd.french), "hebrew": list(dd.hebrew),
            "persian": list(dd.persian), "islamic": list(dd.islamic),
            "modifiers": list(dd._mod_str), "qualifiers": list(dd._qual_str),
            "calendars": list(dd.calendar), "newyear": list(dd.newyear),
            "dhformat": dd.dhformat, "bce": dd._bce_str,
            "templates": {k: tr(k) for k in [
                "{date_quality}{noncompound_modifier}{date}{nonstd_calendar_and_ny}",
                "{date_quality}from {date_start} to {date_stop}{nonstd_calendar_and_ny}",
                "{date_quality}between {date_start} and {date_stop}{nonstd_calendar_and_ny}",
                "{long_month} {day:d}, {year}", "{short_month} {day:d}, {year}",
                "{day:d} {long_month} {year}", "{day:d} {short_month} {year}"]},
            "inflected": hasattr(dd.long_months[1], "forms"),
        }
        from gramps.gen.const import GRAMPS_LOCALE as glocale
        _ = glocale.translation.sgettext
        result["strings"]["name_keywords"] = {
            "t": _("title", "Person"), "f": _("given"), "l": _("surname"), "s": _("suffix"),
            "c": _("call", "Name"), "x": _("common", "Name"), "i": _("initials"),
            "m": _("primary", "Name"), "0m": _("primary[pre]"), "1m": _("primary[sur]"),
            "2m": _("primary[con]"), "y": _("patronymic"), "0y": _("patronymic[pre]"),
            "1y": _("patronymic[sur]"), "2y": _("patronymic[con]"), "o": _("notpatronymic"),
            "r": _("rest", "Remaining names"), "p": _("prefix"), "q": _("rawsurnames"),
            "n": _("nickname"), "g": _("familynick")}
        result["strings"]["comma"] = glocale.translation.gettext(",")
        with open(os.environ["MCGEN_ORACLE_OUT"], "w", encoding="utf-8") as f:
            json.dump(result, f, ensure_ascii=False, indent=1, sort_keys=True)


class McGenOracleOptions(tool.ToolOptions):
    def __init__(self, name, person_id=None):
        tool.ToolOptions.__init__(self, name, person_id)
