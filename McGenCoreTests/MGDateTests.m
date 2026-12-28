//
//  MGDateTests.m
//  McGenCoreTests
//
//  Les valeurs attendues (sortval) sont celles calculées par Gramps lors de l'import
//  des bases de test : McGen doit les retrouver à l'identique.
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGDate.h"

@interface MGDateTests : XCTestCase
@end

@implementation MGDateTests

- (MGDate *)dateWithCalendar:(NSInteger)cal modifier:(NSInteger)mod quality:(NSInteger)q dateval:(NSArray *)dv text:(NSString *)text
{
    return [[MGDate alloc] initWithJSON:@{@"_class": @"Date", @"calendar": @(cal), @"modifier": @(mod), @"quality": @(q),
                                          @"dateval": dv, @"text": text ?: @"", @"sortval": @0, @"newyear": @0}];
}

/// Tous les événements de toutes les bases de test : sortval recalculé = sortval de Gramps.
- (void)testSortValueMatchesGrampsOnAllFixtures
{
    for (NSString *name in @[@"cases", @"data", @"example"]) {
        MGGrampsDatabase *db = MGOpenFixture(self, name);
        __block NSUInteger checked = 0;
        [db enumerateObjectsOfKind:MGObjectKindEvent usingBlock:^(MGEvent *event, BOOL *stop) {
            MGDate *date = event.date;
            if (!date) return;
            XCTAssertEqual(date.computedSortValue, date.sortValue, @"%@ %@ : %@", name, event.grampsID, date.json);
            checked++;
        }];
        XCTAssertGreaterThan(checked, 0u, @"%@", name);
    }
}

- (void)testSortValuePerCalendar
{
    // Valeurs relevées dans Fixtures/db/cases (calculées par Gramps 6.0.8).
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarGregorian year:1907 month:5 day:14], 2417710);
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarGregorian year:1932 month:2 day:29], 2426767);
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarGregorian year:1975 month:0 day:0], 2442414);
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarJulian year:1700 month:3 day:1], 2342043);
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarFrench year:4 month:8 day:12], 2377157);
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarHebrew year:5600 month:7 day:15], 2393185);
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarIslamic year:1300 month:1 day:1], 2408762);
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarPersian year:1300 month:1 day:1], 2422770);
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarSwedish year:1710 month:2 day:30], 2345695);
    XCTAssertEqual([MGDate sortValueForCalendar:MGCalendarGregorian year:0 month:0 day:0], 0);
}

- (void)testGregorianRoundTrip
{
    for (int64_t sdn = 2000000; sdn < 2500000; sdn += 997) {
        int64_t y, m, d;
        MGGregorianYMD(sdn, &y, &m, &d);
        XCTAssertEqual(MGGregorianSDN(y, m, d), sdn);
    }
}

- (void)testAccessors
{
    MGDate *range = [self dateWithCalendar:0 modifier:MGDateModifierRange quality:0 dateval:@[@0, @0, @1910, @NO, @0, @0, @1912, @NO] text:nil];
    XCTAssertTrue(range.isCompound);
    XCTAssertEqual(range.year, 1910);
    XCTAssertEqual(range.stopYear, 1912);
    XCTAssertFalse(range.isEmpty);

    MGDate *empty = [self dateWithCalendar:0 modifier:0 quality:0 dateval:@[@0, @0, @0, @NO] text:nil];
    XCTAssertTrue(empty.isEmpty);
    XCTAssertEqualObjects(empty.localizedString, @"");

    MGDate *julian = [self dateWithCalendar:MGCalendarJulian modifier:0 quality:0 dateval:@[@1, @3, @1700, @NO] text:nil];
    XCTAssertEqual(julian.gregorianYear, 1700);
}

- (void)testLocalizedString
{
    XCTAssertEqualObjects(([self dateWithCalendar:0 modifier:0 quality:0 dateval:@[@14, @5, @1907, @NO] text:nil].localizedString), @"14 mai 1907");
    XCTAssertEqualObjects(([self dateWithCalendar:0 modifier:0 quality:0 dateval:@[@1, @5, @1900, @NO] text:nil].localizedString), @"1er mai 1900");
    XCTAssertEqualObjects(([self dateWithCalendar:0 modifier:MGDateModifierAbout quality:0 dateval:@[@0, @0, @1975, @NO] text:nil].localizedString), @"vers 1975");
    XCTAssertEqualObjects(([self dateWithCalendar:0 modifier:MGDateModifierBefore quality:0 dateval:@[@3, @3, @1802, @NO] text:nil].localizedString), @"avant le 3 mars 1802");
    XCTAssertEqualObjects(([self dateWithCalendar:0 modifier:MGDateModifierAfter quality:MGDateQualityCalculated dateval:@[@0, @6, @1850, @NO] text:nil].localizedString), @"après juin 1850 (calculée)");
    XCTAssertEqualObjects(([self dateWithCalendar:0 modifier:MGDateModifierRange quality:0 dateval:@[@0, @0, @1910, @NO, @0, @0, @1912, @NO] text:nil].localizedString), @"entre 1910 et 1912");
    XCTAssertEqualObjects(([self dateWithCalendar:0 modifier:MGDateModifierSpan quality:0 dateval:@[@0, @0, @1930, @NO, @0, @0, @1960, @NO] text:nil].localizedString), @"de 1930 à 1960");
    XCTAssertEqualObjects(([self dateWithCalendar:0 modifier:0 quality:MGDateQualityEstimated dateval:@[@0, @0, @1928, @NO] text:nil].localizedString), @"1928 (estimée)");
    XCTAssertEqualObjects(([self dateWithCalendar:MGCalendarFrench modifier:0 quality:0 dateval:@[@12, @8, @4, @NO] text:nil].localizedString), @"12 floréal an IV (républicain)");
    XCTAssertEqualObjects(([self dateWithCalendar:MGCalendarJulian modifier:0 quality:0 dateval:@[@1, @3, @1700, @NO] text:nil].localizedString), @"1er mars 1700 (julien)");
    XCTAssertEqualObjects(([self dateWithCalendar:0 modifier:MGDateModifierTextOnly quality:0 dateval:@[@0, @0, @0, @NO] text:@"au printemps"].localizedString), @"au printemps");
}

@end
