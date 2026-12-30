//
//  MGMapIndex.m
//  McGenCore
//

#import "MGMapIndex.h"
#import "MGModel.h"
#import "MGGrampsEnums.h"

@interface MGMapEvent ()
@property (nonatomic, readwrite) NSString *eventHandle;
@property (nonatomic, readwrite) NSString *placeHandle;
@property (nonatomic, readwrite) NSInteger type;
@property (nonatomic, readwrite) NSString *customType;
@property (nonatomic, readwrite) MGMapCategory category;
@property (nonatomic, readwrite, nullable) MGDate *date;
@property (nonatomic, readwrite) int64_t sortValue;
@property (nonatomic, readwrite) NSArray<NSString *> *personHandles;
@property (nonatomic, readwrite, nullable) NSString *familyHandle;
@end
@implementation MGMapEvent
@end

@interface MGMapPlace ()
@property (nonatomic, readwrite) NSString *placeHandle;
@property (nonatomic, readwrite) CLLocationCoordinate2D coordinate;
@property (nonatomic, readwrite) BOOL approximate;
@property (nonatomic, readwrite) NSArray<MGMapEvent *> *events;
@property (nonatomic, readwrite) NSUInteger personCount;
@end
@implementation MGMapPlace
@end

@implementation MGMapIndex {
    MGGrampsDatabase *_database;
    MGPlaceLocator *_locator;
    NSArray<MGMapEvent *> *_events;
    NSMutableDictionary<NSString *, id> *_locations;   // lieu → MGPlaceLocation ou NSNull
}

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database locator:(MGPlaceLocator *)locator
{
    self = [super init];
    if (self) {
        _database = database;
        _locator = locator;
        _locations = [NSMutableDictionary dictionary];
    }
    return self;
}

+ (MGMapCategory)categoryOfEventType:(NSInteger)type
{
    switch (type) {
        case 12: case 14: case 15: case 22: case 45: return MGMapCategoryBirth;   // naissance, baptêmes, mort-né
        case 13: case 19: case 24: return MGMapCategoryDeath;                     // décès, inhumation, crémation
        case 21: case 42: return MGMapCategoryResidence;                          // recensement, résidence
        default: return type >= 1 && type <= 10 ? MGMapCategoryMarriage : MGMapCategoryOther;
    }
}

- (NSArray<MGMapEvent *> *)allEvents
{
    if (_events) return _events;
    // Personnes de chaque événement : rôle principal (ou non précisé) chez une personne,
    // tout rôle dans une famille (père et mère).
    NSMutableDictionary<NSString *, NSMutableOrderedSet *> *persons = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *families = [NSMutableDictionary dictionary];
    [_database enumerateObjectsOfKind:MGObjectKindPerson usingBlock:^(MGPerson *p, BOOL *stop) {
        for (MGEventRef *r in p.eventRefs) {
            if (r.role && r.role.value != MGEventRolePrimary) continue;
            NSMutableOrderedSet *set = persons[r.ref] ?: (persons[r.ref] = [NSMutableOrderedSet orderedSet]);
            [set addObject:p.handle];
        }
    }];
    [_database enumerateObjectsOfKind:MGObjectKindFamily usingBlock:^(MGFamily *f, BOOL *stop) {
        for (MGEventRef *r in f.eventRefs) {
            NSMutableOrderedSet *set = persons[r.ref] ?: (persons[r.ref] = [NSMutableOrderedSet orderedSet]);
            if (f.fatherHandle) [set addObject:f.fatherHandle];
            if (f.motherHandle) [set addObject:f.motherHandle];
            families[r.ref] = f.handle;
        }
    }];
    NSMutableArray *events = [NSMutableArray array];
    [_database enumerateObjectsOfKind:MGObjectKindEvent usingBlock:^(MGEvent *e, BOOL *stop) {
        if (!e.placeHandle.length) return;
        MGMapEvent *m = [[MGMapEvent alloc] init];
        m.eventHandle = e.handle;
        m.placeHandle = e.placeHandle;
        m.type = e.type ? e.type.value : -1;
        m.customType = e.type.isCustom ? e.type.customString : @"";
        m.category = [MGMapIndex categoryOfEventType:m.type];
        m.date = e.date.isEmpty ? nil : e.date;
        m.sortValue = m.date ? m.date.sortValue : 0;
        m.personHandles = persons[e.handle].array ?: @[];
        m.familyHandle = families[e.handle];
        [events addObject:m];
    }];
    _events = events;
    return _events;
}

- (MGPlaceLocation *)locationOf:(NSString *)place
{
    id loc = _locations[place];
    if (!loc) {
        loc = [_locator locationOfPlace:place] ?: [NSNull null];
        _locations[place] = loc;
    }
    return loc == [NSNull null] ? nil : loc;
}

- (NSArray<MGMapPlace *> *)placesForPersons:(NSSet<NSString *> *)filter categories:(MGMapCategory)categories
{
    NSMutableDictionary<NSString *, NSMutableArray *> *byPlace = [NSMutableDictionary dictionary];
    NSUInteger unlocated = 0;
    for (MGMapEvent *e in self.allEvents) {
        if (!(e.category & categories)) continue;
        if (filter) {
            BOOL hit = NO;
            for (NSString *h in e.personHandles) if ([filter containsObject:h]) { hit = YES; break; }
            if (!hit) continue;
        }
        if (![self locationOf:e.placeHandle]) { unlocated++; continue; }
        NSMutableArray *list = byPlace[e.placeHandle] ?: (byPlace[e.placeHandle] = [NSMutableArray array]);
        [list addObject:e];
    }
    _lastUnlocatedCount = unlocated;
    NSMutableArray *places = [NSMutableArray array];
    for (NSString *handle in byPlace) {
        MGPlaceLocation *loc = [self locationOf:handle];
        MGMapPlace *p = [[MGMapPlace alloc] init];
        p.placeHandle = handle;
        p.coordinate = loc.coordinate;
        p.approximate = loc.isApproximate;
        p.events = [byPlace[handle] sortedArrayUsingComparator:^NSComparisonResult(MGMapEvent *a, MGMapEvent *b) {
            if (a.sortValue != b.sortValue) {
                if (!a.sortValue) return NSOrderedDescending;   // non datés à la fin
                if (!b.sortValue) return NSOrderedAscending;
                return a.sortValue < b.sortValue ? NSOrderedAscending : NSOrderedDescending;
            }
            return [a.eventHandle compare:b.eventHandle];
        }];
        NSMutableSet *who = [NSMutableSet set];
        for (MGMapEvent *e in p.events) [who addObjectsFromArray:e.personHandles];
        p.personCount = who.count;
        [places addObject:p];
    }
    [places sortUsingComparator:^NSComparisonResult(MGMapPlace *a, MGMapPlace *b) {
        if (a.events.count != b.events.count) return a.events.count > b.events.count ? NSOrderedAscending : NSOrderedDescending;
        return [a.placeHandle compare:b.placeHandle];
    }];
    return places;
}

+ (NSSet<NSString *> *)ancestorsOf:(NSString *)handle inGraph:(MGFamilyGraph *)graph
{
    NSMutableSet *seen = [NSMutableSet setWithObject:handle];
    NSMutableArray *queue = [NSMutableArray arrayWithObject:handle];
    for (NSUInteger i = 0; i < queue.count; i++) {
        for (NSString *p in @[[graph fatherOf:queue[i]] ?: @"", [graph motherOf:queue[i]] ?: @""]) {
            if (p.length && ![seen containsObject:p]) { [seen addObject:p]; [queue addObject:p]; }
        }
    }
    return seen;
}

+ (NSSet<NSString *> *)descendantsOf:(NSString *)handle inGraph:(MGFamilyGraph *)graph
{
    NSMutableSet *seen = [NSMutableSet setWithObject:handle];
    NSMutableArray *queue = [NSMutableArray arrayWithObject:handle];
    for (NSUInteger i = 0; i < queue.count; i++) {
        for (MGGraphUnion *u in [graph unionsOf:queue[i]])
            for (NSString *c in u.childHandles) if (![seen containsObject:c]) { [seen addObject:c]; [queue addObject:c]; }
    }
    return seen;
}

@end
