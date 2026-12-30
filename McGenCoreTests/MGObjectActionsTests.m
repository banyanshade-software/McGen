//
//  MGObjectActionsTests.m
//  McGenCoreTests
//
//  Édition des lieux, sources, dépôts, médias, notes et étiquettes (L1.4). La conformité aux
//  objets de Gramps est vérifiée par le banc ; ici, les règles propres à McGen et les filtres.
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGDatabaseWriter.h"
#import "MGGrampsConfig.h"
#import "MGObjectActions.h"
#import "MGFactActions.h"
#import "MGDate.h"
#import "MGPersonIndex.h"

@interface MGObjectActionsTests : XCTestCase
@property (nonatomic, strong) MGGrampsDatabase *db;
@property (nonatomic, strong) MGDatabaseWriter *writer;
@end

@implementation MGObjectActionsTests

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

- (NSString *)h:(NSString *)gid kind:(MGObjectKind)kind { return [[self.db objectWithGrampsID:gid kind:kind] handle]; }

- (NSError *)fail:(BOOL (^)(MGWriteTransaction *t, NSError **e))block
{
    NSError *error = nil;
    XCTAssertNil([self.writer performTransaction:@"x" error:&error block:block]);
    XCTAssertNotNil(error);
    return error;
}

- (void)ok:(BOOL (^)(MGWriteTransaction *t, NSError **e))block
{
    NSError *error = nil;
    XCTAssertNotNil([self.writer performTransaction:@"x" error:&error block:block], @"%@", error);
}

- (void)testPlaceHierarchyRefusesLoops
{
    NSString *france = [self h:@"P0001" kind:MGObjectKindPlace], *dept = [self h:@"P0002" kind:MGObjectKindPlace];
    NSString *town = [self h:@"P0004" kind:MGObjectKindPlace];
    // La France ne peut pas être dans une de ses communes, ni dans elle-même.
    NSError *error = [self fail:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t updatePlace:france name:@"France" type:1 enclosedBy:town latitude:nil longitude:nil code:nil error:e];
    }];
    XCTAssertTrue([error.localizedDescription containsString:@"englobé"]);
    [self fail:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t updatePlace:dept name:@"Haute-Vallée" type:10 enclosedBy:dept latitude:nil longitude:nil code:nil error:e];
    }];
    [self fail:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t updatePlace:town name:@"" type:14 enclosedBy:nil latitude:nil longitude:nil code:nil error:e];
    }];
    // Déplacer la commune directement sous la France, puis la détacher.
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t updatePlace:town name:@"Montfleury" type:14 enclosedBy:france latitude:@"48.1" longitude:@"-1.6" code:@"99" error:e];
    }];
    NSDictionary *p = [self.db JSONForHandle:town kind:MGObjectKindPlace error:NULL];
    XCTAssertEqualObjects(p[@"placeref_list"][0][@"ref"], france);
    XCTAssertEqualObjects(p[@"lat"], @"48.1");
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t updatePlace:town name:@"Montfleury" type:14 enclosedBy:nil latitude:nil longitude:nil code:nil error:e];
    }];
    XCTAssertEqual([[self.db JSONForHandle:town kind:MGObjectKindPlace error:NULL][@"placeref_list"] count], 0u);
}

- (void)testRepositoryRefsKeepMediaType
{
    NSString *source = [self h:@"S0001" kind:MGObjectKindSource], *repo = [self h:@"R0001" kind:MGObjectKindRepository];
    NSDictionary *before = [[self.db JSONForHandle:source kind:MGObjectKindSource error:NULL][@"reporef_list"] firstObject];
    XCTAssertEqualObjects(before[@"ref"], repo);
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t setRepositoryRefs:@[@[repo, @"3 E 12"]] ofSource:source error:e];
    }];
    NSDictionary *after = [[self.db JSONForHandle:source kind:MGObjectKindSource error:NULL][@"reporef_list"] firstObject];
    XCTAssertEqualObjects(after[@"call_number"], @"3 E 12");
    XCTAssertEqualObjects(after[@"media_type"], before[@"media_type"]);
    [self fail:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t setRepositoryRefs:@[@[@"inconnu", @""]] ofSource:source error:e];
    }];
}

- (void)testNotes
{
    NSString *anatole = [self h:@"I0001" kind:MGObjectKindPerson];
    __block NSString *note = nil;
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) {
        note = [t addNoteWithText:@"À vérifier aux archives." type:2 toObject:anatole kind:MGObjectKindPerson error:e];
        return note != nil;
    }];
    XCTAssertTrue([[self.db JSONForHandle:anatole kind:MGObjectKindPerson error:NULL][@"note_list"] containsObject:note]);
    [self fail:^BOOL(MGWriteTransaction *t, NSError **e) { return [t updateNote:note text:@"" type:1 error:e]; }];
    // Une mise en forme est gardée tant que le texte ne change pas.
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSMutableDictionary *n = [t objectWithHandle:note kind:MGObjectKindNote];
        n[@"text"][@"tags"] = [NSMutableArray arrayWithObject:@{@"_class": @"StyledTextTag", @"name": @{@"_class": @"StyledTextTagType", @"value": @0, @"string": @""}, @"value": [NSNull null], @"ranges": @[@[@0, @2]]}];
        return [t commitObject:n kind:MGObjectKindNote error:e];
    }];
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) { return [t updateNote:note text:@"À vérifier aux archives." type:1 error:e]; }];
    XCTAssertEqual([[self.db JSONForHandle:note kind:MGObjectKindNote error:NULL][@"text"][@"tags"] count], 1u);
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) { return [t updateNote:note text:@"Vérifié." type:1 error:e]; }];
    NSDictionary *n = [self.db JSONForHandle:note kind:MGObjectKindNote error:NULL];
    XCTAssertEqual([n[@"text"][@"tags"] count], 0u);
    XCTAssertEqualObjects(n[@"type"][@"value"], @1);
}

- (void)testTagsAndFilter
{
    NSString *anatole = [self h:@"I0001" kind:MGObjectKindPerson];
    NSUInteger existing = [self.db countOfKind:MGObjectKindTag];
    __block NSString *tag = nil;
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) {
        tag = [t createTagWithName:@"À vérifier" color:@"#d03030" error:e];
        return tag && [t setTags:@[tag, tag] ofObject:anatole kind:MGObjectKindPerson error:e];
    }];
    NSDictionary *t = [self.db JSONForHandle:tag kind:MGObjectKindTag error:NULL];
    XCTAssertEqualObjects(t[@"priority"], @(existing));
    XCTAssertEqualObjects(t[@"color"], @"#d03030");
    XCTAssertEqualObjects([self.db JSONForHandle:anatole kind:MGObjectKindPerson error:NULL][@"tag_list"], @[tag]);
    [self fail:^BOOL(MGWriteTransaction *tr, NSError **e) { return [tr setTags:@[@"inconnue"] ofObject:anatole kind:MGObjectKindPerson error:e]; }];
    [self fail:^BOOL(MGWriteTransaction *tr, NSError **e) { return [tr createTagWithName:@"" color:nil error:e] != nil; }];

    // Filtres de la liste.
    MGPersonIndex *index = [[MGPersonIndex alloc] initWithSummaries:[self.db personSummaries]];
    MGPersonFilter *f = [[MGPersonFilter alloc] init];
    XCTAssertTrue(f.isEmpty);
    f.tagHandle = tag;
    NSArray *groups = [index groupsMatchingQuery:nil filter:f];
    XCTAssertEqual(groups.count, 1u);
    XCTAssertEqualObjects([[groups.firstObject persons].firstObject handle], anatole);
    f.tagHandle = nil;
    f.gender = MGGenderFemale;
    for (MGPersonGroup *g in [index groupsMatchingQuery:nil filter:f])
        for (MGPersonSummary *p in g.persons) XCTAssertEqual(p.gender, MGGenderFemale);
    // Anatole (décès en 1975) est décédé ; né en 1907 sans décès, il le serait aussi en 2030.
    f.gender = -1;
    f.living = MGLivingDeceased;
    NSMutableSet *deceased = [NSMutableSet set];
    for (MGPersonGroup *g in [index groupsMatchingQuery:nil filter:f]) for (MGPersonSummary *p in g.persons) [deceased addObject:p.handle];
    XCTAssertTrue([deceased containsObject:anatole]);
    f.living = MGLivingAlive;
    for (MGPersonGroup *g in [index groupsMatchingQuery:nil filter:f])
        for (MGPersonSummary *p in g.persons) XCTAssertFalse([deceased containsObject:p.handle]);
    MGPersonSummary *old = [[MGPersonSummary alloc] initWithHandle:@"x" grampsID:@"X" givenName:@"" surname:@"" gender:MGGenderMale
        birthDate:[[MGDate alloc] initWithJSON:@{@"dateval": @[@0, @0, @1907, @NO], @"modifier": @0, @"quality": @0, @"calendar": @0, @"sortval": @1}]
        deathDate:nil];
    f.currentYear = 2000;
    XCTAssertFalse([f isDeceased:old]);
    f.currentYear = 2030;
    XCTAssertTrue([f isDeceased:old]);
}

- (void)testMediaUpdateRecomputesChecksum
{
    NSString *media = [self h:@"O0002" kind:MGObjectKindMedia];
    NSURL *file = [MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures/bench/acte-bapteme.jpg"];
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t updateMedia:media path:@"acte-bapteme.jpg" description:@"Acte" date:nil fileURL:file error:e];
    }];
    NSDictionary *m = [self.db JSONForHandle:media kind:MGObjectKindMedia error:NULL];
    XCTAssertEqualObjects(m[@"checksum"], [MGWriteTransaction checksumOfFile:file]);
    XCTAssertEqualObjects(m[@"mime"], @"image/jpeg");
    // Fichier introuvable : chemin changé, type et somme gardés.
    [self ok:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t updateMedia:media path:@"ailleurs.jpg" description:@"Acte" date:nil fileURL:[NSURL fileURLWithPath:@"/nonexistent/a.jpg"] error:e];
    }];
    NSDictionary *m2 = [self.db JSONForHandle:media kind:MGObjectKindMedia error:NULL];
    XCTAssertEqualObjects(m2[@"path"], @"ailleurs.jpg");
    XCTAssertEqualObjects(m2[@"checksum"], m[@"checksum"]);
}

@end
