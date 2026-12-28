//
//  MGModelTests.m
//  McGenCoreTests
//
//  Préservation du JSON d'origine : principe fondateur pour la compatibilité en écriture.
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGGrampsEnums.h"

@interface MGModelTests : XCTestCase
@end

@implementation MGModelTests

/// JSON → objet → JSON : identique pour tous les objets de toutes les bases de test.
- (void)testJSONRoundTripOnAllFixtures
{
    for (NSString *name in @[@"cases", @"data", @"example"]) {
        MGGrampsDatabase *db = MGOpenFixture(self, name);
        for (NSNumber *kind in MGAllObjectKinds()) {
            [db enumerateObjectsOfKind:kind.integerValue usingBlock:^(MGGrampsObject *obj, BOOL *stop) {
                NSDictionary *original = [db JSONForHandle:obj.handle kind:kind.integerValue error:NULL];
                // Accès à toutes les propriétés exposées : elles ne doivent rien modifier.
                (void)obj.grampsID; (void)obj.tagHandles; (void)obj.change;
                NSData *data = [obj JSONDataWithError:NULL];
                XCTAssertNotNil(data);
                id reparsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                XCTAssertEqualObjects(reparsed, original, @"%@ %@", name, obj.grampsID);
            }];
        }
    }
}

- (void)testUnknownKeysArePreserved
{
    NSDictionary *json = @{@"_class": @"Person", @"handle": @"h1", @"gramps_id": @"I9999",
                           @"future_field": @{@"a": @[@1, @2, @{@"b": @"c"}]},
                           @"primary_name": @{@"_class": @"Name", @"first_name": @"Philomène", @"new_name_field": @YES,
                                              @"surname_list": @[]}};
    MGPerson *p = [[MGPerson alloc] initWithJSON:json];
    XCTAssertEqualObjects(p.primaryName.firstName, @"Philomène");
    XCTAssertEqualObjects(p.json, json);
    id reparsed = [NSJSONSerialization JSONObjectWithData:[p JSONDataWithError:NULL] options:0 error:NULL];
    XCTAssertEqualObjects(reparsed, json);
}

/// Les objets secondaires partagent le dictionnaire de leur parent (une modification future s'y répercute).
- (void)testSecondaryObjectsShareParentStorage
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGPerson *jean = [db objectWithGrampsID:@"I0001" kind:MGObjectKindPerson];
    MGName *name = jean.primaryName;
    XCTAssertTrue(name.json == jean.json[@"primary_name"]);
}

- (void)testTolerantAccessors
{
    MGPerson *p = [[MGPerson alloc] initWithJSON:@{@"_class": @"Person", @"gender": @"oops", @"event_ref_list": @"not a list"}];
    XCTAssertEqual(p.gender, MGGenderFemale);   // valeur par défaut 0
    XCTAssertEqual(p.eventRefs.count, 0u);
    XCTAssertNil(p.primaryName);
    XCTAssertEqual(p.birthRefIndex, -1);
    XCTAssertNil(p.birthRef);
    XCTAssertEqualObjects(p.handle, @"");
}

- (void)testMediaRefWholeImage
{
    MGMediaRef *none = [[MGMediaRef alloc] initWithJSON:@{@"ref": @"x", @"rect": [NSNull null]}];
    XCTAssertFalse(none.hasRegion);
    XCTAssertTrue(CGRectEqualToRect(none.normalizedRegion, CGRectMake(0, 0, 1, 1)));
    MGMediaRef *full = [[MGMediaRef alloc] initWithJSON:@{@"ref": @"x", @"rect": @[@0, @0, @100, @100]}];
    XCTAssertFalse(full.hasRegion);
}

- (void)testNameSurnames
{
    MGName *name = [[MGName alloc] initWithJSON:@{@"first_name": @"Isidore", @"surname_list": @[
        @{@"surname": @"La Fontaine", @"prefix": @"de", @"primary": @NO, @"connector": @""},
        @{@"surname": @"Testard", @"prefix": @"", @"primary": @YES, @"connector": @""}]}];
    XCTAssertEqualObjects(name.primarySurname, @"Testard");
    XCTAssertEqualObjects(name.fullSurname, @"de La Fontaine Testard");
}

#pragma mark - Types énumérés

- (void)testEnumTables
{
    XCTAssertEqualObjects([MGGrampsType localizedNameForValue:MGEventTypeBirth grampsClass:@"EventType"], @"Naissance");
    XCTAssertEqualObjects([MGGrampsType englishNameForValue:MGEventTypeBirth grampsClass:@"EventType"], @"Birth");
    XCTAssertEqualObjects([MGGrampsType localizedNameForValue:MGEventTypeMarriage grampsClass:@"EventType"], @"Mariage");
    XCTAssertEqualObjects([MGGrampsType englishNameForValue:MGNoteTypeTranscript grampsClass:@"NoteType"], @"Transcript");
    XCTAssertEqualObjects([MGGrampsType englishNameForValue:MGEventRoleWitness grampsClass:@"EventRoleType"], @"Witness");
    XCTAssertEqualObjects([MGGrampsType englishNameForValue:MGChildRefAdopted grampsClass:@"ChildRefType"], @"Adopted");
    XCTAssertEqualObjects([MGGrampsType englishNameForValue:MGPlaceTypeCountry grampsClass:@"PlaceType"], @"Country");
    XCTAssertNil([MGGrampsType localizedNameForValue:9999 grampsClass:@"EventType"]);

    // Les constantes Objective-C correspondent aux libellés Gramps.
    NSDictionary *expected = @{@(MGEventTypeBaptism): @"Baptism", @(MGEventTypeBurial): @"Burial",
                               @(MGEventTypeCensus): @"Census", @(MGEventTypeOccupation): @"Occupation",
                               @(MGEventTypeResidence): @"Residence", @(MGEventTypeDivorce): @"Divorce",
                               @(MGEventTypeChristening): @"Christening", @(MGEventTypeCremation): @"Cremation",
                               @(MGEventTypeStillbirth): @"Stillbirth", @(MGEventTypeDeath): @"Death"};
    [expected enumerateKeysAndObjectsUsingBlock:^(NSNumber *value, NSString *eng, BOOL *stop) {
        XCTAssertEqualObjects([MGGrampsType englishNameForValue:value.integerValue grampsClass:@"EventType"], eng);
    }];
}

@end
