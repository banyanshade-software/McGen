//
//  MGTreeCopyTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGTreeInfo.h"
#import "MGGrampsLock.h"

@interface MGTreeCopyTests : XCTestCase
@end

@implementation MGTreeCopyTests

- (void)testSuggestedNames
{
    XCTAssertEqualObjects([MGTreeInfo suggestedCopyNameFor:@"Famille" existingNames:@[@"Famille"]], @"Copie de Famille");
    XCTAssertEqualObjects(([MGTreeInfo suggestedCopyNameFor:@"Famille" existingNames:@[@"Copie de Famille", @"Copie de Famille (2)"]]), @"Copie de Famille (3)");
}

- (void)testCopyTree
{
    NSURL *dbs = [[NSFileManager defaultManager].temporaryDirectory URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:dbs withIntermediateDirectories:YES attributes:nil error:NULL];
    NSURL *source = [dbs URLByAppendingPathComponent:@"5f3a91c2" isDirectory:YES];
    XCTAssertTrue([[NSFileManager defaultManager] copyItemAtURL:MGFixtureDatabaseURL(@"cases") toURL:source error:NULL]);
    // Base verrouillée et ouverte : la copie reste possible et cohérente, sans le verrou.
    MGGrampsLock *lock = [[MGGrampsLock alloc] initWithDirectoryURL:source];
    XCTAssertTrue([lock acquireForcing:NO error:NULL]);
    MGGrampsDatabase *open = [[MGGrampsDatabase alloc] initWithDirectoryURL:source readOnly:NO error:NULL];
    XCTAssertNotNil(open);

    NSError *error = nil;
    NSURL *copy = [MGTreeInfo copyTreeAtURL:source name:@"Copie de cases" error:&error];
    XCTAssertNotNil(copy, @"%@", error);
    XCTAssertEqualObjects(copy.URLByDeletingLastPathComponent.path, dbs.path);
    MGTreeInfo *info = [MGTreeInfo treeInfoForDirectory:copy];
    XCTAssertEqualObjects(info.name, @"Copie de cases");
    XCTAssertNil(info.lockOwner);
    XCTAssertNotNil([MGGrampsLock lockOwnerForDirectory:source]);
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:copy readOnly:YES error:&error];
    XCTAssertNotNil(db, @"%@", error);
    XCTAssertEqual([db countOfKind:MGObjectKindPerson], [open countOfKind:MGObjectKindPerson]);
    XCTAssertEqual([MGTreeInfo treesInDirectory:dbs].count, 2u);
    [db close];
    [open close];
    [lock releaseLock];
    [[NSFileManager defaultManager] removeItemAtURL:dbs error:NULL];
}

@end
