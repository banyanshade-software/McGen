//
//  MGFactActionsTests.m
//  McGenCoreTests
//
//  Saisie orientée fait (L1.3). La conformité aux objets de Gramps est vérifiée par le banc
//  (MGCompatibilityBenchTests) ; ici, les règles propres et les outils.
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGDatabaseWriter.h"
#import "MGGrampsConfig.h"
#import "MGFactActions.h"
#import "MGDateParser.h"

@interface MGFactActionsTests : XCTestCase
@property (nonatomic, strong) MGGrampsDatabase *db;
@property (nonatomic, strong) MGDatabaseWriter *writer;
@end

@implementation MGFactActionsTests

- (void)setUp
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    self.db = [[MGGrampsDatabase alloc] initWithDirectoryURL:dir readOnly:NO error:NULL];
    self.writer = [[MGDatabaseWriter alloc] initWithDatabase:self.db config:[[MGGrampsConfig alloc] initWithString:@""]];
}

- (void)tearDown
{
    [self.db close];
}

- (NSString *)h:(NSString *)gid { return [[self.db objectWithGrampsID:gid kind:MGObjectKindPerson] handle]; }

- (MGChangeSet *)run:(BOOL (^)(MGWriteTransaction *t, NSError **e))block
{
    NSError *error = nil;
    MGChangeSet *set = [self.writer performTransaction:@"test" error:&error block:block];
    XCTAssertNotNil(set, @"%@", error);
    return set;
}

- (NSDictionary *)person:(NSString *)gid { return [self.db JSONForHandle:[self h:gid] kind:MGObjectKindPerson error:NULL]; }

- (void)testBirthIndexFollowsGramps
{
    // Octave (I0003) : une seconde naissance ne remplace pas la première ; un participant
    // (déclarant) n'est jamais l'événement de naissance.
    NSString *octave = [self h:@"I0003"], *anatole = [self h:@"I0001"];
    NSInteger before = [[self person:@"I0003"][@"birth_ref_index"] integerValue];
    __block NSString *ev = nil;
    [self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        ev = [t createEventOfType:12 custom:nil date:[MGDateParser dateJSONFromString:@"vers 1932"] place:nil description:nil error:e];
        return ev && [t addEvent:ev toPerson:octave role:MGEventRolePrimary customRole:nil error:e]
                  && [t addEvent:ev toPerson:anatole role:MGEventRoleInformant customRole:nil error:e];
    }];
    XCTAssertEqual([[self person:@"I0003"][@"birth_ref_index"] integerValue], before);
    NSDictionary *a = [self person:@"I0001"];
    NSInteger aBirth = [a[@"birth_ref_index"] integerValue];
    XCTAssertNotEqualObjects(a[@"event_ref_list"][aBirth][@"ref"], ev);
    // Retirer un événement placé avant la naissance décale l'index.
    NSString *first = a[@"event_ref_list"][0][@"ref"];
    [self run:^BOOL(MGWriteTransaction *t, NSError **e) { return [t removePerson:anatole fromEvent:first error:e]; }];
    NSDictionary *a2 = [self person:@"I0001"];
    if (aBirth > 0) XCTAssertEqual([a2[@"birth_ref_index"] integerValue], aBirth - 1);
    else XCTAssertEqual([a2[@"birth_ref_index"] integerValue], -1);
    // Doublon refusé.
    NSError *error = nil;
    XCTAssertNil([self.writer performTransaction:@"x" error:&error block:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t addEvent:ev toPerson:octave role:MGEventRoleWitness customRole:nil error:e];
    }]);
    XCTAssertTrue([error.localizedDescription containsString:@"déjà"]);
}

- (void)testTypeChangeUpdatesIndexes
{
    NSString *octave = [self h:@"I0003"];
    NSDictionary *p = [self person:@"I0003"];
    NSInteger death = [p[@"death_ref_index"] integerValue];
    XCTAssertGreaterThanOrEqual(death, 0);
    NSString *ev = p[@"event_ref_list"][death][@"ref"];
    [self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t updateEvent:ev type:19 custom:nil date:nil place:nil description:@"Inhumation" error:e];
    }];
    XCTAssertEqual([[self person:@"I0003"][@"death_ref_index"] integerValue], -1);
    (void)octave;
}

- (void)testTranscriptionLifecycle
{
    NSString *anatole = [self h:@"I0001"];
    __block NSString *citation = nil, *note = nil;
    [self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSString *ev = [t createEventOfType:37 custom:nil date:nil place:nil description:@"Cultivateur" error:e];
        NSString *repo = [t createRepositoryWithName:@"Archives" error:e];
        NSString *src = [t createSourceWithTitle:@"Recensement 1931" author:nil repository:repo callNumber:@"6M 12" error:e];
        if (!ev || !src || ![t addEvent:ev toPerson:anatole role:MGEventRolePrimary customRole:nil error:e]) return NO;
        citation = [t addCitationToEvent:ev source:src page:@"f° 3" confidence:2 error:e];
        note = citation ? [t setTranscription:@"Testard Anatole, cultivateur" note:nil ofCitation:citation error:e] : nil;
        return note != nil;
    }];
    NSDictionary *n = [self.db JSONForHandle:note kind:MGObjectKindNote error:NULL];
    XCTAssertEqualObjects(n[@"type"][@"value"], @(MGNoteTypeTranscript));
    XCTAssertEqualObjects(n[@"text"][@"string"], @"Testard Anatole, cultivateur");
    // Texte vidé : la note disparaît, et la citation ne la référence plus.
    [self run:^BOOL(MGWriteTransaction *t, NSError **e) { return [t setTranscription:@"" note:note ofCitation:citation error:e] != nil; }];
    XCTAssertNil([self.db JSONForHandle:note kind:MGObjectKindNote error:NULL]);
    XCTAssertEqual([[self.db JSONForHandle:citation kind:MGObjectKindCitation error:NULL][@"note_list"] count], 0u);
}

- (void)testUndoRestoresBase
{
    NSString *anatole = [self h:@"I0001"];
    NSURL *file = [MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures/bench/acte-bapteme.jpg"];
    NSUInteger events = [self.db countOfKind:MGObjectKindEvent], media = [self.db countOfKind:MGObjectKindMedia];
    MGChangeSet *set = [self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSString *place = [t createPlaceWithName:@"Kerlouan" type:14 enclosedBy:nil error:e];
        NSString *ev = [t createEventOfType:42 custom:nil date:[MGDateParser dateJSONFromString:@"1936"] place:place description:nil error:e];
        NSString *src = [t createSourceWithTitle:@"Liste nominative" author:nil repository:nil callNumber:nil error:e];
        NSString *c = ev && src && [t addEvent:ev toPerson:anatole role:MGEventRolePrimary customRole:nil error:e]
            ? [t addCitationToEvent:ev source:src page:@"" confidence:2 error:e] : nil;
        return c && [t addMediaFile:file storedPath:@"acte-bapteme.jpg" toCitation:c rect:@[@0, @0, @50, @50] error:e];
    }];
    XCTAssertEqual([self.db countOfKind:MGObjectKindEvent], events + 1);
    XCTAssertEqual([self.db countOfKind:MGObjectKindMedia], media + 1);
    NSError *error = nil;
    XCTAssertTrue([self.writer applyChangeSet:set reverse:YES error:&error], @"%@", error);
    XCTAssertEqual([self.db countOfKind:MGObjectKindEvent], events);
    XCTAssertEqual([self.db countOfKind:MGObjectKindMedia], media);
}

- (void)testTools
{
    NSURL *base = [NSURL fileURLWithPath:@"/Users/x/Généalogie/actes"];
    XCTAssertEqualObjects([MGWriteTransaction storedPathForFile:[NSURL fileURLWithPath:@"/Users/x/Généalogie/actes/1907/n9.jpg"] mediaBase:base], @"1907/n9.jpg");
    XCTAssertEqualObjects([MGWriteTransaction storedPathForFile:[NSURL fileURLWithPath:@"/Users/x/Bureau/n9.jpg"] mediaBase:base], @"/Users/x/Bureau/n9.jpg");
    NSString *outside = [MGWriteTransaction storedPathForFile:[NSURL fileURLWithPath:@"/Users/x/Généalogie/actes-bis/a.jpg"] mediaBase:base];
    XCTAssertEqualObjects(outside.precomposedStringWithCanonicalMapping, @"/Users/x/Généalogie/actes-bis/a.jpg".precomposedStringWithCanonicalMapping);
    NSURL *file = [MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures/bench/acte-bapteme.jpg"];
    XCTAssertEqual([MGWriteTransaction checksumOfFile:file].length, 32u);
    XCTAssertEqualObjects([MGWriteTransaction checksumOfFile:[NSURL fileURLWithPath:@"/nonexistent/x.jpg"]], @"");
    XCTAssertEqualObjects([MGWriteTransaction MIMETypeOfFile:file], @"image/jpeg");
    XCTAssertEqualObjects([MGWriteTransaction MIMETypeOfFile:[NSURL fileURLWithPath:@"/a/b.pdf"]], @"application/pdf");
    NSArray *expected = @[@10, @20, @60, @50];
    XCTAssertEqualObjects([MGWriteTransaction rectFromNormalizedRegion:CGRectMake(0.1, 0.2, 0.5, 0.3)], expected);
    NSArray *clamped = @[@0, @0, @100, @100];
    XCTAssertEqualObjects([MGWriteTransaction rectFromNormalizedRegion:CGRectMake(-0.2, -0.1, 2, 2)], clamped);
}

@end
