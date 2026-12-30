//
//  MGEditActionsTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGEditActions.h"
#import "MGGrampsConfig.h"
#import "MGFamilyGraph.h"

@interface MGEditActionsTests : XCTestCase
@property (nonatomic, strong) NSURL *directory;
@property (nonatomic, strong) MGGrampsDatabase *db;
@property (nonatomic, strong) MGDatabaseWriter *writer;
@end

@implementation MGEditActionsTests

- (void)setUp
{
    self.directory = [[NSFileManager defaultManager].temporaryDirectory URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
    [[NSFileManager defaultManager] copyItemAtURL:MGFixtureDatabaseURL(@"cases") toURL:self.directory error:NULL];
    self.db = [[MGGrampsDatabase alloc] initWithDirectoryURL:self.directory readOnly:NO error:NULL];
    self.writer = [[MGDatabaseWriter alloc] initWithDatabase:self.db config:[[MGGrampsConfig alloc] initWithString:@""]];
}

- (void)tearDown
{
    [self.db close];
    [[NSFileManager defaultManager] removeItemAtURL:self.directory error:NULL];
}

- (NSString *)h:(NSString *)gid { return [[self.db objectWithGrampsID:gid kind:MGObjectKindPerson] handle]; }

- (MGFamilyGraph *)graph
{
    return [[MGFamilyGraph alloc] initWithSummaries:[self.db personSummaries] families:[self.db familyLinks]];
}

- (BOOL)run:(BOOL (^)(MGWriteTransaction *t, NSError **e))block error:(NSError **)error
{
    return [self.writer performTransaction:@"test" error:error block:block] != nil;
}

- (void)testSpouseAndChildren
{
    __block NSString *wife = nil;
    NSString *octave = [self h:@"I0003"];
    XCTAssertTrue([self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        wife = [t createPersonWithGiven:@"Germaine" surname:@"Lambert" gender:MGGenderFemale error:e];
        return wife && [t addSpouse:wife toPerson:octave error:e];
    } error:NULL]);
    MGGraphUnion *u = [[self graph] unionsOf:octave].firstObject;
    XCTAssertEqualObjects(u.spouseHandle, wife);
    // Octave est un homme : il est le père de la nouvelle famille.
    XCTAssertEqualObjects([[self graph] unionsOf:wife].firstObject.familyHandle, u.familyHandle);
    __block NSString *child = nil;
    XCTAssertTrue([self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        child = [t createPersonWithGiven:@"Jules" surname:@"Testard" gender:MGGenderMale error:e];
        return child && [t addChild:child toPerson:octave family:nil error:e];   // sa seule union
    } error:NULL]);
    XCTAssertEqualObjects([[self graph] fatherOf:child], octave);
    XCTAssertEqualObjects([[self graph] motherOf:child], wife);
}

- (void)testChildNeedsUnionChoiceWhenSeveral
{
    NSString *zephirine = [self h:@"I0002"];   // deux unions
    NSError *error = nil;
    XCTAssertFalse([self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSString *c = [t createPersonWithGiven:@"Lucie" surname:@"X" gender:MGGenderFemale error:e];
        return [t addChild:c toPerson:zephirine family:nil error:e];
    } error:&error]);
    XCTAssertTrue([error.localizedDescription containsString:@"union"]);
    // Rien n'a été créé (transaction annulée).
    XCTAssertEqual([self.db countOfKind:MGObjectKindPerson], 7u);
}

- (void)testParentCannotBeOwnChild
{
    NSString *octave = [self h:@"I0003"];
    NSError *error = nil;
    XCTAssertFalse([self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t createFamilyWithFather:octave mother:nil children:@[octave] error:e] != nil;
    } error:&error]);
    XCTAssertNotNil(error);
}

- (void)testRemoveLastParentDeletesEmptyFamily
{
    __block NSString *p = nil, *family = nil;
    XCTAssertTrue([self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        p = [t createPersonWithGiven:@"Seul" surname:@"Parent" gender:MGGenderMale error:e];
        family = [t createFamilyWithFather:p mother:nil children:@[] error:e];
        return family != nil;
    } error:NULL]);
    XCTAssertNotNil([self.db familyWithHandle:family]);
    XCTAssertTrue([self run:^BOOL(MGWriteTransaction *t, NSError **e) { return [t removeParent:p fromFamily:family error:e]; } error:NULL]);
    XCTAssertNil([self.db familyWithHandle:family]);
    XCTAssertEqual([self.db personWithHandle:p].familyHandles.count, 0u);
}

- (void)testAddParentRefusedWhenAlreadyPresent
{
    NSString *octave = [self h:@"I0003"];   // a déjà un père
    NSError *error = nil;
    XCTAssertFalse([self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSString *p = [t createPersonWithGiven:@"Autre" surname:@"Père" gender:MGGenderMale error:e];
        return [t addParent:p asFather:YES toChild:octave error:e];
    } error:&error]);
    XCTAssertTrue([error.localizedDescription containsString:@"déjà un père"]);
    XCTAssertEqual([self.db countOfKind:MGObjectKindFamily], 2u);
}

- (void)testSiblingWithoutParents
{
    NSString *hippolyte = [self h:@"I0004"];   // sans parents
    __block NSString *sib = nil;
    XCTAssertTrue([self run:^BOOL(MGWriteTransaction *t, NSError **e) {
        sib = [t createPersonWithGiven:@"Aglaé" surname:@"Fictier" gender:MGGenderFemale error:e];
        return [t addSibling:sib toPerson:hippolyte error:e];
    } error:NULL]);
    NSString *fh = [self.db personWithHandle:hippolyte].parentFamilyHandles.firstObject;
    XCTAssertNotNil(fh);
    XCTAssertEqualObjects([self.db familyWithHandle:fh].childHandles, (@[hippolyte, sib]));
    XCTAssertNil([self.db familyWithHandle:fh].fatherHandle);
}
@end
