//
//  MGTreeCreationTests.m
//  McGenCoreTests
//
//  Gestion des bases et préférences partagées (L1.5) : création d'une base identique à celle de
//  Gramps (Fixtures/newdb), renommage, écriture de gramps.ini ligne par ligne (Fixtures/config).
//

#import <XCTest/XCTest.h>
#import <sqlite3.h>
#import "MGTestSupport.h"
#import "MGTreeInfo.h"
#import "MGGrampsConfig.h"
#import "MGDatabaseWriter.h"
#import "MGEditActions.h"
#import "MGFactActions.h"
#import "MGGrampsLock.h"

@interface MGTreeCreationTests : XCTestCase
@property (nonatomic, strong) NSURL *dir;
@end

static NSArray *Rows(NSURL *db, NSString *sql)
{
    sqlite3 *h = NULL;
    sqlite3_open_v2(db.fileSystemRepresentation, &h, SQLITE_OPEN_READONLY, NULL);
    sqlite3_stmt *st = NULL;
    NSMutableArray *rows = [NSMutableArray array];
    if (sqlite3_prepare_v2(h, sql.UTF8String, -1, &st, NULL) == SQLITE_OK) {
        while (sqlite3_step(st) == SQLITE_ROW) {
            NSMutableArray *r = [NSMutableArray array];
            for (int i = 0; i < sqlite3_column_count(st); i++) {
                const unsigned char *t = sqlite3_column_text(st, i);
                [r addObject:t ? @((const char *)t) : [NSNull null]];
            }
            [rows addObject:r];
        }
    }
    sqlite3_finalize(st);
    sqlite3_close(h);
    return rows;
}

@implementation MGTreeCreationTests

- (void)setUp
{
    self.dir = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:self.dir withIntermediateDirectories:YES attributes:nil error:NULL];
}

- (void)tearDown
{
    [[NSFileManager defaultManager] removeItemAtURL:self.dir error:NULL];
}

- (void)testNewTreeIsLikeGramps
{
    NSDictionary *ref = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:
        [MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures/newdb/gramps-empty.json"]] options:0 error:NULL];
    XCTAssertNotNil(ref);
    NSError *error = nil;
    NSURL *tree = [MGTreeInfo createTreeNamed:@"  Ma base  " inDirectory:self.dir error:&error];
    XCTAssertNotNil(tree, @"%@", error);
    // Répertoire nommé comme Gramps (heure en hexadécimal), fichiers sans fin de ligne.
    long t = (long)[NSDate date].timeIntervalSince1970;
    XCTAssertLessThan(labs(strtol(tree.lastPathComponent.UTF8String, NULL, 16) - t), 5);
    XCTAssertEqualObjects([NSString stringWithContentsOfURL:[tree URLByAppendingPathComponent:@"name.txt"] encoding:NSUTF8StringEncoding error:NULL], @"Ma base");
    XCTAssertEqualObjects([NSString stringWithContentsOfURL:[tree URLByAppendingPathComponent:@"database.txt"] encoding:NSUTF8StringEncoding error:NULL], @"sqlite");
    NSURL *db = [tree URLByAppendingPathComponent:@"sqlite.db"];
    NSMutableSet *schema = [NSMutableSet set];
    for (NSArray *r in Rows(db, @"SELECT sql FROM sqlite_master WHERE sql IS NOT NULL")) [schema addObject:r[0]];
    XCTAssertEqualObjects(schema, [NSSet setWithArray:ref[@"schema"]]);
    NSMutableDictionary *meta = [NSMutableDictionary dictionary];
    for (NSArray *r in Rows(db, @"SELECT setting, json_data FROM metadata"))
        meta[r[0]] = [NSJSONSerialization JSONObjectWithData:[r[1] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    XCTAssertEqualObjects(meta, ref[@"metadata"]);
    XCTAssertEqualObjects([MGTreeInfo treeInfoForDirectory:tree].name, @"Ma base");

    // La base s'ouvre et s'écrit ; une seconde base a un autre répertoire.
    MGGrampsDatabase *gdb = [[MGGrampsDatabase alloc] initWithDirectoryURL:tree readOnly:NO error:&error];
    XCTAssertNotNil(gdb, @"%@", error);
    MGDatabaseWriter *writer = [[MGDatabaseWriter alloc] initWithDatabase:gdb config:[[MGGrampsConfig alloc] initWithString:@""]];
    XCTAssertNotNil([writer performTransaction:@"x" error:&error block:^BOOL(MGWriteTransaction *tr, NSError **e) {
        return [tr createPersonWithGiven:@"Anatole" surname:@"Testard" gender:MGGenderMale error:e] != nil
            && [tr setMediaPath:@"~/Généalogie" error:e];
    }], @"%@", error);
    XCTAssertEqual([gdb countOfKind:MGObjectKindPerson], 1u);
    [gdb close];
    NSURL *second = [MGTreeInfo createTreeNamed:@"Autre" inDirectory:self.dir error:&error];
    XCTAssertNotNil(second);
    XCTAssertNotEqualObjects(second, tree);
    XCTAssertNil([MGTreeInfo createTreeNamed:@"   " inDirectory:self.dir error:&error]);
    XCTAssertFalse([MGTreeInfo createEmptyDatabaseAtURL:db error:&error]);   // ne remplace jamais une base

    // Base pour la vérification par Gramps (Fixtures/make-bench.sh).
    NSString *out = NSProcessInfo.processInfo.environment[@"MCGEN_NEWBASE_OUT"];
    if (out.length) {
        NSURL *o = [NSURL fileURLWithPath:out isDirectory:YES];
        [[NSFileManager defaultManager] removeItemAtURL:o error:NULL];
        XCTAssertTrue([[NSFileManager defaultManager] copyItemAtURL:tree toURL:o error:&error], @"%@", error);
    }
}

/// Fixtures/make-bench.sh : McGen modifie le gramps.ini écrit par Gramps, que Gramps relit ensuite.
- (void)testWriteConfigForGramps
{
    NSString *path = NSProcessInfo.processInfo.environment[@"MCGEN_CONFIG_OUT"];
    if (!path.length) return;
    MGGrampsConfig *config = [[MGGrampsConfig alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path]];
    NSError *error = nil;
    NSDictionary *values = @{@"preferences.date-format": @2, @"preferences.name-format": @2,
                             @"behavior.addmedia-relative-path": @YES, @"behavior.addmedia-image-dir": @"/Users/exemple/Généalogie/l'été",
                             @"researcher.researcher-name": @"Chercheur \"Fictif\"", @"preferences.iprefix": @"I%04d"};
    for (NSString *key in values) XCTAssertTrue([config setConfigValue:values[key] forKey:key error:&error], @"%@ %@", key, error);
}

- (void)testRenameAndNames
{
    NSURL *tree = [MGTreeInfo createTreeNamed:@"Arbre familial 1" inDirectory:self.dir error:NULL];
    NSArray *names = @[@"Arbre familial 1", @"Arbre familial 3"];
    XCTAssertEqualObjects([MGTreeInfo suggestedNewNameWithExistingNames:names], @"Arbre familial 2");
    NSError *error = nil;
    XCTAssertTrue([MGTreeInfo renameTreeAtURL:tree to:@"Branche paternelle" error:&error], @"%@", error);
    XCTAssertEqualObjects([MGTreeInfo treeInfoForDirectory:tree].name, @"Branche paternelle");
    XCTAssertFalse([MGTreeInfo renameTreeAtURL:tree to:@" " error:&error]);
    // Base verrouillée (ouverte ailleurs) : renommage refusé.
    MGGrampsLock *lock = [[MGGrampsLock alloc] initWithDirectoryURL:tree];
    XCTAssertTrue([lock acquireForcing:NO error:&error], @"%@", error);
    XCTAssertFalse([MGTreeInfo renameTreeAtURL:tree to:@"Autre nom" error:&error]);
    XCTAssertTrue([error.localizedDescription containsString:@"verrou"]);
    XCTAssertTrue([MGTreeInfo writeName:@"Autre nom" toTreeAtURL:tree error:&error]);
    [lock releaseLock];
}

- (void)testPythonLiterals
{
    NSDictionary *ref = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:
        [MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures/config/repr.json"]] options:0 error:NULL];
    for (NSDictionary *c in ref[@"cases"]) {
        XCTAssertEqualObjects([MGGrampsConfig pythonLiteralForValue:c[@"value"]], c[@"repr"]);
        // Et la lecture redonne la valeur.
        XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:c[@"repr"]], c[@"value"], @"%@", c[@"repr"]);
    }
}

- (void)testINILineEditing
{
    NSString *ini = @";; Gramps key file\n;; Automatically created at 2026/12/30 10:00:00\n\n"
                     "[behavior]\n;;addmedia-image-dir=''\n;;addmedia-relative-path=False\n\n"
                     "[preferences]\n;;date-format=0\nfamily-warn=True\n;;name-format=1\n\n";
    // Clé commentée : décommentée sur place, rien d'autre ne bouge.
    NSString *a = [MGGrampsConfig INIText:ini bySettingKey:@"preferences.date-format" literal:@"2" isDefault:NO];
    XCTAssertEqualObjects(a, [ini stringByReplacingOccurrencesOfString:@";;date-format=0" withString:@"date-format=2"]);
    // Retour à la valeur par défaut : recommentée, comme Gramps l'écrirait.
    XCTAssertEqualObjects([MGGrampsConfig INIText:a bySettingKey:@"preferences.date-format" literal:@"0" isDefault:YES], ini);
    // Clé absente : insérée à sa place alphabétique.
    NSString *b = [MGGrampsConfig INIText:ini bySettingKey:@"preferences.iprefix" literal:@"'I%05d'" isDefault:NO];
    XCTAssertTrue([b containsString:@"family-warn=True\niprefix='I%05d'\n;;name-format=1\n"]);
    NSString *c = [MGGrampsConfig INIText:ini bySettingKey:@"preferences.place-auto" literal:@"False" isDefault:NO];
    XCTAssertTrue([c containsString:@";;name-format=1\nplace-auto=False\n\n"]);
    // Section absente : créée à sa place alphabétique.
    NSString *d = [MGGrampsConfig INIText:ini bySettingKey:@"database.path" literal:@"'/x/y'" isDefault:NO];
    XCTAssertTrue([d containsString:@"\n\n[database]\npath='/x/y'\n\n[preferences]\n"]);
    NSString *e = [MGGrampsConfig INIText:ini bySettingKey:@"researcher.researcher-name" literal:@"'Moi'" isDefault:NO];
    XCTAssertTrue([e hasSuffix:@";;name-format=1\n\n[researcher]\nresearcher-name='Moi'\n\n"]);
    XCTAssertEqualObjects([MGGrampsConfig INIText:@"" bySettingKey:@"a.b" literal:@"1" isDefault:NO], @"[a]\nb=1\n\n");
}

- (void)testWriteConfigFile
{
    NSURL *url = [self.dir URLByAppendingPathComponent:@"gramps60/gramps.ini"];
    [[NSFileManager defaultManager] createDirectoryAtURL:url.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *ini = @"[preferences]\n;;date-format=0\n;;name-format=1\n\n";
    [ini writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    MGGrampsConfig *config = [[MGGrampsConfig alloc] initWithContentsOfURL:url];
    NSError *error = nil;
    XCTAssertTrue([config setConfigValue:@3 forKey:@"preferences.date-format" error:&error], @"%@", error);
    XCTAssertEqual(config.dateFormat, 3);
    XCTAssertTrue([config isUserSetConfigKey:@"preferences.date-format"]);
    XCTAssertTrue([config setConfigValue:@"/Bases" forKey:@"database.path" error:&error]);
    XCTAssertTrue([config setConfigValue:@NO forKey:@"behavior.addmedia-relative-path" error:&error]);   // valeur par défaut
    NSString *text = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    XCTAssertEqualObjects(text, @"[behavior]\n;;addmedia-relative-path=False\n\n[database]\npath='/Bases'\n\n[preferences]\ndate-format=3\n;;name-format=1\n\n");
    XCTAssertEqualObjects(config.databaseDirectoryURL.path, @"/Bases");

    // Modification extérieure (Gramps) : relue avant d'écrire, et par reloadIfChanged.
    [NSThread sleepForTimeInterval:1.1];
    [[text stringByReplacingOccurrencesOfString:@";;name-format=1" withString:@"name-format=2"] writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    XCTAssertTrue([config reloadIfChanged]);
    XCTAssertEqual(config.nameFormat, 2);
    XCTAssertFalse([config reloadIfChanged]);
    XCTAssertTrue([config setConfigValue:@1 forKey:@"preferences.date-format" error:&error]);
    text = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    XCTAssertTrue([text containsString:@"date-format=1\nname-format=2\n"]);
    XCTAssertFalse([[[MGGrampsConfig alloc] initWithString:@""] setConfigValue:@1 forKey:@"a.b" error:&error]);
}

- (void)testRelativeMediaPath
{
    NSURL *base = [self.dir URLByAppendingPathComponent:@"médias" isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:base withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *root = self.dir.URLByStandardizingPath.path;
    XCTAssertEqualObjects([MGWriteTransaction relativePathForFile:[base URLByAppendingPathComponent:@"1907/n9.jpg"] base:base], @"1907/n9.jpg");
    XCTAssertEqualObjects([MGWriteTransaction relativePathForFile:[self.dir URLByAppendingPathComponent:@"autre/a.jpg"] base:base], @"../autre/a.jpg");
    NSURL *missing = [self.dir URLByAppendingPathComponent:@"absent" isDirectory:YES];
    NSString *abs = [MGWriteTransaction relativePathForFile:[self.dir URLByAppendingPathComponent:@"a.jpg"] base:missing];
    XCTAssertEqualObjects(abs, [root stringByAppendingPathComponent:@"a.jpg"]);
}

@end
