//
//  MGUserDatabaseTests.m
//  McGenCoreTests
//
//  Vérifications sur de vraies bases, qui ne sont pas dans le dépôt (données personnelles).
//  Variable d'environnement MCGEN_TEST_DATABASES : répertoires de bases séparés par « : ».
//  Chaque base est copiée dans un répertoire temporaire avant ouverture : l'original n'est jamais touché.
//  Sans la variable, le test est ignoré.
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"

@interface MGUserDatabaseTests : XCTestCase
@end

@implementation MGUserDatabaseTests

- (void)testUserDatabases
{
    NSString *paths = [[NSProcessInfo processInfo] environment][@"MCGEN_TEST_DATABASES"];
    if (!paths.length) {
        XCTSkip(@"MCGEN_TEST_DATABASES non défini");
    }
    for (NSString *path in [paths componentsSeparatedByString:@":"]) {
        if (!path.length) continue;
        NSURL *tmp = [[NSFileManager defaultManager].temporaryDirectory URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
        [[NSFileManager defaultManager] createDirectoryAtURL:tmp withIntermediateDirectories:YES attributes:nil error:NULL];
        for (NSString *file in @[@"sqlite.db", @"name.txt", @"database.txt"]) {
            [[NSFileManager defaultManager] copyItemAtPath:[path stringByAppendingPathComponent:file]
                                                    toPath:[tmp.path stringByAppendingPathComponent:file] error:NULL];
        }
        NSError *error = nil;
        MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:tmp readOnly:YES error:&error];
        XCTAssertNotNil(db, @"%@ : %@", path, error);
        if (!db) continue;

        __block NSUInteger objects = 0;
        for (NSNumber *kind in MGAllObjectKinds()) {
            [db enumerateObjectsOfKind:kind.integerValue usingBlock:^(MGGrampsObject *obj, BOOL *stop) {
                NSDictionary *original = [db JSONForHandle:obj.handle kind:kind.integerValue error:NULL];
                id reparsed = [NSJSONSerialization JSONObjectWithData:[obj JSONDataWithError:NULL] options:0 error:NULL];
                XCTAssertEqualObjects(reparsed, original, @"%@ %@", db.treeName, obj.grampsID);
                if (kind.integerValue == MGObjectKindEvent) {
                    MGDate *date = ((MGEvent *)obj).date;
                    if (date) XCTAssertEqual(date.computedSortValue, date.sortValue, @"%@ %@", db.treeName, obj.grampsID);
                }
                objects++;
            }];
        }
        NSArray *summaries = [db personSummaries];
        XCTAssertEqual(summaries.count, [db countOfKind:MGObjectKindPerson]);
        NSLog(@"Base « %@ » : %lu objets vérifiés, %lu personnes", db.treeName, (unsigned long)objects, (unsigned long)summaries.count);
        [db close];
        [[NSFileManager defaultManager] removeItemAtURL:tmp error:NULL];
    }
}

@end
