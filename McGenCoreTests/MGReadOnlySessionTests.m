//
//  MGReadOnlySessionTests.m
//  McGenCoreTests
//
//  Critère d'acceptation de la V0 : aucune écriture dans la base. Une session complète de
//  lecture (index, graphe, faits et famille de chaque personne, arbre, roue, images, lieux)
//  laisse sqlite.db identique octet pour octet, et n'ajoute aucun fichier dans le répertoire.
//

#import <XCTest/XCTest.h>
#import <CommonCrypto/CommonDigest.h>
#import "MGTestSupport.h"
#import "MGFactService.h"
#import "MGPersonIndex.h"
#import "MGTreeLayout.h"
#import "MGFanLayout.h"
#import "MGActImageLoader.h"
#import "MGPlaceLocator.h"

@interface MGReadOnlySessionTests : XCTestCase
@end

@implementation MGReadOnlySessionTests

static NSString *SHA256(NSURL *url)
{
    NSData *data = [NSData dataWithContentsOfURL:url];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *s = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [s appendFormat:@"%02x", digest[i]];
    return s;
}

- (void)testFullReadSessionLeavesDatabaseUntouched
{
    for (NSString *name in @[@"cases", @"example"]) {
        // Copie de travail (les fixtures du dépôt ne sont jamais ouvertes ici).
        NSURL *tmp = [[NSFileManager defaultManager].temporaryDirectory URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
        XCTAssertTrue([[NSFileManager defaultManager] copyItemAtURL:MGFixtureDatabaseURL(name) toURL:tmp error:NULL]);
        NSURL *dbFile = [tmp URLByAppendingPathComponent:@"sqlite.db"];
        NSString *before = SHA256(dbFile);
        NSArray *filesBefore = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:tmp.path error:NULL] sortedArrayUsingSelector:@selector(compare:)];
        NSDictionary *attrsBefore = [[NSFileManager defaultManager] attributesOfItemAtPath:dbFile.path error:NULL];

        @autoreleasepool {
            NSError *error = nil;
            MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:tmp readOnly:YES error:&error];
            XCTAssertNotNil(db, @"%@", error);
            NSArray *summaries = [db personSummaries];
            MGPersonIndex *index = [[MGPersonIndex alloc] initWithSummaries:summaries];
            [index groupsMatchingQuery:@"a"];
            MGFamilyGraph *graph = [[MGFamilyGraph alloc] initWithSummaries:summaries families:[db familyLinks]];
            MGFactService *facts = [[MGFactService alloc] initWithDatabase:db];
            MGTreeLayout *tree = [[MGTreeLayout alloc] initWithGraph:graph metrics:[MGTreeMetrics defaultMetrics]];
            MGFanLayout *fan = [[MGFanLayout alloc] initWithGraph:graph metrics:[MGFanMetrics defaultMetrics]];
            MGActImageLoader *images = [[MGActImageLoader alloc] initWithDatabase:db];
            MGPlaceLocator *places = [[MGPlaceLocator alloc] initWithDatabase:db];
            NSUInteger i = 0;
            for (MGPersonSummary *s in summaries) {
                if (summaries.count > 100 && i++ % 10) continue;   // échantillon sur la grande base
                NSArray *f = [facts factsForPersonHandle:s.handle includeContext:YES];
                [facts familyInfoForPersonHandle:s.handle];
                [facts actsForPersonHandle:s.handle facts:f];
                for (MGFact *fact in f) {
                    if (fact.placeHandle) [places locationOfPlace:fact.placeHandle];
                    for (MGFactImage *img in fact.images) [images availabilityOfMedia:img.media];
                }
                [tree layoutForRoot:s.handle fittingSize:CGSizeMake(600, 700)];
                [fan layoutForRoot:s.handle fittingRadius:300];
            }
            [db close];
        }

        XCTAssertEqualObjects(SHA256(dbFile), before, @"%@ : sqlite.db modifiée", name);
        NSDictionary *attrsAfter = [[NSFileManager defaultManager] attributesOfItemAtPath:dbFile.path error:NULL];
        XCTAssertEqualObjects(attrsAfter[NSFileModificationDate], attrsBefore[NSFileModificationDate], @"%@", name);
        NSArray *filesAfter = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:tmp.path error:NULL] sortedArrayUsingSelector:@selector(compare:)];
        XCTAssertEqualObjects(filesAfter, filesBefore, @"%@ : fichiers ajoutés ou retirés", name);
        [[NSFileManager defaultManager] removeItemAtURL:tmp error:NULL];
    }
}

@end
