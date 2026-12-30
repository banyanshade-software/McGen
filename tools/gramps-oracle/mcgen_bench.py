"""Exécute avec Gramps les actions de $MCGEN_BENCH_ACTIONS, une transaction par action."""
import json
import os

from gramps.gen.db import DbTxn
from gramps.gen.lib import (ChildRef, ChildRefType, Citation, Event, EventRef, EventRoleType, EventType,
                            Family, Person, Surname)
from gramps.gen.utils.id import create_id
from gramps.gui.plug import tool


class McGenBench(tool.Tool):
    def __init__(self, dbstate, user, options_class, name, callback=None):
        tool.Tool.__init__(self, dbstate, options_class, name)
        db = self.db
        with open(os.environ["MCGEN_BENCH_ACTIONS"], encoding="utf-8") as f:
            actions = json.load(f)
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
    def person(db, gid):
        return db.get_person_from_gramps_id(gid)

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


class McGenBenchOptions(tool.ToolOptions):
    def __init__(self, name, person_id=None):
        tool.ToolOptions.__init__(self, name, person_id)
