//
//  MGExternalChangeTests.m
//  McGenCoreTests
//
//  Surveillance (L1.7) : verrou forcé par un autre programme, base modifiée par une autre
//  connexion ou remplacée (version arrivée d'iCloud).
//

#import <XCTest/XCTest.h>
#import <sqlite3.h>
#import "MGTestSupport.h"
#import "MGGrampsLock.h"
#import "MGGrampsDatabase.h"
#import "MGDatabaseWriter.h"
#import "MGEditActions.h"
#import "MGGrampsConfig.h"

@interface MGExternalChangeTests : XCTestCase
@property (nonatomic, strong) NSURL *dir;
@end

@implementation MGExternalChangeTests

- (void)setUp
{
    self.dir = MGCopyFixtureToTemporaryDirectory(@"cases");
}

- (void)tearDown
{
    [[NSFileManager defaultManager] removeItemAtURL:self.dir error:NULL];
}

- (void)testLockForcedByAnotherProgram
{
    MGGrampsLock *lock = [[MGGrampsLock alloc] initWithDirectoryURL:self.dir];
    NSError *error = nil;
    XCTAssertTrue([lock acquireForcing:NO error:&error], @"%@", error);
    XCTAssertTrue(lock.isIntact);
    // Gramps qui force le verrou sur ce Mac : supprime le fichier puis écrit le même contenu.
    NSURL *url = [self.dir URLByAppendingPathComponent:@"lock"];
    NSString *owner = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
    [owner writeToURL:url atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    XCTAssertFalse(lock.isIntact);
    // Le verrou de l'autre programme n'est pas retiré.
    [lock releaseLock];
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:url.path]);
    [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];

    // Verrou retiré.
    MGGrampsLock *second = [[MGGrampsLock alloc] initWithDirectoryURL:self.dir];
    XCTAssertTrue([second acquireForcing:NO error:&error]);
    [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
    XCTAssertFalse(second.isIntact);
    // Verrou intact : retiré normalement.
    MGGrampsLock *third = [[MGGrampsLock alloc] initWithDirectoryURL:self.dir];
    XCTAssertTrue([third acquireForcing:NO error:&error]);
    XCTAssertTrue(third.isIntact);
    [third releaseLock];
    XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:url.path]);
    XCTAssertFalse(third.isIntact);
}

- (void)testWriteByAnotherConnection
{
    NSError *error = nil;
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:self.dir readOnly:NO error:&error];
    XCTAssertNotNil(db, @"%@", error);
    XCTAssertFalse(db.hasExternalChanges);
    // Écritures de McGen (même connexion) : pas une modification extérieure.
    MGDatabaseWriter *writer = [[MGDatabaseWriter alloc] initWithDatabase:db config:[[MGGrampsConfig alloc] initWithString:@""]];
    writer.backupDirectoryURL = nil;
    XCTAssertNotNil([writer performTransaction:@"x" error:&error block:^BOOL(MGWriteTransaction *tr, NSError **e) {
        return [tr createPersonWithGiven:@"Anatole" surname:@"Testard" gender:MGGenderMale error:e] != nil;
    }], @"%@", error);
    XCTAssertFalse(db.hasExternalChanges);
    NSUInteger before = [db countOfKind:MGObjectKindPerson];

    // Un autre programme (Gramps) écrit : détecté, puis relu.
    sqlite3 *other = NULL;
    sqlite3_open([self.dir URLByAppendingPathComponent:@"sqlite.db"].fileSystemRepresentation, &other);
    XCTAssertEqual(sqlite3_exec(other, "UPDATE metadata SET json_data = '{\"type\":\"str\",\"value\":\"~/ailleurs\"}' WHERE setting = 'media-path'", NULL, NULL, NULL), SQLITE_OK);
    XCTAssertEqual(sqlite3_exec(other, "DELETE FROM person WHERE handle = 'poctave'", NULL, NULL, NULL), SQLITE_OK);
    sqlite3_close(other);
    XCTAssertTrue(db.hasExternalChanges);
    XCTAssertTrue([db reloadAfterExternalChange:&error], @"%@", error);
    XCTAssertFalse(db.hasExternalChanges);
    XCTAssertEqualObjects(db.mediaPath, @"~/ailleurs");
    XCTAssertEqual([db countOfKind:MGObjectKindPerson], before - 1);
    XCTAssertNil([db personWithHandle:@"poctave"]);
    [db close];
}

- (void)testFileReplaced
{
    NSError *error = nil;
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:self.dir readOnly:YES error:&error];
    XCTAssertNotNil(db);
    NSUInteger before = [db countOfKind:MGObjectKindPerson];
    XCTAssertNotNil([db personWithHandle:@"poctave"]);
    // Nouvelle version arrivée d'un autre Mac : un autre fichier remplace sqlite.db.
    NSURL *file = [self.dir URLByAppendingPathComponent:@"sqlite.db"];
    NSURL *copy = [self.dir URLByAppendingPathComponent:@"nouvelle.db"];
    XCTAssertTrue([[NSFileManager defaultManager] copyItemAtURL:file toURL:copy error:&error]);
    sqlite3 *other = NULL;
    sqlite3_open(copy.fileSystemRepresentation, &other);
    sqlite3_exec(other, "DELETE FROM person WHERE handle = 'poctave'", NULL, NULL, NULL);
    sqlite3_close(other);
    XCTAssertTrue([[NSFileManager defaultManager] replaceItemAtURL:file withItemAtURL:copy backupItemName:nil options:0 resultingItemURL:NULL error:&error], @"%@", error);
    [@"Nouveau nom" writeToURL:[self.dir URLByAppendingPathComponent:@"name.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    XCTAssertTrue(db.hasExternalChanges);
    XCTAssertTrue([db reloadAfterExternalChange:&error], @"%@", error);
    XCTAssertFalse(db.hasExternalChanges);
    XCTAssertEqual([db countOfKind:MGObjectKindPerson], before - 1);
    XCTAssertNil([db personWithHandle:@"poctave"]);
    XCTAssertEqualObjects(db.treeName, @"Nouveau nom");
    XCTAssertTrue(db.readOnly);
    [db close];
}

@end
