//
//  MGDisplayFormatterTests.m
//  McGenCoreTests
//
//  Compare l'affichage de McGen à celui de Gramps : Fixtures/expected/<base>.json contient
//  les textes produits par Gramps lui-même (Fixtures/make-expected.sh) pour chaque date
//  (9 formats), chaque nom (tous les formats) et chaque lieu des bases de test.
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGDisplayFormatter.h"
#import "MGGrampsConfig.h"

@interface MGDisplayFormatterTests : XCTestCase
@end

@implementation MGDisplayFormatterTests

- (NSDictionary *)expectedForFixture:(NSString *)name
{
    NSURL *url = [MGRepositoryRootURL() URLByAppendingPathComponent:[NSString stringWithFormat:@"Fixtures/expected/%@.json", name]];
    NSData *data = [NSData dataWithContentsOfURL:url];
    XCTAssertNotNil(data, @"%@ absent : lancer Fixtures/make-expected.sh", url.path);
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
}

/// Vérifie toute une base ; renvoie le nombre de textes comparés.
- (NSUInteger)checkFixture:(NSString *)name
{
    MGGrampsDatabase *db = MGOpenFixture(self, name);
    NSDictionary *expected = [self expectedForFixture:name];
    if (!db || !expected) return 0;
    // Préférences par défaut de Gramps, comme dans le GRAMPSHOME vide de make-expected.sh.
    MGDisplayFormatter *f = [[MGDisplayFormatter alloc] initWithConfig:nil database:db];
    NSMutableArray<NSString *> *mismatches = [NSMutableArray array];
    __block NSUInteger compared = 0;
    void (^check)(NSString *, NSString *, NSString *) = ^(NSString *got, NSString *want, NSString *what) {
        compared++;
        if (![got isEqualToString:want]) [mismatches addObject:[NSString stringWithFormat:@"%@ : « %@ » au lieu de « %@ »", what, got, want]];
    };

    NSArray *dateFormats = expected[@"date_formats"];
    [expected[@"events"] enumerateKeysAndObjectsUsingBlock:^(NSString *handle, NSDictionary *e, BOOL *stop) {
        MGEvent *event = [db eventWithHandle:handle];
        for (NSUInteger i = 0; i < dateFormats.count; i++) {
            check([f stringFromDate:event.date format:[dateFormats[i] integerValue]], e[@"date"][i],
                  [NSString stringWithFormat:@"date %@ format %@", event.grampsID, dateFormats[i]]);
        }
        check([f displayPlaceOfEvent:event], e[@"place"], [NSString stringWithFormat:@"lieu de %@", event.grampsID]);
    }];
    [expected[@"citations"] enumerateKeysAndObjectsUsingBlock:^(NSString *handle, NSDictionary *c, BOOL *stop) {
        MGCitation *citation = [db citationWithHandle:handle];
        for (NSUInteger i = 0; i < dateFormats.count; i++) {
            check([f stringFromDate:citation.date format:[dateFormats[i] integerValue]], c[@"date"][i],
                  [NSString stringWithFormat:@"date %@ format %@", citation.grampsID, dateFormats[i]]);
        }
    }];
    [expected[@"persons"] enumerateKeysAndObjectsUsingBlock:^(NSString *handle, NSDictionary *p, BOOL *stop) {
        MGPerson *person = [db personWithHandle:handle];
        check([f displayPerson:person], p[@"default"], [NSString stringWithFormat:@"nom de %@", person.grampsID]);
        check([f sortName:person.primaryName], p[@"sort"], [NSString stringWithFormat:@"tri de %@", person.grampsID]);
        [p[@"formats"] enumerateKeysAndObjectsUsingBlock:^(NSString *num, NSString *want, BOOL *stop2) {
            check([f displayName:person.primaryName format:num.integerValue], want,
                  [NSString stringWithFormat:@"nom de %@ format %@", person.grampsID, num]);
        }];
        NSArray *alternates = person.alternateNames;
        NSArray *wantAlt = p[@"names"];
        XCTAssertEqual(alternates.count, wantAlt.count);
        for (NSUInteger i = 0; i < MIN(alternates.count, wantAlt.count); i++) {
            check([f displayName:alternates[i]], wantAlt[i], [NSString stringWithFormat:@"autre nom de %@", person.grampsID]);
        }
    }];
    [expected[@"places"] enumerateKeysAndObjectsUsingBlock:^(NSString *handle, NSString *want, BOOL *stop) {
        MGPlace *place = [db placeWithHandle:handle];
        check([f displayPlace:place date:nil], want, [NSString stringWithFormat:@"lieu %@", place.grampsID]);
    }];

    XCTAssertEqual(mismatches.count, 0u, @"%@ : %lu écarts sur %lu, dont :\n%@", name, (unsigned long)mismatches.count,
                   (unsigned long)compared, [[mismatches subarrayWithRange:NSMakeRange(0, MIN(30u, mismatches.count))] componentsJoinedByString:@"\n"]);
    XCTAssertEqualObjects(f.nameFormatNumbers, expected[@"name_formats"]);
    return compared;
}

- (void)testCasesMatchGramps { XCTAssertGreaterThan([self checkFixture:@"cases"], 200u); }
- (void)testDataMatchesGramps { XCTAssertGreaterThan([self checkFixture:@"data"], 1000u); }
- (void)testExampleMatchesGramps { XCTAssertGreaterThan([self checkFixture:@"example"], 50000u); }

- (void)testPreferencesFromConfig
{
    MGGrampsConfig *config = [[MGGrampsConfig alloc] initWithString:
                              @"[preferences]\ndate-format=2\nname-format=2\nplace-auto=0\n"];
    MGDisplayFormatter *f = [[MGDisplayFormatter alloc] initWithConfig:config database:nil];
    XCTAssertEqual(f.dateFormat, 2);
    XCTAssertEqual(f.nameFormat, 2);
    XCTAssertFalse(f.placeAuto);

    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    f.database = db;
    MGEvent *birth = [db objectWithGrampsID:@"E0001" kind:MGObjectKindEvent];
    XCTAssertEqualObjects([f stringFromDate:birth.date], @"14 mai 1907");
    MGPerson *anatole = [db objectWithGrampsID:@"I0001" kind:MGObjectKindPerson];
    XCTAssertEqualObjects([f displayPerson:anatole], @"Anatole Gédéon Testard");
    // place-auto désactivé : titre saisi (vide dans la base de test).
    XCTAssertEqualObjects([f displayPlaceOfEvent:birth], [db placeWithHandle:birth.placeHandle].title);
}

- (void)testDefaultFormatZeroMeansSurnameGiven
{
    MGGrampsConfig *config = [[MGGrampsConfig alloc] initWithString:@"[preferences]\nname-format=0\n"];
    MGDisplayFormatter *f = [[MGDisplayFormatter alloc] initWithConfig:config database:nil];
    MGName *name = [[MGName alloc] initWithJSON:@{@"first_name": @"Isidore",
                                                  @"surname_list": @[@{@"surname": @"Testard", @"primary": @YES, @"prefix": @"", @"connector": @""}]}];
    XCTAssertEqualObjects([f displayName:name], @"Testard, Isidore");
}

- (void)testFormatStrings
{
    MGDisplayFormatter *f = [[MGDisplayFormatter alloc] initWithConfig:nil database:nil];
    MGName *name = [[MGName alloc] initWithJSON:@{
        @"first_name": @"Philomène Jeanne", @"call": @"", @"nick": @"", @"title": @"Dr", @"suffix": @"",
        @"surname_list": @[@{@"surname": @"Testard", @"prefix": @"", @"connector": @"", @"primary": @YES}]}];
    XCTAssertEqualObjects([f formatName:name withFormatString:@"SURNAME, Given"], @"TESTARD, Philomène Jeanne");
    XCTAssertEqualObjects([f formatName:name withFormatString:@"nom de famille (titre)"], @"Testard (Dr)");
    XCTAssertEqualObjects([f formatName:name withFormatString:@"%l, %s"], @"Testard");          // virgule omise
    XCTAssertEqualObjects([f formatName:name withFormatString:@"%i %l"], @"P.J. Testard");
    XCTAssertEqualObjects([f formatName:name withFormatString:@"!%l, %s"], @"Testard,");      // ponctuation littérale
    XCTAssertEqualObjects([f formatName:name withFormatString:@"common"], @"Philomène");
}

- (void)testPlaceFormats
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGDisplayFormatter *f = [[MGDisplayFormatter alloc] initWithConfig:nil database:db];
    MGPlace *montfleury = [db objectWithGrampsID:@"P0004" kind:MGObjectKindPlace];
    XCTAssertEqualObjects([f displayPlace:montfleury date:nil], @"Montfleury, Haute-Vallée, France");

    MGPlaceFormat *first = [[MGPlaceFormat alloc] init];
    first.levels = @"0";
    MGPlaceFormat *reversed = [MGPlaceFormat fullFormat];
    reversed.reverse = YES;
    MGPlaceFormat *populated = [[MGPlaceFormat alloc] init];
    populated.levels = @"p:";
    f.placeFormats = @[first, reversed, populated];
    f.placeFormat = 0;
    XCTAssertEqualObjects([f displayPlace:montfleury date:nil], @"Montfleury");
    f.placeFormat = 1;
    XCTAssertEqualObjects([f displayPlace:montfleury date:nil], @"France, Haute-Vallée, Montfleury");
    f.placeFormat = 2;
    XCTAssertEqualObjects([f displayPlace:montfleury date:nil], @"Montfleury, Haute-Vallée, France");
}

- (void)testPlaceFormatsFile
{
    NSURL *url = [[NSFileManager defaultManager].temporaryDirectory URLByAppendingPathComponent:@"mg-place_formats.xml"];
    [@"<?xml version=\"1.0\" encoding=\"utf-8\"?><place_formats>"
     @"<format name=\"Court\" levels=\"0\" language=\"\" street=\"0\" reverse=\"False\"/>"
     @"<format name=\"Inverse\" levels=\":\" language=\"fr\" street=\"1\" reverse=\"True\"/></place_formats>"
     writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSArray<MGPlaceFormat *> *formats = [MGDisplayFormatter placeFormatsFromURL:url];
    XCTAssertEqual(formats.count, 2u);
    XCTAssertEqualObjects(formats[0].levels, @"0");
    XCTAssertEqualObjects(formats[1].language, @"fr");
    XCTAssertEqual(formats[1].street, 1);
    XCTAssertTrue(formats[1].reverse);
    XCTAssertNil([MGDisplayFormatter placeFormatsFromURL:[url URLByAppendingPathExtension:@"absent"]]);
    [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
}

@end
