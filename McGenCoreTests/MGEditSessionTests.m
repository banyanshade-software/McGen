//
//  MGEditSessionTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import <sqlite3.h>
#import "MGTestSupport.h"
#import "MGEditSession.h"
#import "MGGrampsJSON.h"
#import "MGGrampsConfig.h"

@interface MGEditSessionTests : XCTestCase
@property (nonatomic, strong) NSURL *directory;
@end

@implementation MGEditSessionTests

- (void)tearDown { if (self.directory) [[NSFileManager defaultManager] removeItemAtURL:self.directory error:NULL]; }

- (NSString *)sqliteDump
{
    // Contenu de toutes les tables (hors compteurs d'identifiants), pour comparer des états.
    sqlite3 *h = NULL;
    sqlite3_open_v2([self.directory URLByAppendingPathComponent:@"sqlite.db"].fileSystemRepresentation, &h, SQLITE_OPEN_READONLY, NULL);
    NSMutableString *out = [NSMutableString string];
    for (NSString *t in @[@"person", @"family", @"event", @"place", @"source", @"citation", @"media", @"note", @"repository", @"tag", @"reference", @"gender_stats", @"metadata"]) {
        NSString *sql = [t isEqualToString:@"metadata"] ? @"SELECT setting, json_data FROM metadata WHERE setting NOT LIKE '%map_index' ORDER BY 1"
                                                         : [NSString stringWithFormat:@"SELECT * FROM %@ ORDER BY 1, 2, 3", t];
        sqlite3_stmt *st;
        sqlite3_prepare_v2(h, sql.UTF8String, -1, &st, NULL);
        while (sqlite3_step(st) == SQLITE_ROW) {
            for (int i = 0; i < sqlite3_column_count(st); i++) {
                const unsigned char *v = sqlite3_column_text(st, i);
                [out appendFormat:@"%s|", v ? (const char *)v : "∅"];
            }
            [out appendString:@"\n"];
        }
        sqlite3_finalize(st);
    }
    sqlite3_close(h);
    return out;
}

- (void)testUndoRedoThroughUndoManager
{
    self.directory = [[NSFileManager defaultManager].temporaryDirectory URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
    [[NSFileManager defaultManager] copyItemAtURL:MGFixtureDatabaseURL(@"cases") toURL:self.directory error:NULL];
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:self.directory readOnly:NO error:NULL];
    NSString *backups = [self.directory URLByAppendingPathComponent:@"sauvegardes"].path;
    MGGrampsConfig *config = [[MGGrampsConfig alloc] initWithString:[NSString stringWithFormat:@"[database]\nbackup-path='%@'\n", backups]];
    MGEditSession *session = [[MGEditSession alloc] initWithDatabase:db config:config coordinated:YES];
    XCTAssertEqualObjects([MGEditSession backupDirectoryForConfig:config].path, backups);
    NSString *initial = [self sqliteDump];

    __block NSUInteger notifications = 0;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:MGDatabaseDidChangeNotification object:session queue:nil
                                                                usingBlock:^(NSNotification *n) { notifications++; }];
    NSMutableArray *states = [NSMutableArray arrayWithObject:initial];
    for (int i = 0; i < 3; i++) {
        NSError *error = nil;
        MGChangeSet *set = [session performAction:[NSString stringWithFormat:@"Action %d", i] error:&error block:^BOOL(MGWriteTransaction *t, NSError **e) {
            NSMutableDictionary *n = [t newObjectOfKind:MGObjectKindNote];
            n[@"text"][@"string"] = [NSString stringWithFormat:@"Note n° %d", i];
            return [t commitObject:n kind:MGObjectKindNote error:e];
        }];
        XCTAssertNotNil(set, @"%@", error);
        [states addObject:[self sqliteDump]];
    }
    XCTAssertEqual(notifications, 3u);
    XCTAssertEqualObjects(session.undoManager.undoActionName, @"Action 2");
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:session.writer.backupFileURL.path]);

    // Annuler tout : chaque étape retrouve l'état précédent, jusqu'à l'état initial.
    for (int i = 3; i > 0; i--) {
        XCTAssertTrue(session.undoManager.canUndo);
        [session.undoManager undo];
        XCTAssertEqualObjects([self sqliteDump], states[i - 1], @"après annulation %d", i);
    }
    XCTAssertFalse(session.undoManager.canUndo);
    XCTAssertEqualObjects([self sqliteDump], initial);
    // Tout rétablir.
    for (int i = 1; i <= 3; i++) {
        [session.undoManager redo];
        XCTAssertEqualObjects([self sqliteDump], states[i], @"après rétablissement %d", i);
    }
    XCTAssertEqual(notifications, 9u);
    XCTAssertNil(session.lastUndoError);
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    [db close];
}

@end
