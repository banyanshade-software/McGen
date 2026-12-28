//
//  MGTestSupport.h
//  McGenCoreTests
//
//  Accès aux bases Gramps de test (Fixtures/db, générées par Fixtures/make-fixtures.sh).
//

#import <XCTest/XCTest.h>
#import "MGGrampsDatabase.h"

NS_ASSUME_NONNULL_BEGIN

/// Racine du dépôt, déduite de l'emplacement de ce fichier source.
static inline NSURL *MGRepositoryRootURL(void)
{
    NSString *thisFile = @__FILE__;
    if (!thisFile.isAbsolutePath) {
        thisFile = [[NSFileManager defaultManager].currentDirectoryPath stringByAppendingPathComponent:thisFile];
    }
    return [NSURL fileURLWithPath:[[thisFile stringByDeletingLastPathComponent] stringByDeletingLastPathComponent] isDirectory:YES];
}

/// Répertoire d'une base de test : "cases", "data" ou "example".
static inline NSURL *MGFixtureDatabaseURL(NSString *name)
{
    return [MGRepositoryRootURL() URLByAppendingPathComponent:[@"Fixtures/db" stringByAppendingPathComponent:name] isDirectory:YES];
}

/// Ouvre une base de test en lecture seule (échec du test si impossible).
static inline MGGrampsDatabase *MGOpenFixture(XCTestCase *testCase, NSString *name)
{
    NSError *error = nil;
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:MGFixtureDatabaseURL(name) readOnly:YES error:&error];
    if (!db) {
        [testCase recordIssue:[[XCTIssue alloc] initWithType:XCTIssueTypeAssertionFailure
                                           compactDescription:[NSString stringWithFormat:@"Ouverture de %@ : %@", name, error]]];
    }
    return db;
}

/// Copie une base de test dans un répertoire temporaire (pour les tests qui la modifient).
static inline NSURL *MGCopyFixtureToTemporaryDirectory(NSString *name)
{
    NSURL *tmp = [[NSFileManager defaultManager].temporaryDirectory URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:tmp withIntermediateDirectories:YES attributes:nil error:NULL];
    NSURL *dest = [tmp URLByAppendingPathComponent:name isDirectory:YES];
    [[NSFileManager defaultManager] copyItemAtURL:MGFixtureDatabaseURL(name) toURL:dest error:NULL];
    return dest;
}

NS_ASSUME_NONNULL_END
