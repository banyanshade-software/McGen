//
//  MGPersonIndexTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGPersonIndex.h"

@interface MGPersonIndexTests : XCTestCase
@property (nonatomic, strong) MGPersonIndex *index;
@end

@implementation MGPersonIndexTests

- (void)setUp
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    self.index = [[MGPersonIndex alloc] initWithSummaries:[db personSummaries]];
}

- (NSArray<NSString *> *)idsFor:(NSString *)query
{
    NSMutableArray *ids = [NSMutableArray array];
    for (MGPersonGroup *g in [self.index groupsMatchingQuery:query])
        for (MGPersonSummary *s in g.persons) [ids addObject:s.grampsID];
    return ids;
}

- (void)testGroups
{
    NSArray *titles = [self.index.groups valueForKey:@"title"];
    XCTAssertEqualObjects(titles, (@[@"ÉCHANTILLON", @"EXEMPLAR", @"FICTIER", @"LA BROSSE", @"TESTARD"]));
    MGPersonGroup *testard = self.index.groups.lastObject;
    XCTAssertEqualObjects([testard.persons valueForKey:@"grampsID"], (@[@"I0001", @"I0003"]));   // Anatole, Octave
    XCTAssertEqual(testard.totalCount, 2u);
    XCTAssertEqual(self.index.count, 7u);
    XCTAssertEqualObjects([self.index.orderedPersons.firstObject grampsID], @"I0005");
}

- (void)testSearch
{
    XCTAssertEqual([self idsFor:@""].count, 7u);
    XCTAssertEqualObjects([self idsFor:@"testard"], (@[@"I0001", @"I0003"]));
    XCTAssertEqualObjects([self idsFor:@"TESTARD anat"], (@[@"I0001"]));
    XCTAssertEqualObjects([self idsFor:@"gedeon"], (@[@"I0001"]));             // accents ignorés
    XCTAssertEqualObjects([self idsFor:@"ZEPH"], (@[@"I0002"]));
    XCTAssertEqualObjects([self idsFor:@"echant"], (@[@"I0005"]));
    XCTAssertEqualObjects([self idsFor:@"brosse"], (@[@"I0006", @"I0007"]));    // mot intérieur
    XCTAssertEqualObjects([self idsFor:@"labrosse clem"], (@[@"I0007"]));        // patronyme en un mot
    XCTAssertEqualObjects([self idsFor:@"i0004"], (@[@"I0004"]));
    XCTAssertEqualObjects([self idsFor:@"Testard 1907"], (@[@"I0001"]));         // année de naissance
    XCTAssertEqualObjects([self idsFor:@"1990"], (@[@"I0003"]));                 // année de décès
    XCTAssertEqualObjects([self idsFor:@"tard"], @[]);                           // pas de milieu de mot
    XCTAssertEqualObjects([self idsFor:@"testard zephirine"], @[]);
    MGPersonGroup *filtered = [self.index groupsMatchingQuery:@"anatole"].firstObject;
    XCTAssertEqual(filtered.persons.count, 1u);
    XCTAssertEqual(filtered.totalCount, 2u);
}

- (void)testFolding
{
    XCTAssertEqualObjects([MGPersonIndex foldedString:@"Œillet Lætitia ÉLODIE Groß"], @"oeillet laetitia elodie gross");
}

/// Critère d'acceptation de L0.5 : moins de 100 ms sur 50 000 personnes.
- (void)testSearchPerformanceOn50000Persons
{
    NSArray *surnames = @[@"Martin", @"Bernard", @"Dubois", @"Thomas", @"Robert", @"Richard", @"Petit", @"Durand",
                          @"Leroy", @"Moreau", @"Simon", @"Laurent", @"Lefèvre", @"Michel", @"Garcia", @"Lévêque"];
    NSArray *given = @[@"Jean", @"Marie", @"Pierre", @"Jeanne", @"Louis", @"Anne", @"François", @"Catherine",
                       @"Jacques", @"Marguerite", @"Joseph", @"Françoise", @"Antoine", @"Élisabeth"];
    NSMutableArray *summaries = [NSMutableArray arrayWithCapacity:50000];
    for (NSUInteger i = 0; i < 50000; i++) {
        // 1 600 patronymes distincts environ.
        NSString *surname = [NSString stringWithFormat:@"%@%@", surnames[i % surnames.count], i % 100 ? [NSString stringWithFormat:@"-%lu", (unsigned long)(i / 16) % 100] : @""];
        NSString *first = [NSString stringWithFormat:@"%@ %@", given[i % given.count], given[(i / 7) % given.count]];
        [summaries addObject:[[MGPersonSummary alloc] initWithHandle:[NSString stringWithFormat:@"h%lu", (unsigned long)i]
                                                            grampsID:[NSString stringWithFormat:@"I%05lu", (unsigned long)i]
                                                           givenName:first surname:surname gender:MGGenderUnknown
                                                           birthDate:nil deathDate:nil]];
    }
    MGPersonIndex *big = [[MGPersonIndex alloc] initWithSummaries:summaries];
    XCTAssertEqual(big.count, 50000u);
    NSArray *queries = @[@"m", @"ma", @"mar", @"mart", @"martin", @"martin j", @"martin jea", @"leveque francois",
                         @"i0423", @"elisabeth", @"zzz"];
    for (NSString *q in queries) {
        CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
        NSArray *groups = [big groupsMatchingQuery:q];
        double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000;
        XCTAssertLessThan(ms, 100, @"« %@ » : %.1f ms", q, ms);
        if ([q isEqualToString:@"zzz"]) XCTAssertEqual(groups.count, 0u);
        if ([q isEqualToString:@"leveque francois"]) XCTAssertGreaterThan(groups.count, 0u);
    }
}

@end
