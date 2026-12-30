//
//  MGEditSession.m
//  McGenCore
//

#import "MGEditSession.h"
#import "MGGrampsDatabase.h"
#import "MGGrampsConfig.h"

NSNotificationName const MGDatabaseDidChangeNotification = @"MGDatabaseDidChangeNotification";
NSString *const MGChangeSetKey = @"MGChangeSet";

@interface MGEditSession ()
@property (nonatomic, readwrite) MGDatabaseWriter *writer;
@property (nonatomic, readwrite) NSUndoManager *undoManager;
@property (nonatomic, readwrite) BOOL coordinated;
@property (nonatomic, readwrite, nullable) NSError *lastUndoError;
@property (nonatomic, strong) MGGrampsDatabase *database;
@end

@implementation MGEditSession

+ (NSURL *)backupDirectoryForConfig:(MGGrampsConfig *)config
{
    NSString *path = [config stringForConfigKey:@"database.backup-path"];
    if (!path.length) return [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES];
    return [NSURL fileURLWithPath:path.stringByExpandingTildeInPath isDirectory:YES];
}

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database config:(MGGrampsConfig *)config coordinated:(BOOL)coordinated
{
    self = [super init];
    if (self) {
        _database = database;
        _writer = [[MGDatabaseWriter alloc] initWithDatabase:database config:config];
        _writer.backupDirectoryURL = [MGEditSession backupDirectoryForConfig:config];
        _undoManager = [[NSUndoManager alloc] init];
        _undoManager.levelsOfUndo = 0;          // sans limite
        _undoManager.groupsByEvent = NO;        // un groupe par action, explicitement
        _coordinated = coordinated;
    }
    return self;
}

/// Exécute le bloc d'écriture, sous coordination de fichier pour une base iCloud.
- (void)coordinate:(void (^)(void))block
{
    if (!self.coordinated) { block(); return; }
    NSURL *file = [self.database.directoryURL URLByAppendingPathComponent:@"sqlite.db"];
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    NSError *error = nil;
    [coordinator coordinateWritingItemAtURL:file options:0 error:&error byAccessor:^(NSURL *url) { block(); }];
    if (error) block();   // coordination impossible : on écrit quand même (verrou Gramps détenu)
}

- (void)post:(MGChangeSet *)set
{
    [[NSNotificationCenter defaultCenter] postNotificationName:MGDatabaseDidChangeNotification object:self userInfo:@{MGChangeSetKey: set}];
}

- (MGChangeSet *)performAction:(NSString *)label error:(NSError **)error block:(BOOL (^)(MGWriteTransaction *, NSError **))block
{
    __block MGChangeSet *set = nil;
    __block NSError *failure = nil;
    [self coordinate:^{ set = [self.writer performTransaction:label error:&failure block:block]; }];
    if (!set) {
        if (error) *error = failure;
        return nil;
    }
    if (set.isEmpty) return set;
    [self.undoManager beginUndoGrouping];
    [self registerUndoFor:set reverse:YES];
    [self.undoManager setActionName:label];
    [self.undoManager endUndoGrouping];
    [self post:set];
    return set;
}

/// Enregistre l'opération inverse : annuler applique les états « avant », rétablir les « après ».
- (void)registerUndoFor:(MGChangeSet *)set reverse:(BOOL)reverse
{
    __weak typeof(self) weakSelf = self;
    [self.undoManager registerUndoWithTarget:self handler:^(MGEditSession *session) {
        [weakSelf apply:set reverse:reverse];
    }];
}

- (void)apply:(MGChangeSet *)set reverse:(BOOL)reverse
{
    __block BOOL ok = NO;
    __block NSError *error = nil;
    [self coordinate:^{ ok = [self.writer applyChangeSet:set reverse:reverse error:&error]; }];
    if (!ok) {
        // État incertain : l'historique n'est plus fiable.
        self.lastUndoError = error;
        [self.undoManager removeAllActions];
        return;
    }
    [self registerUndoFor:set reverse:!reverse];
    [self post:set];
}

@end
