//
//  MGFactDescriberTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGFactDescriber.h"
#import "MGGrampsEnums.h"

@interface MGFactDescriberTests : XCTestCase
@end

@implementation MGFactDescriberTests

- (MGDate *)date:(NSInteger)y month:(NSInteger)m day:(NSInteger)d modifier:(MGDateModifier)mod
{
    return [[MGDate alloc] initWithJSON:@{@"calendar": @0, @"modifier": @(mod), @"quality": @0,
                                          @"dateval": @[@(d), @(m), @(y), @NO], @"text": @"",
                                          @"sortval": @([MGDate sortValueForCalendar:0 year:y month:m day:d])}];
}

- (void)testAges
{
    MGDate *birth = [self date:1907 month:5 day:14 modifier:MGDateModifierNone];
    XCTAssertEqualObjects([MGFactDescriber ageFromDate:birth toDate:[self date:1975 month:5 day:13 modifier:MGDateModifierNone]], @"67 ans");
    XCTAssertEqualObjects([MGFactDescriber ageFromDate:birth toDate:[self date:1975 month:5 day:14 modifier:MGDateModifierNone]], @"68 ans");
    XCTAssertEqualObjects([MGFactDescriber ageFromDate:birth toDate:[self date:1908 month:6 day:1 modifier:MGDateModifierNone]], @"1 an");
    XCTAssertEqualObjects([MGFactDescriber ageFromDate:birth toDate:[self date:1907 month:12 day:1 modifier:MGDateModifierNone]], @"6 mois");
    XCTAssertEqualObjects([MGFactDescriber ageFromDate:birth toDate:[self date:1907 month:5 day:15 modifier:MGDateModifierNone]], @"1 jour");
    XCTAssertEqualObjects([MGFactDescriber ageFromDate:birth toDate:[self date:1975 month:0 day:0 modifier:MGDateModifierAbout]], @"environ 68 ans");
    XCTAssertNil([MGFactDescriber ageFromDate:birth toDate:[self date:1900 month:1 day:1 modifier:MGDateModifierNone]]);
    XCTAssertNil([MGFactDescriber ageFromDate:nil toDate:birth]);
}

- (void)testLabels
{
    XCTAssertEqualObjects([MGFactDescriber siblingLabelForGender:MGGenderFemale half:YES], @"demi-sœur");
    XCTAssertEqualObjects([MGFactDescriber siblingLabelForGender:MGGenderMale half:NO], @"frère");
    XCTAssertEqualObjects([MGFactDescriber possessiveForRelative:MGRelativeChild gender:MGGenderFemale], @"sa fille");
    XCTAssertEqualObjects([MGFactDescriber possessiveForRelative:MGRelativeSpouse gender:MGGenderMale], @"son époux");
    XCTAssertEqualObjects([MGFactDescriber spouseLabelForGender:MGGenderFemale], @"Épouse");
    XCTAssertEqualObjects([MGFactDescriber confidenceLabel:3], @"élevée");
    MGGrampsType *adopted = [[MGGrampsType alloc] initWithJSON:@{@"_class": @"ChildRefType", @"value": @(MGChildRefAdopted), @"string": @""}];
    XCTAssertEqualObjects([MGFactDescriber filiationLabel:adopted gender:MGGenderFemale], @"adoptée");
    MGGrampsType *birth = [[MGGrampsType alloc] initWithJSON:@{@"_class": @"ChildRefType", @"value": @(MGChildRefBirth), @"string": @""}];
    XCTAssertNil([MGFactDescriber filiationLabel:birth gender:MGGenderMale]);
}

- (void)testFactTitles
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGFactService *service = [[MGFactService alloc] initWithDatabase:db];
    NSString *anatole = [[db objectWithGrampsID:@"I0001" kind:MGObjectKindPerson] handle];
    NSString *witness = [[db objectWithGrampsID:@"I0004" kind:MGObjectKindPerson] handle];
    NSMutableDictionary *titles = [NSMutableDictionary dictionary];
    for (MGFact *f in [service factsForPersonHandle:anatole includeContext:YES]) {
        MGPerson *rel = f.relativeHandle ? [db personWithHandle:f.relativeHandle] : nil;
        titles[f.event.grampsID] = [MGFactDescriber titleForFact:f relativeGender:rel.gender];
    }
    XCTAssertEqualObjects(titles[@"E0001"], @"Naissance");
    XCTAssertEqualObjects(titles[@"E0004"], @"Mariage");
    XCTAssertEqualObjects(titles[@"E0005"], @"Naissance de son fils");
    XCTAssertEqualObjects(titles[@"E0019"], @"Décès de son fils");
    XCTAssertEqualObjects(titles[@"E0007"], @"Conscription");   // type personnalisé

    for (MGFact *f in [service factsForPersonHandle:witness includeContext:NO]) {
        titles[f.event.grampsID] = [MGFactDescriber titleForFact:f relativeGender:MGGenderUnknown];
    }
    XCTAssertEqualObjects(titles[@"E0004"], @"Mariage (témoin)");
    XCTAssertEqualObjects(titles[@"E0001"], @"Naissance (déclarant)");
}

@end
