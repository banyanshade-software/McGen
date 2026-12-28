//
//  MGGrampsDatabaseTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import <sqlite3.h>
#import "MGTestSupport.h"
#import "MGGrampsEnums.h"

@interface MGGrampsDatabaseTests : XCTestCase
@end

@implementation MGGrampsDatabaseTests

#pragma mark - Ouverture

- (void)testOpenCasesFixture
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    XCTAssertNotNil(db);
    XCTAssertEqualObjects(db.treeName, @"cases");
    XCTAssertEqual(db.schemaVersion, 21);
    XCTAssertTrue(db.readOnly);
    XCTAssertEqual([db countOfKind:MGObjectKindPerson], 5u);
    XCTAssertEqual([db countOfKind:MGObjectKindFamily], 1u);
    XCTAssertEqual([db countOfKind:MGObjectKindEvent], 17u);
    XCTAssertEqual([db countOfKind:MGObjectKindPlace], 4u);
    XCTAssertEqual([db countOfKind:MGObjectKindCitation], 2u);
    XCTAssertEqual([db countOfKind:MGObjectKindSource], 2u);
    XCTAssertEqual([db countOfKind:MGObjectKindMedia], 1u);
    XCTAssertEqual([db countOfKind:MGObjectKindNote], 2u);
    XCTAssertEqual([db countOfKind:MGObjectKindRepository], 1u);
    XCTAssertEqual([db countOfKind:MGObjectKindTag], 1u);
}

- (void)testOpenExampleFixture
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"example");
    XCTAssertEqual([db countOfKind:MGObjectKindPerson], 2157u);
    XCTAssertEqual([db handlesOfKind:MGObjectKindPerson].count, 2157u);
}

- (void)testNotADatabase
{
    NSError *error = nil;
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:[NSURL fileURLWithPath:NSTemporaryDirectory()] readOnly:YES error:&error];
    XCTAssertNil(db);
    XCTAssertEqualObjects(error.domain, MGGrampsErrorDomain);
    XCTAssertEqual(error.code, MGGrampsErrorNotADatabase);
    XCTAssertFalse([MGGrampsDatabase isGrampsDatabaseDirectory:[NSURL fileURLWithPath:NSTemporaryDirectory()]]);
    XCTAssertTrue([MGGrampsDatabase isGrampsDatabaseDirectory:MGFixtureDatabaseURL(@"cases")]);
}

- (void)testUnsupportedBackend
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    [@"bsddb" writeToURL:[dir URLByAppendingPathComponent:@"database.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSError *error = nil;
    XCTAssertNil([[MGGrampsDatabase alloc] initWithDirectoryURL:dir readOnly:YES error:&error]);
    XCTAssertEqual(error.code, MGGrampsErrorUnsupportedBackend);
}

- (void)testUnsupportedSchema
{
    for (NSString *version in @[@"20", @"22"]) {
        NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
        sqlite3 *db = NULL;
        XCTAssertEqual(sqlite3_open([dir URLByAppendingPathComponent:@"sqlite.db"].fileSystemRepresentation, &db), SQLITE_OK);
        NSString *sql = [NSString stringWithFormat:@"UPDATE metadata SET json_data = '{\"type\": \"str\", \"value\": \"%@\"}' WHERE setting = 'version'", version];
        XCTAssertEqual(sqlite3_exec(db, sql.UTF8String, NULL, NULL, NULL), SQLITE_OK);
        sqlite3_close(db);

        NSError *error = nil;
        XCTAssertNil([[MGGrampsDatabase alloc] initWithDirectoryURL:dir readOnly:YES error:&error]);
        XCTAssertEqual(error.code, MGGrampsErrorUnsupportedSchema);
        XCTAssertTrue([error.localizedDescription containsString:version]);
    }
}

/// En lecture seule, le fichier de la base n'est pas modifié.
- (void)testReadOnlyDoesNotModifyFile
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    NSURL *file = [dir URLByAppendingPathComponent:@"sqlite.db"];
    NSData *before = [NSData dataWithContentsOfURL:file];
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:dir readOnly:YES error:NULL];
    XCTAssertNotNil([db personSummaries]);
    [db enumerateObjectsOfKind:MGObjectKindEvent usingBlock:^(MGEvent *e, BOOL *stop) {}];
    [db close];
    XCTAssertEqualObjects([NSData dataWithContentsOfURL:file], before);
    NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir.path error:NULL];
    XCTAssertEqualObjects([NSSet setWithArray:files], ([NSSet setWithArray:@[@"sqlite.db", @"name.txt", @"database.txt"]]));
}

#pragma mark - Métadonnées

- (void)testMetadata
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    XCTAssertEqualObjects(db.mediaPath, @"../..");
    XCTAssertEqualObjects([db metadataValueForKey:@"version"], @"21");
    XCTAssertEqualObjects([db metadataValueForKey:@"event_names"], @[@"Conscription"]);
    NSDictionary *researcher = [db metadataValueForKey:@"researcher"];
    XCTAssertEqualObjects(researcher[@"name"], @"McGen Tests");
    XCTAssertNil([db metadataValueForKey:@"nonexistent"]);
}

#pragma mark - Objets

- (void)testPerson
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGPerson *jean = [db objectWithGrampsID:@"I0001" kind:MGObjectKindPerson];
    XCTAssertNotNil(jean);
    XCTAssertEqual(jean.gender, MGGenderMale);
    XCTAssertEqualObjects(jean.primaryName.firstName, @"Anatole Gédéon");
    XCTAssertEqualObjects(jean.primaryName.call, @"Anatole");
    XCTAssertEqualObjects(jean.primaryName.primarySurname, @"Testard");
    XCTAssertEqual(jean.primaryName.type.value, 2);
    XCTAssertEqualObjects(jean.primaryName.type.localizedName, @"Nom de naissance");
    XCTAssertEqual(jean.alternateNames.count, 1u);
    XCTAssertEqualObjects(jean.alternateNames.firstObject.firstName, @"Tatole");
    XCTAssertEqual(jean.eventRefs.count, 4u);
    XCTAssertEqual(jean.familyHandles.count, 1u);
    XCTAssertEqual(jean.parentFamilyHandles.count, 0u);
    XCTAssertEqual(jean.tagHandles.count, 1u);
    XCTAssertEqualObjects(jean.attributes.firstObject.value, @"Le petit");

    MGEvent *birth = [db eventWithHandle:jean.birthRef.ref];
    XCTAssertEqual(birth.type.value, MGEventTypeBirth);
    XCTAssertEqualObjects(birth.type.localizedName, @"Naissance");
    XCTAssertEqualObjects(birth.date.localizedString, @"14 mai 1907");
    MGEvent *death = [db eventWithHandle:jean.deathRef.ref];
    XCTAssertEqual(death.type.value, MGEventTypeDeath);
    XCTAssertEqualObjects(death.date.localizedString, @"vers 1975");

    // Cache : même instance
    XCTAssertTrue([db personWithHandle:jean.handle] == [db personWithHandle:jean.handle]);
    XCTAssertNil([db personWithHandle:@"inexistant"]);
}

- (void)testFamily
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGFamily *family = [db objectWithGrampsID:@"F0001" kind:MGObjectKindFamily];
    MGPerson *jean = [db objectWithGrampsID:@"I0001" kind:MGObjectKindPerson];
    MGPerson *marie = [db objectWithGrampsID:@"I0002" kind:MGObjectKindPerson];
    MGPerson *paul = [db objectWithGrampsID:@"I0003" kind:MGObjectKindPerson];
    XCTAssertEqualObjects(family.fatherHandle, jean.handle);
    XCTAssertEqualObjects(family.motherHandle, marie.handle);
    XCTAssertEqualObjects(family.childHandles, @[paul.handle]);
    XCTAssertEqual(family.childRefs.firstObject.fatherRelation.value, MGChildRefBirth);
    XCTAssertEqual(family.relationType.value, MGFamilyRelMarried);
    XCTAssertEqualObjects([family spouseHandleOf:jean.handle], marie.handle);
    XCTAssertEqualObjects([family spouseHandleOf:marie.handle], jean.handle);
    XCTAssertNil([family spouseHandleOf:paul.handle]);
    XCTAssertEqualObjects(paul.parentFamilyHandles, @[family.handle]);

    MGEventRef *marriageRef = family.eventRefs.firstObject;
    XCTAssertEqual(marriageRef.role.value, MGEventRoleFamily);
    MGEvent *marriage = [db eventWithHandle:marriageRef.ref];
    XCTAssertEqual(marriage.type.value, MGEventTypeMarriage);
}

- (void)testCustomEventType
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGEvent *e = [db objectWithGrampsID:@"E0007" kind:MGObjectKindEvent];
    XCTAssertTrue(e.type.isCustom);
    XCTAssertEqualObjects(e.type.localizedName, @"Conscription");
}

- (void)testCitationTranscriptAndImage
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGEvent *marriage = [db objectWithGrampsID:@"E0004" kind:MGObjectKindEvent];
    MGCitation *citation = [db citationWithHandle:marriage.citationHandles.firstObject];
    XCTAssertEqualObjects(citation.page, @"Mariages 1930, acte n° 21");
    XCTAssertEqual(citation.confidence, 2);

    MGSource *source = [db sourceWithHandle:citation.sourceHandle];
    XCTAssertEqualObjects(source.title, @"Valbrune — État civil");
    MGRepository *repo = [db repositoryWithHandle:source.repoRefs.firstObject.ref];
    XCTAssertEqualObjects(repo.name, @"Archives départementales de Haute-Vallée");

    MGNote *note = [db noteWithHandle:citation.noteHandles.firstObject];
    XCTAssertTrue(note.isTranscript);
    XCTAssertTrue([note.text hasPrefix:@"L'an mil neuf cent trente, le vingt septembre"]);

    MGMediaRef *mediaRef = citation.mediaRefs.firstObject;
    XCTAssertTrue(mediaRef.hasRegion);
    CGRect r = mediaRef.normalizedRegion;
    XCTAssertEqualWithAccuracy(r.origin.x, 0.10, 1e-9);
    XCTAssertEqualWithAccuracy(r.origin.y, 0.20, 1e-9);
    XCTAssertEqualWithAccuracy(r.size.width, 0.50, 1e-9);
    XCTAssertEqualWithAccuracy(r.size.height, 0.60, 1e-9);

    MGMedia *media = [db mediaWithHandle:mediaRef.ref];
    XCTAssertTrue(media.isImage);
    XCTAssertEqualObjects(media.path, @"actes/acte-mariage.png");
}

- (void)testPlaceHierarchy
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGPlace *valbrune = [db objectWithGrampsID:@"P0003" kind:MGObjectKindPlace];
    XCTAssertEqualObjects(valbrune.name, @"Valbrune");
    XCTAssertEqualObjects(valbrune.latitudeString, @"45.5000");
    XCTAssertEqualObjects(valbrune.longitudeString, @"2.5000");
    MGPlace *dept = [db placeWithHandle:valbrune.enclosingPlaceHandle];
    XCTAssertEqualObjects(dept.name, @"Haute-Vallée");
    MGPlace *country = [db placeWithHandle:dept.enclosingPlaceHandle];
    XCTAssertEqualObjects(country.name, @"France");
    XCTAssertEqual(country.placeType.value, MGPlaceTypeCountry);
    XCTAssertNil(country.enclosingPlaceHandle);
}

- (void)testBacklinks
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGEvent *marriage = [db objectWithGrampsID:@"E0004" kind:MGObjectKindEvent];
    MGPerson *temoin = [db objectWithGrampsID:@"I0004" kind:MGObjectKindPerson];
    MGFamily *family = [db objectWithGrampsID:@"F0001" kind:MGObjectKindFamily];

    NSArray *persons = [[db backlinksToHandle:marriage.handle grampsClass:@"Person"] valueForKey:@"handle"];
    XCTAssertEqualObjects(persons, @[temoin.handle]);
    NSArray *families = [[db backlinksToHandle:marriage.handle grampsClass:@"Family"] valueForKey:@"handle"];
    XCTAssertEqualObjects(families, @[family.handle]);
    XCTAssertEqual([db backlinksToHandle:marriage.handle grampsClass:nil].count, 2u);

    MGEventRef *ref = nil;
    for (MGEventRef *r in temoin.eventRefs) if ([r.ref isEqualToString:marriage.handle]) ref = r;
    XCTAssertEqual(ref.role.value, MGEventRoleWitness);
    XCTAssertEqualObjects(ref.role.localizedName, @"Témoin");
}

#pragma mark - Index

- (void)testPersonSummaries
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    NSArray<MGPersonSummary *> *summaries = [db personSummaries];
    XCTAssertEqual(summaries.count, 5u);
    MGPersonSummary *jean = nil;
    for (MGPersonSummary *s in summaries) if ([s.grampsID isEqualToString:@"I0001"]) jean = s;
    XCTAssertEqualObjects(jean.givenName, @"Anatole Gédéon");
    XCTAssertEqualObjects(jean.surname, @"Testard");
    XCTAssertEqual(jean.gender, MGGenderMale);
    XCTAssertEqual(jean.birthDate.year, 1907);
    XCTAssertEqual(jean.deathDate.year, 1975);
}

- (void)testPersonSummariesPerformance
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"example");
    [self measureBlock:^{
        NSArray *summaries = [db personSummaries];
        XCTAssertEqual(summaries.count, 2157u);
    }];
}

#pragma mark - Médias

- (void)testMediaResolution
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    // media-path = "../.." relatif au répertoire de la base → Fixtures/
    NSURL *expectedBase = [[MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures" isDirectory:YES] URLByStandardizingPath];
    XCTAssertEqualObjects(db.resolvedMediaBaseURL.path, expectedBase.path);
    NSURL *acte = [db resolvedURLForMediaPath:@"actes/acte-mariage.png"];
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:acte.path], @"%@", acte.path);

    XCTAssertEqualObjects([db resolvedURLForMediaPath:@"/tmp/x.jpg"].path, @"/tmp/x.jpg");
    XCTAssertEqualObjects([db resolvedURLForMediaPath:@"https://example.org/a.jpg"].absoluteString, @"https://example.org/a.jpg");
}

@end
