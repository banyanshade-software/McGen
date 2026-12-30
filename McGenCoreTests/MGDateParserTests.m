//
//  MGDateParserTests.m
//  McGenCoreTests
//
//  L'analyseur de dates de McGen comparé à celui de Gramps en français
//  (Fixtures/dates/gramps-fr.json, produit par Fixtures/make-bench.sh).
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGDateParser.h"

@interface MGDateParserTests : XCTestCase
@end

@implementation MGDateParserTests

/// Saisies que McGen comprend mieux que Gramps (Gramps les garde en texte seul) :
/// résultat attendu [calendrier, modificateur, qualité, jour, mois, année].
+ (NSDictionary<NSString *, NSArray *> *)extensions
{
    return @{
        @"1er mai 1907": @[@0, @0, @0, @1, @5, @1907],
        @"1er janvier 1800": @[@0, @0, @0, @1, @1, @1800],
        @"depuis 1850": @[@0, @7, @0, @0, @0, @1850],
        @"jusqu'à 1850": @[@0, @8, @0, @0, @0, @1850],
        @"estimé 1850": @[@0, @0, @1, @0, @0, @1850],
        @"calculé 1850": @[@0, @0, @2, @0, @0, @1850],
        @"12 thermidor an IV": @[@3, @0, @0, @12, @11, @4],
        @"12 thermidor an 4": @[@3, @0, @0, @12, @11, @4],
        @"1 vendémiaire an II": @[@3, @0, @0, @1, @1, @2],
        @"12 brumaire an VIII": @[@3, @0, @0, @12, @2, @8],
        @"vendémiaire an 4 (révolutionnaire)": @[@3, @0, @0, @0, @1, @4],
        @"12 thermidor an IV (révolutionnaire)": @[@3, @0, @0, @12, @11, @4],
        @"3 nivose 8 (révolutionnaire)": @[@3, @0, @0, @3, @4, @8],
        @"aout 1850": @[@0, @0, @0, @0, @8, @1850],
        @"~1850": @[@0, @3, @0, @0, @0, @1850],
        // Non pris en charge par McGen (texte seul) alors que Gramps les interprète.
        @"2 février 1795 (hébreu)": @[@0, @6, @0, @0, @0, @0],
        @"14 mai 1907 avant notre ère": @[@0, @6, @0, @0, @0, @0],
    };
}

- (void)testAgainstGrampsFrenchParser
{
    NSURL *url = [MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures/dates/gramps-fr.json"];
    NSArray *cases = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:url] options:0 error:NULL];
    XCTAssertGreaterThan(cases.count, 80u);
    NSDictionary *extensions = [[self class] extensions];
    for (NSDictionary *c in cases) {
        NSString *input = c[@"input"];
        NSDictionary *date = [MGDateParser dateJSONFromString:input];
        NSArray *ext = extensions[input];
        if (ext) {
            NSArray *got = @[date[@"calendar"], date[@"modifier"], date[@"quality"], date[@"dateval"][0], date[@"dateval"][1], date[@"dateval"][2]];
            XCTAssertEqualObjects(got, ext, @"« %@ »", input);
            continue;
        }
        NSDictionary *expected = c[@"date"];
        for (NSString *key in @[@"calendar", @"modifier", @"quality", @"text", @"sortval", @"newyear"]) {
            XCTAssertEqualObjects(date[key], expected[key], @"« %@ » : %@", input, key);
        }
        NSMutableArray *val = [date[@"dateval"] mutableCopy];
        for (NSUInteger i = 3; i < val.count; i += 4) val[i] = @([val[i] boolValue]);
        XCTAssertEqualObjects(val, expected[@"dateval"], @"« %@ » : dateval", input);
    }
}

- (void)testEmptyAndComponents
{
    NSDictionary *empty = [MGDateParser dateJSONFromString:@"  "];
    XCTAssertEqualObjects(empty[@"sortval"], @0);
    XCTAssertEqualObjects(empty[@"modifier"], @0);
    XCTAssertEqualObjects(empty[@"text"], @"");
    NSDictionary *r = [MGDateParser dateJSONWithCalendar:MGCalendarGregorian modifier:MGDateModifierRange quality:MGDateQualityNone
                                                     day:0 month:0 year:1850 stopDay:0 stopMonth:0 stopYear:1860 text:@""];
    XCTAssertEqual([r[@"dateval"] count], 8u);
    XCTAssertTrue([MGDateParser isValidDay:29 month:2 year:1904 calendar:MGCalendarGregorian]);
    XCTAssertFalse([MGDateParser isValidDay:29 month:2 year:1900 calendar:MGCalendarGregorian]);
    XCTAssertTrue([MGDateParser isValidDay:29 month:2 year:1900 calendar:MGCalendarJulian]);
    XCTAssertFalse([MGDateParser isValidDay:31 month:4 year:1900 calendar:MGCalendarGregorian]);
}

@end
