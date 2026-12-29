//
//  MGPlaceLocatorTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGPlaceLocator.h"

@interface MGPlaceLocatorTests : XCTestCase
@end

@implementation MGPlaceLocatorTests

- (void)assertLat:(NSString *)lat lon:(NSString *)lon is:(double)la :(double)lo
{
    CLLocationCoordinate2D c;
    XCTAssertTrue([MGPlaceLocator parseLatitude:lat longitude:lon coordinate:&c], @"%@ %@", lat, lon);
    XCTAssertEqualWithAccuracy(c.latitude, la, 1e-6, @"%@", lat);
    XCTAssertEqualWithAccuracy(c.longitude, lo, 1e-6, @"%@", lon);
}

- (void)assertInvalidLat:(NSString *)lat lon:(NSString *)lon
{
    XCTAssertFalse([MGPlaceLocator parseLatitude:lat longitude:lon coordinate:NULL], @"%@ %@", lat, lon);
}

- (void)testGrampsFormats
{
    [self assertLat:@"48.8566" lon:@"2.3522" is:48.8566 :2.3522];
    [self assertLat:@" -33.5 " lon:@"+151.25" is:-33.5 :151.25];
    [self assertLat:@"50°52'21.92\"N" lon:@"124°52'21.92\"E" is:50 + 52 / 60.0 + 21.92 / 3600 :124 + 52 / 60.0 + 21.92 / 3600];
    [self assertLat:@"50°52'21.92''S" lon:@"14°52'21.92''W" is:-(50 + 52 / 60.0 + 21.92 / 3600) :-(14 + 52 / 60.0 + 21.92 / 3600)];
    [self assertLat:@"N50º52'21.92\"" lon:@"E14º52'21.92\"" is:50 + 52 / 60.0 + 21.92 / 3600 :14 + 52 / 60.0 + 21.92 / 3600];
    [self assertLat:@"N50º52.3456'" lon:@"E14º52.9876'" is:50 + 52.3456 / 60 :14 + 52.9876 / 60];
    [self assertLat:@"-50:52:21.92" lon:@"124:52" is:-(50 + 52 / 60.0 + 21.92 / 3600) :124 + 52 / 60.0];
    [self assertLat:@"12.5N" lon:@"4.25W" is:12.5 :-4.25];
    [self assertLat:@"45° 30' N" lon:@"1° 15' O" is:45.5 :-1.25];      // ouest en français
    [self assertInvalidLat:@"48,85" lon:@"2,35"];                       // virgule décimale : refusée par Gramps
    [self assertInvalidLat:@"91" lon:@"0"];
    [self assertInvalidLat:@"0" lon:@"180"];
    [self assertInvalidLat:@"" lon:@"2"];
    [self assertInvalidLat:@"50:60" lon:@"2"];                          // minutes hors limites
    [self assertInvalidLat:@"50°N" lon:@"2°X"];
}

- (void)testLocationWithEnclosingFallback
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGPlaceLocator *locator = [[MGPlaceLocator alloc] initWithDatabase:db];
    NSString *(^h)(NSString *) = ^NSString *(NSString *gid) { return [[db objectWithGrampsID:gid kind:MGObjectKindPlace] handle]; };
    MGPlaceLocation *valbrune = [locator locationOfPlace:h(@"P0003")];
    XCTAssertFalse(valbrune.approximate);
    XCTAssertEqualWithAccuracy(valbrune.coordinate.latitude, 45.5, 1e-9);
    // Montfleury n'a pas de coordonnées : celles de Haute-Vallée (« N45°40' », « 2°45'O »).
    MGPlaceLocation *montfleury = [locator locationOfPlace:h(@"P0004")];
    XCTAssertTrue(montfleury.approximate);
    XCTAssertEqualWithAccuracy(montfleury.coordinate.latitude, 45 + 40 / 60.0, 1e-9);
    XCTAssertEqualWithAccuracy(montfleury.coordinate.longitude, -2.75, 1e-9);
    XCTAssertNil([locator locationOfPlace:h(@"P0001")]);   // France : aucune coordonnée
    XCTAssertNil([locator locationOfPlace:@""]);
}

- (void)testExampleBaseCoordinates
{
    // Tous les lieux de la base d'exemple ayant des coordonnées sont lus.
    MGGrampsDatabase *db = MGOpenFixture(self, @"example");
    __block NSUInteger with = 0, parsed = 0;
    [db enumerateObjectsOfKind:MGObjectKindPlace usingBlock:^(MGPlace *p, BOOL *stop) {
        if (!p.latitudeString.length) return;
        with++;
        if ([MGPlaceLocator parseLatitude:p.latitudeString longitude:p.longitudeString coordinate:NULL]) parsed++;
    }];
    XCTAssertGreaterThan(with, 100u);
    XCTAssertEqual(parsed, with);
}

@end
