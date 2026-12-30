"""Exécute avec Gramps les actions de $MCGEN_BENCH_ACTIONS, une transaction par action."""
import json
import os

from gramps.gen.db import DbTxn
from gramps.gen.lib import (ChildRef, ChildRefType, Citation, Event, EventRef, EventRoleType, EventType,
                            Family, FamilyRelType, Media, MediaRef, Note, NoteType, Person, Place, PlaceName,
                            PlaceRef, PlaceType, RepoRef, Repository, RepositoryType, Source, StyledText, Surname,
                            Tag)
from gramps.gen.mime import get_type
from gramps.gen.utils.file import create_checksum
from gramps.gen.utils.id import create_id
from gramps.gui.plug import tool


class McGenBench(tool.Tool):
    def __init__(self, dbstate, user, options_class, name, callback=None):
        tool.Tool.__init__(self, dbstate, options_class, name)
        db = self.db
        if os.environ.get("MCGEN_CONFIG_SAVE"):
            # gramps.ini tel que Gramps l'écrit (la ligne de commande ne l'enregistre pas).
            from gramps.gen.config import config
            config.save()
        if os.environ.get("MCGEN_CONFIG_DUMP"):
            # Valeurs lues par Gramps dans un gramps.ini modifié par McGen.
            from gramps.gen.config import config
            keys = os.environ["MCGEN_CONFIG_KEYS"].split(",")
            with open(os.environ["MCGEN_CONFIG_DUMP"], "w", encoding="utf-8") as f:
                json.dump({k: config.get(k) for k in keys}, f, ensure_ascii=False)
        if os.environ.get("MCGEN_DATES_IN"):
            self.parse_dates(os.environ["MCGEN_DATES_IN"], os.environ["MCGEN_DATES_OUT"])
        with open(os.environ["MCGEN_BENCH_ACTIONS"], encoding="utf-8") as f:
            actions = json.load(f)
        self.named = {}   # « as » : handles des objets créés, désignés par « $nom » ensuite
        self.files = os.environ.get("MCGEN_BENCH_FILES", "")
        try:
            for action in actions:
                op = action["op"]
                with DbTxn(op, db) as trans:
                    getattr(self, "do_" + op)(db, trans, action)
        except Exception:
            # Une action ratée doit faire échouer le banc (Gramps masque les erreurs des outils).
            import traceback
            traceback.print_exc()
            with open(os.environ["MCGEN_BENCH_ACTIONS"] + ".error", "w", encoding="utf-8") as f:
                f.write(traceback.format_exc())

    @staticmethod
    def date_state(d):
        return {
            "calendar": d.get_calendar(), "modifier": d.get_modifier(), "quality": d.get_quality(),
            "dateval": list(d.dateval), "text": d.get_text(), "sortval": d.get_sort_value(),
            "newyear": d.get_new_year(),
        }

    def parse_dates(self, inp, out):
        # Analyse des dates par Gramps en français : référence de l'analyseur de McGen.
        from gramps.gen.datehandler import parser
        from gramps.gen.lib import Date
        with open(inp, encoding="utf-8") as f:
            texts = json.load(f)
        result = []
        for t in texts:
            d = Date()
            parser.set_date(d, t)
            result.append({"input": t, "date": self.date_state(d)})
        with open(out, "w", encoding="utf-8") as f:
            json.dump(result, f, ensure_ascii=False, indent=1)

    def date_from(self, a):
        from gramps.gen.lib import Date
        from gramps.gen.datehandler import parser
        d = Date()
        if a.get("date_text") is not None:
            parser.set_date(d, a["date_text"])
        elif a.get("date"):
            y, m, dd = a["date"]
            d.set_yr_mon_day(y, m, dd)
        return d

    @staticmethod
    def person(db, gid):
        return db.get_person_from_gramps_id(gid)

    def ref(self, db, kind, value):
        """Handle d'un objet : « $nom » (créé par une action précédente) ou identifiant Gramps."""
        if value is None:
            return None
        if value.startswith("$"):
            return self.named[value[1:]]
        return db.method("get_%s_from_gramps_id", kind)(value).handle

    def name(self, a, handle):
        if a.get("as"):
            self.named[a["as"]] = handle

    @staticmethod
    def event_type(a):
        if a.get("custom"):
            return EventType((EventType.CUSTOM, a["custom"]))
        return EventType(a["type"])

    @staticmethod
    def role(a):
        if a.get("custom_role"):
            return EventRoleType((EventRoleType.CUSTOM, a["custom_role"]))
        return EventRoleType(a["role"])

    # Saisie des faits (L1.3) : comme EditEvent, EditEventRef, EditCitation, EditNote, AddMedia ;
    # l'enregistrement de la personne recalcule les index de naissance et de décès (EditPerson).

    def new_event(self, db, trans, a):
        ev = Event()
        ev.set_gramps_id(db.find_next_event_gramps_id())
        ev.set_type(self.event_type(a))
        ev.set_date_object(self.date_from(a))
        ev.set_description(a.get("description", ""))
        if a.get("place"):
            ev.set_place_handle(self.ref(db, "place", a["place"]))
        db.add_event(ev, trans)
        self.name(a, ev.handle)
        return ev

    def do_add_event_full(self, db, trans, a):
        ev = self.new_event(db, trans, a)
        person = self.person(db, a["person"])
        ref = EventRef()
        ref.set_reference_handle(ev.handle)
        ref.set_role(EventRoleType(EventRoleType.PRIMARY))
        person.add_event_ref(ref)
        db.set_birth_death_index(person)
        db.commit_person(person, trans)

    def do_add_family_event(self, db, trans, a):
        ev = self.new_event(db, trans, a)
        fam = self.main_parent_family(db, self.person(db, a["child_of"]))
        ref = EventRef()
        ref.set_reference_handle(ev.handle)
        ref.set_role(EventRoleType(EventRoleType.FAMILY))
        fam.add_event_ref(ref)
        db.commit_family(fam, trans)

    def do_add_participant(self, db, trans, a):
        person = self.person(db, a["person"])
        ref = EventRef()
        ref.set_reference_handle(self.ref(db, "event", a["event"]))
        ref.set_role(self.role(a))
        person.add_event_ref(ref)
        db.set_birth_death_index(person)
        db.commit_person(person, trans)

    def do_set_role(self, db, trans, a):
        person = self.person(db, a["person"])
        eh = self.ref(db, "event", a["event"])
        for ref in person.get_event_ref_list():
            if ref.ref == eh:
                ref.set_role(self.role(a))
        db.set_birth_death_index(person)
        db.commit_person(person, trans)

    def do_remove_participant(self, db, trans, a):
        person = self.person(db, a["person"])
        eh = self.ref(db, "event", a["event"])
        person.set_event_ref_list([r for r in person.get_event_ref_list() if r.ref != eh])
        db.set_birth_death_index(person)
        db.commit_person(person, trans)

    def do_update_event(self, db, trans, a):
        ev = db.get_event_from_handle(self.ref(db, "event", a["event"]))
        type_changed = ev.get_type() != self.event_type(a)
        ev.set_type(self.event_type(a))
        ev.set_date_object(self.date_from(a))
        ev.set_description(a.get("description", ""))
        ev.set_place_handle(self.ref(db, "place", a["place"]) if a.get("place") else "")
        db.commit_event(ev, trans)
        if type_changed:
            for cls, h in list(db.find_backlink_handles(ev.handle, ["Person"])):
                person = db.get_person_from_handle(h)
                before = (person.birth_ref_index, person.death_ref_index)
                db.set_birth_death_index(person)
                if before != (person.birth_ref_index, person.death_ref_index):
                    db.commit_person(person, trans)

    def do_add_repository(self, db, trans, a):
        r = Repository()
        r.set_gramps_id(db.find_next_repository_gramps_id())
        r.set_name(a["name"])
        db.add_repository(r, trans)
        self.name(a, r.handle)

    def do_add_source(self, db, trans, a):
        s = Source()
        s.set_gramps_id(db.find_next_source_gramps_id())
        s.set_title(a["title"])
        s.set_author(a.get("author", ""))
        if a.get("repository"):
            rr = RepoRef()
            rr.set_reference_handle(self.ref(db, "repository", a["repository"]))
            rr.set_call_number(a.get("call_number", ""))
            s.add_repo_reference(rr)
        db.add_source(s, trans)
        self.name(a, s.handle)

    def do_add_citation_full(self, db, trans, a):
        ev = db.get_event_from_handle(self.ref(db, "event", a["event"]))
        c = Citation()
        c.set_gramps_id(db.find_next_citation_gramps_id())
        c.set_reference_handle(self.ref(db, "source", a["source"]))
        c.set_page(a.get("page", ""))
        c.set_confidence_level(a["confidence"])
        db.add_citation(c, trans)
        ev.add_citation(c.handle)
        db.commit_event(ev, trans)
        self.name(a, c.handle)

    def do_update_citation(self, db, trans, a):
        c = db.get_citation_from_handle(self.ref(db, "citation", a["citation"]))
        c.set_page(a.get("page", ""))
        c.set_confidence_level(a["confidence"])
        db.commit_citation(c, trans)

    def do_set_transcription(self, db, trans, a):
        c = db.get_citation_from_handle(self.ref(db, "citation", a["citation"]))
        if a.get("note"):
            n = db.get_note_from_handle(self.ref(db, "note", a["note"]))
            n.set_styledtext(StyledText(a["text"]))
            db.commit_note(n, trans)
            return
        n = Note()
        n.set_gramps_id(db.find_next_note_gramps_id())
        n.set_styledtext(StyledText(a["text"]))
        n.set_type(NoteType(NoteType.TRANSCRIPT))
        db.add_note(n, trans)
        c.add_note(n.handle)
        db.commit_citation(c, trans)
        self.name(a, n.handle)

    def do_add_media(self, db, trans, a):
        c = db.get_citation_from_handle(self.ref(db, "citation", a["citation"]))
        full = os.path.join(self.files, a["file"])
        m = Media()
        m.set_gramps_id(db.find_next_media_gramps_id())
        m.set_path(a["file"])
        m.set_mime_type(get_type(full))
        m.set_description(os.path.basename(a["file"]))
        m.set_checksum(create_checksum(full))
        db.add_media(m, trans)
        ref = MediaRef()
        ref.set_reference_handle(m.handle)
        if a.get("rect"):
            ref.set_rectangle(tuple(a["rect"]))
        c.add_media_reference(ref)
        db.commit_citation(c, trans)
        self.name(a, m.handle)

    def do_set_rect(self, db, trans, a):
        c = db.get_citation_from_handle(self.ref(db, "citation", a["citation"]))
        mh = self.ref(db, "media", a["media"])
        for ref in c.get_media_list():
            if ref.ref == mh:
                ref.set_rectangle(tuple(a["rect"]) if a.get("rect") else None)
        db.commit_citation(c, trans)

    def do_add_place(self, db, trans, a):
        p = Place()
        p.set_gramps_id(db.find_next_place_gramps_id())
        name = PlaceName()
        name.set_value(a["name"])
        p.set_name(name)
        p.set_type(PlaceType(a["type"]))
        if a.get("enclosed_by"):
            pr = PlaceRef()
            pr.set_reference_handle(self.ref(db, "place", a["enclosed_by"]))
            p.add_placeref(pr)
        db.add_place(p, trans)
        self.name(a, p.handle)

    # --- L1.4 : lieux, sources, dépôts, médias, notes, étiquettes (comme les éditeurs de Gramps) ---

    def do_update_place(self, db, trans, a):
        p = db.get_place_from_handle(self.ref(db, "place", a["place"]))
        p.get_name().set_value(a["name"])
        p.set_type(PlaceType(a["type"]))
        p.set_latitude(a.get("lat", ""))
        p.set_longitude(a.get("long", ""))
        p.set_code(a.get("code", ""))
        refs = p.get_placeref_list()
        if a.get("enclosed_by"):
            if refs:
                refs[0].set_reference_handle(self.ref(db, "place", a["enclosed_by"]))
            else:
                pr = PlaceRef()
                pr.set_reference_handle(self.ref(db, "place", a["enclosed_by"]))
                p.add_placeref(pr)
        elif refs:
            p.set_placeref_list(refs[1:])
        db.commit_place(p, trans)

    def do_update_source(self, db, trans, a):
        s = db.get_source_from_handle(self.ref(db, "source", a["source"]))
        s.set_title(a["title"])
        s.set_author(a.get("author", ""))
        s.set_publication_info(a.get("pubinfo", ""))
        s.set_abbreviation(a.get("abbrev", ""))
        db.commit_source(s, trans)

    def do_set_repo_refs(self, db, trans, a):
        s = db.get_source_from_handle(self.ref(db, "source", a["source"]))
        previous = {}
        for r in s.get_reporef_list():
            previous.setdefault(r.ref, r)
        refs = []
        for repo, call in a["refs"]:
            h = self.ref(db, "repository", repo)
            r = previous.get(h) or RepoRef()
            r.set_reference_handle(h)
            r.set_call_number(call)
            refs.append(r)
        s.set_reporef_list(refs)
        db.commit_source(s, trans)

    def do_update_repository(self, db, trans, a):
        r = db.get_repository_from_handle(self.ref(db, "repository", a["repository"]))
        r.set_name(a["name"])
        r.set_type(RepositoryType(a["type"]))
        db.commit_repository(r, trans)

    def do_update_media(self, db, trans, a):
        m = db.get_media_from_handle(self.ref(db, "media", a["media"]))
        m.set_path(a["path"])
        m.set_description(a.get("description", ""))
        m.set_date_object(self.date_from(a))
        full = os.path.join(self.files, a["path"])
        if os.path.isfile(full):
            m.set_mime_type(get_type(full))
            m.set_checksum(create_checksum(full))
        db.commit_media(m, trans)

    def do_add_note(self, db, trans, a):
        kind = a["kind"]
        obj = db.method("get_%s_from_handle", kind)(self.ref(db, kind, a["object"]))
        n = Note()
        n.set_gramps_id(db.find_next_note_gramps_id())
        n.set_styledtext(StyledText(a["text"]))
        n.set_type(NoteType(a["type"]))
        db.add_note(n, trans)
        obj.add_note(n.handle)
        db.method("commit_%s", kind)(obj, trans)
        self.name(a, n.handle)

    def do_update_note(self, db, trans, a):
        n = db.get_note_from_handle(self.ref(db, "note", a["note"]))
        if n.get() != a["text"]:
            n.set_styledtext(StyledText(a["text"]))
        n.set_type(NoteType(a["type"]))
        db.commit_note(n, trans)

    def do_add_tag(self, db, trans, a):
        t = Tag()
        t.set_name(a["name"])
        if a.get("color"):
            t.set_color(a["color"])
        t.set_priority(db.get_number_of_tags())
        db.add_tag(t, trans)
        self.name(a, t.handle)

    def do_update_tag(self, db, trans, a):
        t = db.get_tag_from_handle(self.named[a["tag"][1:]])
        t.set_name(a["name"])
        if a.get("color"):
            t.set_color(a["color"])
        db.commit_tag(t, trans)

    def do_set_tags(self, db, trans, a):
        kind = a["kind"]
        obj = db.method("get_%s_from_handle", kind)(self.ref(db, kind, a["object"]))
        obj.set_tag_list([self.named[t[1:]] for t in a["tags"]])
        db.method("commit_%s", kind)(obj, trans)

    def do_add_person(self, db, trans, a):
        p = Person()
        p.set_gender(a["gender"])
        name = p.get_primary_name()
        name.set_first_name(a["first"])
        s = Surname()
        s.set_surname(a["surname"])
        name.set_surname_list([s])
        p.set_gramps_id(db.find_next_person_gramps_id())
        db.add_person(p, trans)

    def do_add_family(self, db, trans, a):
        father, mother = self.person(db, a["father"]), self.person(db, a["mother"])
        fam = Family()
        fam.set_gramps_id(db.find_next_family_gramps_id())
        fam.set_father_handle(father.handle)
        fam.set_mother_handle(mother.handle)
        db.add_family(fam, trans)
        for p in (father, mother):
            p.add_family_handle(fam.handle)
            db.commit_person(p, trans)

    def do_add_child(self, db, trans, a):
        fam = db.get_family_from_gramps_id(a["family"])
        child = self.person(db, a["child"])
        ref = ChildRef()
        ref.set_reference_handle(child.handle)
        fam.add_child_ref(ref)
        db.commit_family(fam, trans)
        child.add_parent_family_handle(fam.handle)
        db.commit_person(child, trans)

    def do_add_event(self, db, trans, a):
        person = self.person(db, a["person"])
        ev = Event()
        ev.set_gramps_id(db.find_next_event_gramps_id())
        if a.get("custom"):
            ev.set_type(EventType((EventType.CUSTOM, a["custom"])))
        else:
            ev.set_type(EventType(a["type"]))
        y, m, d = a["date"]
        ev.get_date_object().set_yr_mon_day(y, m, d)
        ev.set_description(a.get("description", ""))
        if a.get("place"):
            ev.set_place_handle(db.get_place_from_gramps_id(a["place"]).handle)
        db.add_event(ev, trans)
        ref = EventRef()
        ref.set_reference_handle(ev.handle)
        ref.set_role(EventRoleType(EventRoleType.PRIMARY))
        person.add_event_ref(ref)
        if ev.get_type() == EventType.BIRTH and person.get_birth_ref() is None:
            person.set_birth_ref(ref)
        if ev.get_type() == EventType.DEATH and person.get_death_ref() is None:
            person.set_death_ref(ref)
        db.commit_person(person, trans)

    def do_add_citation(self, db, trans, a):
        ev = db.get_event_from_gramps_id(a["event"])
        c = Citation()
        c.set_gramps_id(db.find_next_citation_gramps_id())
        c.set_reference_handle(db.get_source_from_gramps_id(a["source"]).handle)
        c.set_page(a["page"])
        c.set_confidence_level(a["confidence"])
        db.add_citation(c, trans)
        ev.add_citation(c.handle)
        db.commit_event(ev, trans)

    def do_rename(self, db, trans, a):
        p = self.person(db, a["person"])
        p.get_primary_name().set_first_name(a["first"])
        db.commit_person(p, trans)

    def do_delete_person(self, db, trans, a):
        db.delete_person_from_database(self.person(db, a["person"]), trans)

    def remove_with_references(self, db, trans, obj_type, handle):
        # Comme la suppression depuis une vue liste de Gramps.
        for ref_type, ref_handle in list(db.find_backlink_handles(handle)):
            obj = db.method("get_%s_from_handle", ref_type)(ref_handle)
            obj.remove_handle_references(obj_type, [handle])
            db.method("commit_%s", ref_type)(obj, trans)
        db.method("remove_%s", obj_type)(handle, trans)

    def do_delete_event(self, db, trans, a):
        self.remove_with_references(db, trans, "Event", db.get_event_from_gramps_id(a["event"]).handle)

    def do_delete_citation(self, db, trans, a):
        self.remove_with_references(db, trans, "Citation", db.get_citation_from_gramps_id(a["citation"]).handle)

    @staticmethod
    def main_parent_family(db, person):
        for fh in person.get_parent_family_handle_list():
            fam = db.get_family_from_handle(fh)
            if fam:
                return fam
        return None

    def new_family(self, db, trans, father, mother, children):
        # Comme EditFamily.__do_save : parents, enfants, puis la famille.
        fam = Family()
        fam.set_gramps_id(db.find_next_family_gramps_id())
        fam.set_handle(create_id())
        if father:
            fam.set_father_handle(father.handle)
        if mother:
            fam.set_mother_handle(mother.handle)
        for c in children:
            ref = ChildRef()
            ref.set_reference_handle(c.handle)
            fam.add_child_ref(ref)
        for p in (father, mother):
            if p:
                p.add_family_handle(fam.handle)
                db.commit_person(p, trans)
        for c in children:
            c.add_parent_family_handle(fam.handle)
            db.commit_person(c, trans)
        db.add_family(fam, trans)
        return fam

    def do_add_parent(self, db, trans, a):
        child, parent = self.person(db, a["child"]), self.person(db, a["parent"])
        fam = self.main_parent_family(db, child)
        if fam and not (fam.get_father_handle() if a["father"] else fam.get_mother_handle()):
            if a["father"]:
                fam.set_father_handle(parent.handle)
            else:
                fam.set_mother_handle(parent.handle)
            parent.add_family_handle(fam.handle)
            db.commit_person(parent, trans)
            db.commit_family(fam, trans)
        else:
            self.new_family(db, trans, parent if a["father"] else None, None if a["father"] else parent, [child])

    def do_set_relation(self, db, trans, a):
        child = self.person(db, a["child"])
        fam = self.main_parent_family(db, child)
        for ref in fam.get_child_ref_list():
            if ref.ref == child.handle:
                ref.set_father_relation(ChildRefType(a["frel"]))
                ref.set_mother_relation(ChildRefType(a["mrel"]))
        db.commit_family(fam, trans)

    def do_remove_child(self, db, trans, a):
        db.remove_child_from_family(self.person(db, a["child"]).handle, db.get_family_from_gramps_id(a["family"]).handle, trans)

    def do_add_sibling(self, db, trans, a):
        person, sibling = self.person(db, a["person"]), self.person(db, a["sibling"])
        fam = self.main_parent_family(db, person)
        ref = ChildRef()
        ref.set_reference_handle(sibling.handle)
        fam.add_child_ref(ref)
        sibling.add_parent_family_handle(fam.handle)
        db.commit_person(sibling, trans)
        db.commit_family(fam, trans)

    def do_add_spouse(self, db, trans, a):
        person, spouse = self.person(db, a["person"]), self.person(db, a["spouse"])
        if person.gender == Person.MALE:
            self.new_family(db, trans, person, spouse, [])
        else:
            self.new_family(db, trans, spouse, person, [])

    def do_set_default(self, db, trans, a):
        db.set_default_person_handle(self.person(db, a["person"]).handle)

    # --- L1.5 : métadonnées de la base (préférences de la base de Gramps) ---

    def do_set_mediapath(self, db, trans, a):
        # EditPreferences.set_mediapath : chemin vide → None.
        db.set_mediapath(a["path"] if a["path"].strip() else None)

    def do_set_researcher(self, db, trans, a):
        from gramps.gen.lib import Researcher
        r = Researcher()
        r.set_name(a.get("name", ""))
        r.set_address(a.get("addr", ""))
        r.set_locality(a.get("locality", ""))
        r.set_city(a.get("city", ""))
        r.set_state(a.get("state", ""))
        r.set_country(a.get("country", ""))
        r.set_postal_code(a.get("postal", ""))
        r.set_phone(a.get("phone", ""))
        r.set_email(a.get("email", ""))
        db.set_researcher(r)


class McGenBenchOptions(tool.ToolOptions):
    def __init__(self, name, person_id=None):
        tool.ToolOptions.__init__(self, name, person_id)
