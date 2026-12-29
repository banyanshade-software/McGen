//
//  MGMapRegionsTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGMapRegions.h"
#import "MGPlaceLocator.h"

@interface MGMapRegionsTests : XCTestCase
@end

@implementation MGMapRegionsTests

static NSValue *C(double lat, double lon)
{
    CLLocationCoordinate2D c = CLLocationCoordinate2DMake(lat, lon);
    return [NSValue valueWithBytes:&c objCType:@encode(CLLocationCoordinate2D)];
}

/// Une base surtout française, une branche au Québec, un décès isolé à Alger.
- (MGMapRegions *)regions
{
    NSMutableArray *points = [NSMutableArray array];
    srand48(42);
    for (int i = 0; i < 400; i++) [points addObject:C(43 + drand48() * 7, -1.5 + drand48() * 8.5)];   // France
    for (int i = 0; i < 40; i++) [points addObject:C(45.5 + drand48() * 1.5, -73.5 + drand48() * 2.5)]; // Québec
    [points addObject:C(36.75, 3.06)];                                                                  // Alger
    return [[MGMapRegions alloc] initWithCoordinates:points];
}

- (void)testRegions
{
    MGMapRegions *r = [self regions];
    XCTAssertEqual(r.regionCount, 2u);                      // le point isolé ne fait pas une région
    MGGeoBox france = [r boxOfRegion:0];
    XCTAssertGreaterThan(france.minLatitude, 42.5);
    XCTAssertLessThan(france.maxLatitude, 50.5);
    XCTAssertGreaterThan(france.minLongitude, -2);
    MGGeoBox quebec = [r boxOfRegion:1];
    XCTAssertLessThan(quebec.maxLongitude, -70);
}

- (void)testPersonInFranceGetsFrance
{
    MGMapRegions *r = [self regions];
    MGGeoBox none = {0, 0, 0, 0};
    MGGeoBox b = [r boxForCoordinates:@[C(48.85, 2.35), C(45.75, 4.85)] current:none aspect:2.4];
    XCTAssertTrue(MGGeoBoxContains(b, CLLocationCoordinate2DMake(48.85, 2.35)));
    XCTAssertGreaterThan(b.minLongitude, -20);              // pas l'Amérique
    XCTAssertLessThan(b.maxLongitude, 25);
    // Une autre personne en France : même zone (stabilité).
    MGGeoBox b2 = [r boxForCoordinates:@[C(47.2, -1.55)] current:b aspect:2.4];
    XCTAssertTrue(MGGeoBoxEqual(b, b2));
    // Même zone aussi en partant de rien.
    XCTAssertTrue(MGGeoBoxEqual([r boxForCoordinates:@[C(47.2, -1.55)] current:none aspect:2.4], b));
}

- (void)testBranchInQuebecAndMixedLives
{
    MGMapRegions *r = [self regions];
    MGGeoBox none = {0, 0, 0, 0};
    MGGeoBox q = [r boxForCoordinates:@[C(46.8, -71.2)] current:none aspect:2.4];
    XCTAssertLessThan(q.maxLongitude, -50);                 // le Québec seul
    // Né en France, mort au Québec : l'union des deux régions, qui contient les deux lieux.
    MGGeoBox both = [r boxForCoordinates:@[C(48.1, -1.7), C(46.8, -71.2)] current:q aspect:2.4];
    XCTAssertTrue(MGGeoBoxContains(both, CLLocationCoordinate2DMake(48.1, -1.7)));
    XCTAssertTrue(MGGeoBoxContains(both, CLLocationCoordinate2DMake(46.8, -71.2)));
}

- (void)testIsolatedPlaceEnlargesJustEnough
{
    MGMapRegions *r = [self regions];
    MGGeoBox none = {0, 0, 0, 0};
    MGGeoBox b = [r boxForCoordinates:@[C(48.85, 2.35), C(36.75, 3.06)] current:none aspect:2.4];
    XCTAssertTrue(MGGeoBoxContains(b, CLLocationCoordinate2DMake(36.75, 3.06)));   // 100 % des lieux
    XCTAssertTrue(MGGeoBoxContains(b, CLLocationCoordinate2DMake(48.85, 2.35)));
    XCTAssertGreaterThan(b.minLongitude, -40);             // pas le monde entier ni l'Amérique
    XCTAssertGreaterThan(b.minLatitude, 20);
}

- (void)testDatabaseRegions
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"example");
    MGMapRegions *r = [[MGMapRegions alloc] initWithDatabase:db locator:[[MGPlaceLocator alloc] initWithDatabase:db]];
    XCTAssertGreaterThan(r.regionCount, 0u);
    MGGeoBox main = [r boxOfRegion:0];
    XCTAssertLessThan(main.maxLongitude, -60);              // base d'exemple : les États-Unis
    [r rebuild];                                            // recalcul (ajout de lieux en V1)
    XCTAssertTrue(MGGeoBoxEqual([r boxOfRegion:0], main));
}

@end
