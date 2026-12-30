//
//  MGMapIndexTests.m
//  McGenCoreTests
//
//  Vue Carte (L1.6) : événements placés, regroupement par lieu, filtres ; roue des descendants.
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGMapIndex.h"
#import "MGFanLayout.h"

@interface MGMapIndexTests : XCTestCase
@end

@implementation MGMapIndexTests

- (MGFamilyGraph *)graphOf:(MGGrampsDatabase *)db
{
    return [[MGFamilyGraph alloc] initWithSummaries:[db personSummaries] families:[db familyLinks]];
}

- (void)testCategories
{
    XCTAssertEqual([MGMapIndex categoryOfEventType:12], MGMapCategoryBirth);
    XCTAssertEqual([MGMapIndex categoryOfEventType:15], MGMapCategoryBirth);
    XCTAssertEqual([MGMapIndex categoryOfEventType:1], MGMapCategoryMarriage);
    XCTAssertEqual([MGMapIndex categoryOfEventType:7], MGMapCategoryMarriage);
    XCTAssertEqual([MGMapIndex categoryOfEventType:19], MGMapCategoryDeath);
    XCTAssertEqual([MGMapIndex categoryOfEventType:42], MGMapCategoryResidence);
    XCTAssertEqual([MGMapIndex categoryOfEventType:37], MGMapCategoryOther);
    XCTAssertEqual([MGMapIndex categoryOfEventType:0], MGMapCategoryOther);
    XCTAssertEqual([MGMapIndex categoryOfEventType:-1], MGMapCategoryOther);
}

- (void)testEventsAndPlaces
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGMapIndex *index = [[MGMapIndex alloc] initWithDatabase:db locator:[[MGPlaceLocator alloc] initWithDatabase:db]];
    NSMutableDictionary<NSString *, MGMapEvent *> *events = [NSMutableDictionary dictionary];
    for (MGMapEvent *e in index.allEvents) events[e.eventHandle] = e;
    // Seuls les événements placés ; personnes de rôle principal ; parents pour une famille.
    XCTAssertEqualObjects([NSSet setWithArray:events.allKeys], ([NSSet setWithArray:@[@"evbirthjean", @"evdeathjean", @"evmarriage", @"evbirthpaul", @"evmarriage2", @"evdeathoctave"]]));
    XCTAssertEqualObjects(events[@"evbirthjean"].personHandles, @[@"panatole"]);   // le témoin (rôle 9) n'est pas compté
    XCTAssertEqualObjects(events[@"evmarriage"].personHandles, (@[@"panatole", @"pzephirine"]));
    XCTAssertEqualObjects(events[@"evmarriage"].familyHandle, @"ftestardexemplar");
    XCTAssertEqual(events[@"evmarriage"].category, MGMapCategoryMarriage);

    // Montfleury n'a pas de coordonnées : celles de Haute-Vallée (« N45°40' », « 2°45'O »), approximatives.
    NSArray<MGMapPlace *> *places = [index placesForPersons:nil categories:MGMapCategoryAll];
    XCTAssertEqual(places.count, 2u);
    XCTAssertEqual(index.lastUnlocatedCount, 0u);
    MGMapPlace *valbrune = places[0], *montfleury = places[1];   // tri : le plus d'événements d'abord
    XCTAssertEqualObjects(valbrune.placeHandle, @"plvalbrune");
    XCTAssertEqual(valbrune.events.count, 4u);
    XCTAssertFalse(valbrune.isApproximate);
    XCTAssertEqualWithAccuracy(valbrune.coordinate.latitude, 45.5, 1e-9);
    XCTAssertEqualObjects(montfleury.placeHandle, @"plmontfleury");
    XCTAssertTrue(montfleury.isApproximate);
    XCTAssertEqualWithAccuracy(montfleury.coordinate.latitude, 45 + 40 / 60.0, 1e-6);
    XCTAssertEqualWithAccuracy(montfleury.coordinate.longitude, -2.75, 1e-6);
    // Événements d'un lieu triés par date, non datés à la fin.
    int64_t last = 0;
    BOOL undated = NO;
    for (MGMapEvent *e in valbrune.events) {
        if (!e.sortValue) { undated = YES; continue; }
        XCTAssertFalse(undated);
        XCTAssertGreaterThanOrEqual(e.sortValue, last);
        last = e.sortValue;
    }
    XCTAssertEqual(valbrune.personCount, 3u);   // Anatole, Zéphirine, Octave

    // Filtres.
    NSArray *births = [index placesForPersons:nil categories:MGMapCategoryBirth];
    NSUInteger n = 0;
    for (MGMapPlace *p in births) for (MGMapEvent *e in p.events) { XCTAssertEqual(e.category, MGMapCategoryBirth); n++; }
    XCTAssertEqual(n, 2u);
    NSArray *octave = [index placesForPersons:[NSSet setWithObject:@"poctave"] categories:MGMapCategoryAll];
    XCTAssertEqual(octave.count, 1u);
    XCTAssertEqual(((MGMapPlace *)octave[0]).events.count, 2u);
    XCTAssertEqual([index placesForPersons:[NSSet set] categories:MGMapCategoryAll].count, 0u);
    XCTAssertEqual([index placesForPersons:nil categories:0].count, 0u);
}

- (void)testUnlocatedAndRelatives
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"example");
    MGMapIndex *index = [[MGMapIndex alloc] initWithDatabase:db locator:[[MGPlaceLocator alloc] initWithDatabase:db]];
    NSArray<MGMapPlace *> *places = [index placesForPersons:nil categories:MGMapCategoryAll];
    NSUInteger located = 0;
    for (MGMapPlace *p in places) located += p.events.count;
    XCTAssertGreaterThan(places.count, 100u);
    XCTAssertEqual(located + index.lastUnlocatedCount, index.allEvents.count);

    MGFamilyGraph *graph = [self graphOf:db];
    NSString *root = db.defaultPersonHandle;
    XCTAssertNotNil(root);
    NSSet *anc = [MGMapIndex ancestorsOf:root inGraph:graph];
    XCTAssertTrue([anc containsObject:root]);
    for (NSString *h in anc) {
        if ([h isEqualToString:root]) continue;
        // Chaque ancêtre a un enfant dans l'ensemble.
        BOOL ok = NO;
        for (MGGraphUnion *u in [graph unionsOf:h]) for (NSString *c in u.childHandles) if ([anc containsObject:c]) ok = YES;
        XCTAssertTrue(ok, @"%@", h);
    }
    NSString *f = [graph fatherOf:root];
    if (f) {
        NSSet *desc = [MGMapIndex descendantsOf:f inGraph:graph];
        XCTAssertTrue([desc containsObject:root]);
        XCTAssertTrue([desc containsObject:f]);
    }
    // Le filtre ne garde que les événements d'au moins une personne retenue.
    for (MGMapPlace *p in [index placesForPersons:anc categories:MGMapCategoryAll]) {
        for (MGMapEvent *e in p.events) XCTAssertTrue([[NSSet setWithArray:e.personHandles] intersectsSet:anc]);
    }
}

- (void)testDescendantFan
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"example");
    MGFamilyGraph *graph = [self graphOf:db];
    MGFanLayout *layout = [[MGFanLayout alloc] initWithGraph:graph metrics:[MGFanMetrics defaultMetrics]];
    // Personne de l'exemple qui a la descendance la plus nombreuse sur 3 générations.
    NSString *best = nil;
    NSUInteger bestCount = 0;
    for (MGPersonSummary *s in [db personSummaries]) {
        if ([layout knownDescendantDepthOf:s.handle] < 3) continue;
        NSUInteger c = [layout descendantLayoutForRoot:s.handle generations:3 radius:300].sectors.count;
        if (c > bestCount) { bestCount = c; best = s.handle; }
    }
    XCTAssertNotNil(best);
    MGFanLayoutResult *r = [layout descendantLayoutForRoot:best generations:3 radius:300];
    XCTAssertEqual(r.generations, 3);
    NSMutableSet *seen = [NSMutableSet set];
    for (NSInteger g = 1; g <= 3; g++) {
        double total = 0, prevEnd = -M_PI;
        for (MGFanSector *s in r.sectors) {
            if (s.generation != g) continue;
            XCTAssertFalse([seen containsObject:s.handle], @"%@ répété", s.handle);
            [seen addObject:s.handle];
            XCTAssertGreaterThanOrEqual(s.startAngle, prevEnd - 1e-9);   // ordre et pas de chevauchement
            prevEnd = s.endAngle;
            total += s.endAngle - s.startAngle;
            XCTAssertEqualWithAccuracy(s.innerRadius, [r innerRadiusOfGeneration:g], 1e-9);
            XCTAssertEqualObjects([r sectorWithKey:s.key], s);
            // Un enfant est contenu dans l'arc de son parent.
            if (g > 1) {
                NSString *parentKey = [s.key substringToIndex:[s.key rangeOfString:@"." options:NSBackwardsSearch].location];
                MGFanSector *parent = [r sectorWithKey:parentKey];
                XCTAssertNotNil(parent, @"%@", s.key);
                XCTAssertGreaterThanOrEqual(s.startAngle, parent.startAngle - 1e-9);
                XCTAssertLessThanOrEqual(s.endAngle, parent.endAngle + 1e-9);
                BOOL isChild = NO;
                for (MGGraphUnion *u in [graph unionsOf:parent.handle]) if ([u.childHandles containsObject:s.handle]) isChild = YES;
                XCTAssertTrue(isChild);
            }
        }
        if (g == 1) XCTAssertEqualWithAccuracy(total, 2 * M_PI, 1e-9);   // les enfants font le tour
    }
    // Ajustement au rayon : au moins une génération, et pas plus que la profondeur connue.
    MGFanLayoutResult *fit = [layout descendantLayoutForRoot:best fittingRadius:300];
    XCTAssertGreaterThanOrEqual(fit.generations, 1);
    XCTAssertLessThanOrEqual(fit.generations, [layout knownDescendantDepthOf:best]);
    for (MGFanSector *s in fit.sectors) if (s.generation == fit.generations) XCTAssertGreaterThanOrEqual(s.arcLength, layout.metrics.minArc - 0.01);
    // Sans enfant : roue vide.
    MGGrampsDatabase *cases = MGOpenFixture(self, @"cases");
    MGFanLayout *small = [[MGFanLayout alloc] initWithGraph:[self graphOf:cases] metrics:[MGFanMetrics defaultMetrics]];
    XCTAssertEqual([small descendantLayoutForRoot:@"poctave" fittingRadius:300].sectors.count, 0u);
    MGFanLayoutResult *anatole = [small descendantLayoutForRoot:@"panatole" generations:1 radius:300];
    XCTAssertGreaterThan(anatole.sectors.count, 0u);
    XCTAssertEqualObjects(anatole.sectors.firstObject.key, @"D0");
}

@end
