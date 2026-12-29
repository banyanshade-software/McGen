//
//  MGL02CoreTests.m
//  McGenCoreTests
//
//  Verrou Gramps, état iCloud, liste des arbres, historique de navigation (L0.2).
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGGrampsLock.h"
#import "MGCloudStatus.h"
#import "MGTreeInfo.h"
#import "MGNavigationHistory.h"
#include <sys/utsname.h>
#include <unistd.h>

@interface MGL02CoreTests : XCTestCase
@end

@implementation MGL02CoreTests

#pragma mark - Verrou

- (void)testLockOwnerFormatMatchesGramps
{
    NSString *owner = [MGGrampsLock currentLockOwner];
    struct utsname u;
    uname(&u);
    const char *login = getlogin();
    NSString *user = (login && *login) ? @(login) : NSProcessInfo.processInfo.environment[@"USER"];
    XCTAssertEqualObjects(owner, ([NSString stringWithFormat:@"%@@%s", user, u.nodename]));
    XCTAssertFalse([owner hasSuffix:@"\n"]);
    XCTAssertTrue([MGGrampsLock isLockOwnerOnCurrentMachine:owner]);
    XCTAssertFalse([MGGrampsLock isLockOwnerOnCurrentMachine:@"root@Host-001.lan"]);
}

- (void)testAcquireAndRelease
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    NSURL *lockURL = [dir URLByAppendingPathComponent:@"lock"];
    XCTAssertNil([MGGrampsLock lockOwnerForDirectory:dir]);

    MGGrampsLock *lock = [[MGGrampsLock alloc] initWithDirectoryURL:dir];
    NSError *error = nil;
    XCTAssertTrue([lock acquireForcing:NO error:&error], @"%@", error);
    XCTAssertTrue(lock.isHeld);
    // Contenu identique, octet pour octet, à ce qu'écrit Gramps : « utilisateur@machine », sans fin de ligne.
    NSData *expected = [[MGGrampsLock currentLockOwner] dataUsingEncoding:NSUTF8StringEncoding];
    XCTAssertEqualObjects([NSData dataWithContentsOfURL:lockURL], expected);
    XCTAssertEqualObjects([MGGrampsLock lockOwnerForDirectory:dir], [MGGrampsLock currentLockOwner]);

    [lock releaseLock];
    XCTAssertFalse(lock.isHeld);
    XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:lockURL.path]);
}

- (void)testExistingLockRefusedUnlessForced
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    NSURL *lockURL = [dir URLByAppendingPathComponent:@"lock"];
    [@"root@Host-001.lan" writeToURL:lockURL atomically:NO encoding:NSUTF8StringEncoding error:NULL];

    MGGrampsLock *lock = [[MGGrampsLock alloc] initWithDirectoryURL:dir];
    NSError *error = nil;
    XCTAssertFalse([lock acquireForcing:NO error:&error]);
    XCTAssertEqual(error.code, MGGrampsErrorLocked);
    XCTAssertEqualObjects(error.userInfo[MGLockOwnerKey], @"root@Host-001.lan");
    XCTAssertFalse(lock.isHeld);
    // Le verrou d'autrui n'est jamais retiré par un verrou non posé.
    [lock releaseLock];
    XCTAssertEqualObjects([MGGrampsLock lockOwnerForDirectory:dir], @"root@Host-001.lan");

    XCTAssertTrue([lock acquireForcing:YES error:&error]);
    XCTAssertEqualObjects([MGGrampsLock lockOwnerForDirectory:dir], [MGGrampsLock currentLockOwner]);
    [lock releaseLock];
    XCTAssertNil([MGGrampsLock lockOwnerForDirectory:dir]);
}

- (void)testReleaseDoesNotRemoveLockForcedByAnotherProgram
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    MGGrampsLock *lock = [[MGGrampsLock alloc] initWithDirectoryURL:dir];
    XCTAssertTrue([lock acquireForcing:NO error:NULL]);
    // Gramps force le verrou depuis une autre machine.
    [@"alice@autre-mac" writeToURL:[dir URLByAppendingPathComponent:@"lock"] atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [lock releaseLock];
    XCTAssertEqualObjects([MGGrampsLock lockOwnerForDirectory:dir], @"alice@autre-mac");
}

- (void)testLockReleasedOnDealloc
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    @autoreleasepool {
        MGGrampsLock *lock = [[MGGrampsLock alloc] initWithDirectoryURL:dir];
        XCTAssertTrue([lock acquireForcing:NO error:NULL]);
    }
    XCTAssertNil([MGGrampsLock lockOwnerForDirectory:dir]);
}

#pragma mark - iCloud

- (void)testLocalDirectoryIsNotCloud
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    XCTAssertFalse([MGCloudStatus isCloudDirectory:dir]);
    XCTAssertEqual([MGCloudStatus downloadStateOfDirectory:dir], MGCloudDownloadStateNotCloud);
    XCTAssertFalse([MGCloudStatus hasUnresolvedConflictsInDirectory:dir]);
}

- (void)testEvictedPlaceholderMeansNotDownloaded
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    NSURL *db = [dir URLByAppendingPathComponent:@"sqlite.db"];
    [[NSFileManager defaultManager] removeItemAtURL:db error:NULL];
    [[NSData data] writeToURL:[dir URLByAppendingPathComponent:@".sqlite.db.icloud"] atomically:YES];
    XCTAssertEqual([MGCloudStatus downloadStateOfFile:db], MGCloudDownloadStateNotDownloaded);
    XCTAssertEqual([MGCloudStatus downloadStateOfDirectory:dir], MGCloudDownloadStateNotDownloaded);
}

- (void)testConflictFiles
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    for (NSString *name in @[@"sqlite 2.db", @"sqlite 10.db", @"lock 2", @"name 3.txt",
                             @"sqlite.db.avant-maj01", @"notes 2.txt", @"sqlite2.db"]) {
        [[NSData data] writeToURL:[dir URLByAppendingPathComponent:name] atomically:YES];
    }
    XCTAssertEqualObjects([MGCloudStatus conflictFilesInDirectory:dir],
                          (@[@"lock 2", @"name 3.txt", @"sqlite 2.db", @"sqlite 10.db"]));
    XCTAssertEqualObjects([MGCloudStatus conflictFilesInDirectory:MGFixtureDatabaseURL(@"cases")], @[]);
}

#pragma mark - Liste des arbres

- (void)testTreesInDirectory
{
    NSArray<MGTreeInfo *> *trees = [MGTreeInfo treesInDirectory:[MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures/db"]];
    XCTAssertEqualObjects([trees valueForKey:@"name"], (@[@"cases", @"data", @"example"]));
    MGTreeInfo *cases = trees.firstObject;
    XCTAssertEqualObjects(cases.backend, @"sqlite");
    XCTAssertTrue(cases.isSupportedBackend);
    XCTAssertNotNil(cases.lastModified);
    XCTAssertNil(cases.lockOwner);
    XCTAssertFalse(cases.isCloud);
    XCTAssertNil([MGTreeInfo treeInfoForDirectory:[MGRepositoryRootURL() URLByAppendingPathComponent:@"docs"]]);
}

- (void)testTreeInfoNameAndLock
{
    NSURL *dir = MGCopyFixtureToTemporaryDirectory(@"cases");
    [@"Ma famille\n" writeToURL:[dir URLByAppendingPathComponent:@"name.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [@"bob@ailleurs" writeToURL:[dir URLByAppendingPathComponent:@"lock"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    MGTreeInfo *info = [MGTreeInfo treeInfoForDirectory:dir];
    XCTAssertEqualObjects(info.name, @"Ma famille");
    XCTAssertEqualObjects(info.lockOwner, @"bob@ailleurs");
}

#pragma mark - Historique

- (void)testNavigationHistory
{
    MGNavigationHistory *h = [[MGNavigationHistory alloc] init];
    XCTAssertNil(h.current);
    XCTAssertFalse(h.canGoBack);
    XCTAssertNil([h goBack]);

    [h resetTo:@"A"];
    XCTAssertEqualObjects(h.current, @"A");
    XCTAssertFalse(h.canGoBack);

    [h goTo:@"B"];
    [h goTo:@"C"];
    [h goTo:@"C"];   // pas de doublon
    XCTAssertEqualObjects(h.backItems, (@[@"A", @"B"]));
    XCTAssertEqualObjects([h goBack], @"B");
    XCTAssertEqualObjects([h goBack], @"A");
    XCTAssertNil([h goBack]);
    XCTAssertEqualObjects(h.current, @"A");
    XCTAssertEqualObjects(h.forwardItems, (@[@"B", @"C"]));
    XCTAssertEqualObjects([h goForward], @"B");
    XCTAssertTrue(h.canGoForward);

    [h goTo:@"D"];   // une nouvelle destination vide « Suivant »
    XCTAssertFalse(h.canGoForward);
    XCTAssertEqualObjects(h.backItems, (@[@"A", @"B"]));
    XCTAssertEqualObjects(h.current, @"D");
}

- (void)testNavigationHistoryIsObservable
{
    MGNavigationHistory *h = [[MGNavigationHistory alloc] init];
    [h resetTo:@"A"];
    XCTKVOExpectation *current = [[XCTKVOExpectation alloc] initWithKeyPath:@"current" object:h expectedValue:@"B"];
    XCTKVOExpectation *back = [[XCTKVOExpectation alloc] initWithKeyPath:@"canGoBack" object:h expectedValue:@YES];
    [h goTo:@"B"];
    [self waitForExpectations:@[current, back] timeout:1];
}

@end
