//
//  MGFactService.m
//  McGenCore
//

#import "MGFactService.h"
#import "MGGrampsDatabase.h"
#import "MGGrampsEnums.h"

@interface MGFactSource ()
@property (nonatomic, readwrite) MGCitation *citation;
@property (nonatomic, readwrite, nullable) MGSource *source;
@property (nonatomic, readwrite, nullable) MGRepository *repository;
@property (nonatomic, readwrite) NSString *callNumber;
@end
@implementation MGFactSource
- (NSString *)page { return self.citation.page; }
- (NSInteger)confidence { return self.citation.confidence; }
@end

@interface MGFactImage ()
@property (nonatomic, readwrite) MGMedia *media;
@property (nonatomic, readwrite) MGMediaRef *mediaRef;
@property (nonatomic, readwrite, nullable) MGCitation *citation;
@end
@implementation MGFactImage
@end

@interface MGFactParticipant ()
@property (nonatomic, readwrite) NSString *personHandle;
@property (nonatomic, readwrite, nullable) MGGrampsType *role;
@end
@implementation MGFactParticipant
@end

@interface MGActSlot ()
@property (nonatomic, readwrite) MGActKind kind;
@property (nonatomic, readwrite, nullable) MGFact *fact;
@property (nonatomic, readwrite, nullable) MGFactImage *image;
@end
@implementation MGActSlot
@end

@interface MGPersonActs ()
@property (nonatomic, readwrite) NSArray<MGActSlot *> *keyActs;
@property (nonatomic, readwrite) NSArray<MGActSlot *> *otherActs;
@end
@implementation MGPersonActs
@end

@interface MGOccupation ()
@property (nonatomic, readwrite) NSString *title;
@property (nonatomic, readwrite, nullable) MGFact *fact;
@end
@implementation MGOccupation
@end

@interface MGFact ()
@property (nonatomic, readwrite) MGEvent *event;
@property (nonatomic, readwrite, nullable) MGEventRef *eventRef;
@property (nonatomic, readwrite, nullable) MGGrampsType *role;
@property (nonatomic, readwrite) MGFactOrigin origin;
@property (nonatomic, readwrite, nullable) MGFamily *family;
@property (nonatomic, readwrite, nullable) NSString *spouseHandle;
@property (nonatomic, readwrite, nullable) NSString *relativeHandle;
@property (nonatomic, readwrite) MGRelative relative;
@property (nonatomic, readwrite) NSArray<MGFactSource *> *sources;
@property (nonatomic, readwrite) NSArray<MGNote *> *transcriptions;
@property (nonatomic, readwrite) NSArray<MGNote *> *notes;
@property (nonatomic, readwrite) NSArray<MGFactImage *> *images;
@property (nonatomic, readwrite) NSArray<MGFactParticipant *> *participants;
@property (nonatomic) NSUInteger collectionIndex;
@end

@implementation MGFact
- (MGDate *)date { return self.event.date; }
- (MGGrampsType *)type { return self.event.type; }
- (NSString *)placeHandle { return self.event.placeHandle; }
- (NSString *)eventDescription { return self.event.eventDescription; }
- (BOOL)isPrimary { return self.origin == MGFactOriginPersonal || self.origin == MGFactOriginFamily; }
- (NSString *)description
{
    return [NSString stringWithFormat:@"<MGFact %@ %@ origin=%ld>", self.event.grampsID, self.type.englishName, (long)self.origin];
}
@end

@interface MGParentFamily ()
@property (nonatomic, readwrite) MGFamily *family;
@property (nonatomic, readwrite, nullable) MGGrampsType *fatherRelation;
@property (nonatomic, readwrite, nullable) MGGrampsType *motherRelation;
@end
@implementation MGParentFamily
- (NSString *)fatherHandle { return self.family.fatherHandle; }
- (NSString *)motherHandle { return self.family.motherHandle; }
@end

@interface MGSibling ()
@property (nonatomic, readwrite) NSString *personHandle;
@property (nonatomic, readwrite) BOOL half;
@property (nonatomic, readwrite) MGFamily *family;
@end
@implementation MGSibling
@end

@interface MGUnion ()
@property (nonatomic, readwrite) MGFamily *family;
@property (nonatomic, readwrite, nullable) NSString *spouseHandle;
@property (nonatomic, readwrite, nullable) MGFact *marriage;
@end
@implementation MGUnion
- (NSArray<NSString *> *)childHandles { return self.family.childHandles; }
@end

@interface MGFamilyInfo ()
@property (nonatomic, readwrite) NSArray<MGParentFamily *> *parentFamilies;
@property (nonatomic, readwrite) NSArray<MGSibling *> *siblings;
@property (nonatomic, readwrite) NSArray<MGUnion *> *unions;
@end
@implementation MGFamilyInfo
@end

@implementation MGFactService

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database
{
    self = [super init];
    if (self) _database = database;
    return self;
}

+ (NSInteger)logicalOrderOfEventType:(NSInteger)type
{
    switch (type) {
        case MGEventTypeBirth:
        case MGEventTypeStillbirth: return 0;
        case MGEventTypeBaptism:
        case MGEventTypeChristening:
        case MGEventTypeAdultChristening: return 1;
        case MGEventTypeDeath: return 8;
        case MGEventTypeCauseOfDeath: return 9;
        case MGEventTypeBurial:
        case MGEventTypeCremation: return 10;
        default: return 5;
    }
}

#pragma mark Faits

- (NSArray<MGFact *> *)factsForPersonHandle:(NSString *)handle includeContext:(BOOL)includeContext
{
    MGGrampsDatabase *db = self.database;
    MGPerson *person = [db personWithHandle:handle];
    if (!person) return @[];

    NSMutableArray<MGFact *> *facts = [NSMutableArray array];
    NSMutableSet<NSString *> *seenEvents = [NSMutableSet set];

    // 1. Événements de la personne.
    for (MGEventRef *ref in person.eventRefs) {
        MGFact *fact = [self factForEventRef:ref personHandle:handle];
        if (!fact || [seenEvents containsObject:fact.event.handle]) continue;
        [seenEvents addObject:fact.event.handle];
        [facts addObject:fact];
    }
    // 2. Événements des familles dont elle est parent : visibles chez les deux conjoints.
    for (NSString *fh in person.familyHandles) {
        MGFamily *family = [db familyWithHandle:fh];
        for (MGEventRef *ref in family.eventRefs) {
            if ([seenEvents containsObject:ref.ref]) continue;
            MGEvent *event = [db eventWithHandle:ref.ref];
            if (!event) continue;
            [seenEvents addObject:event.handle];
            MGFact *fact = [self factWithEvent:event ref:ref personHandle:handle];
            fact.origin = MGFactOriginFamily;
            fact.family = family;
            fact.spouseHandle = [family spouseHandleOf:handle];
            [facts addObject:fact];
        }
    }
    // 3. Contexte : naissance et décès des enfants, décès des parents et des conjoints.
    if (includeContext) {
        void (^addContext)(NSString *, MGRelative, BOOL) = ^(NSString *relativeHandle, MGRelative relative, BOOL withBirth) {
            if (!relativeHandle || [relativeHandle isEqualToString:handle]) return;
            MGPerson *p = [db personWithHandle:relativeHandle];
            NSMutableArray *refs = [NSMutableArray array];
            if (withBirth && p.birthRef) [refs addObject:p.birthRef];
            if (p.deathRef) [refs addObject:p.deathRef];
            for (MGEventRef *ref in refs) {
                if ([seenEvents containsObject:ref.ref]) continue;
                MGEvent *event = [db eventWithHandle:ref.ref];
                if (!event) continue;
                [seenEvents addObject:event.handle];
                MGFact *fact = [self factWithEvent:event ref:ref personHandle:handle];
                fact.origin = MGFactOriginContext;
                fact.role = nil;
                fact.relativeHandle = relativeHandle;
                fact.relative = relative;
                [facts addObject:fact];
            }
        };
        for (NSString *fh in person.parentFamilyHandles) {
            MGFamily *family = [db familyWithHandle:fh];
            addContext(family.fatherHandle, MGRelativeFather, NO);
            addContext(family.motherHandle, MGRelativeMother, NO);
        }
        for (NSString *fh in person.familyHandles) {
            MGFamily *family = [db familyWithHandle:fh];
            addContext([family spouseHandleOf:handle], MGRelativeSpouse, NO);
            for (NSString *child in family.childHandles) addContext(child, MGRelativeChild, YES);
        }
    }

    [facts enumerateObjectsUsingBlock:^(MGFact *f, NSUInteger i, BOOL *stop) { f.collectionIndex = i; }];
    [facts sortUsingComparator:^NSComparisonResult(MGFact *a, MGFact *b) {
        int64_t sa = a.date.sortValue, sb = b.date.sortValue;
        if (sa && sb && sa != sb) return sa < sb ? NSOrderedAscending : NSOrderedDescending;
        if (!sa != !sb) return sa ? NSOrderedAscending : NSOrderedDescending;   // sans date à la fin
        NSInteger oa = [MGFactService logicalOrderOfEventType:a.type.value];
        NSInteger ob = [MGFactService logicalOrderOfEventType:b.type.value];
        if (oa != ob) return oa < ob ? NSOrderedAscending : NSOrderedDescending;
        if (a.collectionIndex != b.collectionIndex) return a.collectionIndex < b.collectionIndex ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];
    return facts;
}

- (MGFact *)factForEventRef:(MGEventRef *)ref personHandle:(NSString *)handle
{
    MGEvent *event = [self.database eventWithHandle:ref.ref];
    if (!event) return nil;
    MGFact *fact = [self factWithEvent:event ref:ref personHandle:handle];
    fact.origin = (ref.role == nil || ref.role.value == MGEventRolePrimary) ? MGFactOriginPersonal : MGFactOriginParticipant;
    return fact;
}

- (MGFact *)factWithEvent:(MGEvent *)event ref:(MGEventRef *)ref personHandle:(NSString *)handle
{
    MGGrampsDatabase *db = self.database;
    MGFact *fact = [[MGFact alloc] init];
    fact.event = event;
    fact.eventRef = ref;
    fact.role = ref.role;

    // Sources : citations de l'événement puis de la référence, sans doublon.
    NSMutableOrderedSet<NSString *> *citationHandles = [NSMutableOrderedSet orderedSetWithArray:event.citationHandles];
    if (ref) [citationHandles addObjectsFromArray:ref.citationHandles];
    NSMutableArray *sources = [NSMutableArray array];
    NSMutableArray *transcriptions = [NSMutableArray array];
    NSMutableArray *notes = [NSMutableArray array];
    NSMutableArray *images = [NSMutableArray array];
    NSMutableSet *seenNotes = [NSMutableSet set];

    for (NSString *ch in citationHandles) {
        MGCitation *citation = [db citationWithHandle:ch];
        if (!citation) continue;
        MGFactSource *fs = [[MGFactSource alloc] init];
        fs.citation = citation;
        fs.source = citation.sourceHandle ? [db sourceWithHandle:citation.sourceHandle] : nil;
        MGRepoRef *repoRef = fs.source.repoRefs.firstObject;
        fs.repository = repoRef ? [db repositoryWithHandle:repoRef.ref] : nil;
        fs.callNumber = repoRef.callNumber ?: @"";
        [sources addObject:fs];
        // Toute note de citation compte comme transcription de l'acte [Défaut].
        for (NSString *nh in citation.noteHandles) {
            MGNote *note = [db noteWithHandle:nh];
            if (note && ![seenNotes containsObject:nh]) {
                [seenNotes addObject:nh];
                [transcriptions addObject:note];
            }
        }
        for (MGMediaRef *mr in citation.mediaRefs) {
            MGMedia *media = [db mediaWithHandle:mr.ref];
            if (!media) continue;
            MGFactImage *img = [[MGFactImage alloc] init];
            img.media = media;
            img.mediaRef = mr;
            img.citation = citation;
            [images addObject:img];
        }
    }
    for (MGMediaRef *mr in event.mediaRefs) {
        MGMedia *media = [db mediaWithHandle:mr.ref];
        if (!media) continue;
        MGFactImage *img = [[MGFactImage alloc] init];
        img.media = media;
        img.mediaRef = mr;
        [images addObject:img];
    }
    NSMutableArray *noteHandles = [event.noteHandles mutableCopy];
    if (ref) [noteHandles addObjectsFromArray:ref.noteHandles];
    for (NSString *nh in noteHandles) {
        if ([seenNotes containsObject:nh]) continue;
        MGNote *note = [db noteWithHandle:nh];
        if (!note) continue;
        [seenNotes addObject:nh];
        [(note.isTranscript ? transcriptions : notes) addObject:note];
    }
    fact.sources = sources;
    fact.transcriptions = transcriptions;
    fact.notes = notes;
    fact.images = images;
    fact.participants = [self participantsOfEvent:event excluding:handle];
    return fact;
}

/// Personnes qui référencent l'événement (avec leur rôle), et parents des familles qui le
/// référencent (rôle de la famille).
- (NSArray<MGFactParticipant *> *)participantsOfEvent:(MGEvent *)event excluding:(NSString *)handle
{
    MGGrampsDatabase *db = self.database;
    NSMutableArray *result = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet setWithObject:handle];
    void (^add)(NSString *, MGGrampsType *) = ^(NSString *h, MGGrampsType *role) {
        if (!h || [seen containsObject:h]) return;
        [seen addObject:h];
        MGFactParticipant *p = [[MGFactParticipant alloc] init];
        p.personHandle = h;
        p.role = role;
        [result addObject:p];
    };
    NSArray<MGBacklink *> *links = [db backlinksToHandle:event.handle grampsClass:nil];
    for (MGBacklink *link in links) {
        if ([link.grampsClass isEqualToString:@"Family"]) {
            MGFamily *family = [db familyWithHandle:link.handle];
            MGGrampsType *role = nil;
            for (MGEventRef *r in family.eventRefs) if ([r.ref isEqualToString:event.handle]) { role = r.role; break; }
            add(family.fatherHandle, role);
            add(family.motherHandle, role);
        }
    }
    for (MGBacklink *link in links) {
        if (![link.grampsClass isEqualToString:@"Person"]) continue;
        MGPerson *p = [db personWithHandle:link.handle];
        for (MGEventRef *r in p.eventRefs) {
            if ([r.ref isEqualToString:event.handle]) { add(p.handle, r.role); break; }
        }
    }
    // Principaux d'abord, puis les autres rôles (témoins…), chacun dans l'ordre de la base.
    [result sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(MGFactParticipant *a, MGFactParticipant *b) {
        BOOL pa = a.role == nil || a.role.value == MGEventRolePrimary || a.role.value == MGEventRoleFamily;
        BOOL pb = b.role == nil || b.role.value == MGEventRolePrimary || b.role.value == MGEventRoleFamily;
        return pa == pb ? NSOrderedSame : (pa ? NSOrderedAscending : NSOrderedDescending);
    }];
    return result;
}

#pragma mark Famille

- (int64_t)birthSortValueOf:(NSString *)handle
{
    MGPerson *p = [self.database personWithHandle:handle];
    MGEvent *birth = p.birthRef ? [self.database eventWithHandle:p.birthRef.ref] : nil;
    return birth.date.sortValue;
}

- (MGFamilyInfo *)familyInfoForPersonHandle:(NSString *)handle
{
    MGGrampsDatabase *db = self.database;
    MGPerson *person = [db personWithHandle:handle];
    MGFamilyInfo *info = [[MGFamilyInfo alloc] init];

    NSMutableArray *parents = [NSMutableArray array];
    NSMutableArray<MGSibling *> *full = [NSMutableArray array], *half = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet setWithObject:handle];
    NSMutableSet *parentFamilyHandles = [NSMutableSet set];

    for (NSString *fh in person.parentFamilyHandles) {
        MGFamily *family = [db familyWithHandle:fh];
        if (!family) continue;
        [parentFamilyHandles addObject:fh];
        MGParentFamily *pf = [[MGParentFamily alloc] init];
        pf.family = family;
        for (MGChildRef *cr in family.childRefs) {
            if ([cr.ref isEqualToString:handle]) {
                pf.fatherRelation = cr.fatherRelation;
                pf.motherRelation = cr.motherRelation;
                break;
            }
        }
        [parents addObject:pf];
        for (NSString *child in family.childHandles) {
            if ([seen containsObject:child]) continue;
            [seen addObject:child];
            MGSibling *s = [[MGSibling alloc] init];
            s.personHandle = child;
            s.family = family;
            [full addObject:s];
        }
    }
    // Demi-frères et demi-sœurs : enfants des autres unions des parents.
    for (MGParentFamily *pf in parents) {
        for (NSString *parentHandle in @[pf.fatherHandle ?: @"", pf.motherHandle ?: @""]) {
            MGPerson *parent = parentHandle.length ? [db personWithHandle:parentHandle] : nil;
            for (NSString *fh in parent.familyHandles) {
                if ([parentFamilyHandles containsObject:fh]) continue;
                MGFamily *other = [db familyWithHandle:fh];
                for (NSString *child in other.childHandles) {
                    if ([seen containsObject:child]) continue;
                    [seen addObject:child];
                    MGSibling *s = [[MGSibling alloc] init];
                    s.personHandle = child;
                    s.half = YES;
                    s.family = other;
                    [half addObject:s];
                }
            }
        }
    }
    NSComparator byBirth = ^NSComparisonResult(MGSibling *a, MGSibling *b) {
        int64_t sa = [self birthSortValueOf:a.personHandle], sb = [self birthSortValueOf:b.personHandle];
        if (sa == sb || !sa || !sb) return NSOrderedSame;   // ordre de la famille si une date manque
        return sa < sb ? NSOrderedAscending : NSOrderedDescending;
    };
    NSMutableArray *siblings = [NSMutableArray arrayWithArray:[full sortedArrayWithOptions:NSSortStable usingComparator:byBirth]];
    [siblings addObjectsFromArray:[half sortedArrayWithOptions:NSSortStable usingComparator:byBirth]];

    NSMutableArray *unions = [NSMutableArray array];
    for (NSString *fh in person.familyHandles) {
        MGFamily *family = [db familyWithHandle:fh];
        if (!family) continue;
        MGUnion *u = [[MGUnion alloc] init];
        u.family = family;
        u.spouseHandle = [family spouseHandleOf:handle];
        MGEventRef *marriageRef = nil, *firstRef = nil;
        for (MGEventRef *r in family.eventRefs) {
            MGEvent *e = [db eventWithHandle:r.ref];
            if (!e) continue;
            if (!firstRef) firstRef = r;
            if (e.type.value == MGEventTypeMarriage) { marriageRef = r; break; }
        }
        MGEventRef *chosen = marriageRef ?: firstRef;
        if (chosen) {
            MGFact *fact = [self factWithEvent:[db eventWithHandle:chosen.ref] ref:chosen personHandle:handle];
            fact.origin = MGFactOriginFamily;
            fact.family = family;
            fact.spouseHandle = u.spouseHandle;
            u.marriage = fact;
        }
        [unions addObject:u];
    }
    info.parentFamilies = parents;
    info.siblings = siblings;
    info.unions = unions;
    return info;
}

#pragma mark - Actes et professions

static NSString *ImageKey(MGFactImage *img)
{
    CGRect r = img.mediaRef.normalizedRegion;
    return [NSString stringWithFormat:@"%@|%g,%g,%g,%g", img.media.handle, r.origin.x, r.origin.y, r.size.width, r.size.height];
}

static MGFactImage *FirstImage(MGFact *fact)
{
    for (MGFactImage *img in fact.images) if (img.media.isImage) return img;
    return nil;
}

- (MGPersonActs *)actsForPersonHandle:(NSString *)handle facts:(NSArray<MGFact *> *)facts
{
    MGGrampsDatabase *db = self.database;
    MGPerson *person = [db personWithHandle:handle];
    if (!facts) facts = [self factsForPersonHandle:handle includeContext:NO];
    NSMutableArray<MGFact *> *mine = [NSMutableArray array];
    for (MGFact *f in facts) if (f.isPrimary) [mine addObject:f];

    // Premier fait d'un des types demandés (par ordre de préférence) ; un fait avec image
    // l'emporte sur un fait sans image du même rang.
    MGFact *(^pick)(NSArray<NSNumber *> *, MGFact *) = ^MGFact *(NSArray<NSNumber *> *types, MGFact *preferred) {
        if (preferred && FirstImage(preferred)) return preferred;
        MGFact *fallback = preferred;
        for (NSNumber *t in types) {
            for (MGFact *f in mine) {
                if (f.type.value != t.integerValue) continue;
                if (FirstImage(f)) return f;
                if (!fallback) fallback = f;
            }
        }
        return fallback;
    };
    MGFact *birth = person.birthRef ? [self factForEventRef:person.birthRef personHandle:handle] : nil;
    MGFact *death = person.deathRef ? [self factForEventRef:person.deathRef personHandle:handle] : nil;
    MGFact *marriage = nil;
    for (NSString *fh in person.familyHandles) {
        MGFamily *family = [db familyWithHandle:fh];
        for (MGFact *f in mine) {
            if (f.origin == MGFactOriginFamily && [f.family.handle isEqualToString:family.handle]
                && f.type.value == MGEventTypeMarriage) { marriage = f; break; }
        }
        if (marriage) break;
    }
    birth = pick(@[@(MGEventTypeBirth), @(MGEventTypeBaptism), @(MGEventTypeChristening)], birth);
    marriage = pick(@[@(MGEventTypeMarriage)], marriage);
    death = pick(@[@(MGEventTypeDeath), @(MGEventTypeBurial), @(MGEventTypeCremation)], death);

    NSMutableArray *keys = [NSMutableArray array];
    NSMutableSet *shownImages = [NSMutableSet set];
    NSMutableSet *usedEvents = [NSMutableSet set];
    MGActKind kinds[3] = {MGActKindBirth, MGActKindMarriage, MGActKindDeath};
    MGFact *chosen[3] = {birth, marriage, death};
    for (int i = 0; i < 3; i++) {
        MGActSlot *slot = [[MGActSlot alloc] init];
        slot.kind = kinds[i];
        slot.fact = chosen[i];
        slot.image = chosen[i] ? FirstImage(chosen[i]) : nil;
        if (slot.image) [shownImages addObject:ImageKey(slot.image)];
        if (chosen[i]) [usedEvents addObject:chosen[i].event.handle];
        [keys addObject:slot];
    }

    NSMutableArray *others = [NSMutableArray array];
    for (MGFact *f in facts) {
        if (f.origin == MGFactOriginContext) continue;
        for (MGFactImage *img in f.images) {
            if (!img.media.isImage || [shownImages containsObject:ImageKey(img)]) continue;
            [shownImages addObject:ImageKey(img)];
            MGActSlot *slot = [[MGActSlot alloc] init];
            slot.kind = MGActKindOther;
            slot.fact = f;
            slot.image = img;
            [others addObject:slot];
        }
    }
    for (MGMediaRef *mr in person.mediaRefs) {
        MGMedia *media = [db mediaWithHandle:mr.ref];
        if (!media.isImage) continue;
        MGFactImage *img = [[MGFactImage alloc] init];
        img.media = media;
        img.mediaRef = mr;
        if ([shownImages containsObject:ImageKey(img)]) continue;
        [shownImages addObject:ImageKey(img)];
        MGActSlot *slot = [[MGActSlot alloc] init];
        slot.kind = MGActKindOther;
        slot.image = img;
        [others addObject:slot];
    }
    MGPersonActs *acts = [[MGPersonActs alloc] init];
    acts.keyActs = keys;
    acts.otherActs = others;
    return acts;
}

- (NSArray<MGOccupation *> *)occupationsForPersonHandle:(NSString *)handle facts:(NSArray<MGFact *> *)facts
{
    if (!facts) facts = [self factsForPersonHandle:handle includeContext:NO];
    NSMutableArray *result = [NSMutableArray array];
    for (MGFact *f in facts) {
        if (!f.isPrimary || f.type.value != MGEventTypeOccupation) continue;
        MGOccupation *o = [[MGOccupation alloc] init];
        o.title = f.eventDescription.length ? f.eventDescription : (f.type.localizedName ?: @"Profession");
        o.fact = f;
        [result addObject:o];
    }
    MGPerson *person = [self.database personWithHandle:handle];
    for (MGAttribute *a in person.attributes) {
        if (a.type.value != 15 /* AttributeType.OCCUPATION */ || !a.value.length) continue;
        MGOccupation *o = [[MGOccupation alloc] init];
        o.title = a.value;
        [result addObject:o];
    }
    return result;
}

@end
