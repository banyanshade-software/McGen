//
//  MGTreeInfo.m
//  McGenCore
//

#import "MGTreeInfo.h"
#import <sqlite3.h>
#import "MGGrampsLock.h"
#import "MGCloudStatus.h"

@interface MGTreeInfo ()
@property (nonatomic, readwrite) NSURL *directoryURL;
@property (nonatomic, readwrite) NSString *name;
@property (nonatomic, readwrite) NSString *backend;
@property (nonatomic, readwrite, nullable) NSDate *lastModified;
@property (nonatomic, readwrite, nullable) NSString *lockOwner;
@property (nonatomic, readwrite) BOOL cloud;
@property (nonatomic, readwrite) BOOL hasCloudConflict;
@end

@implementation MGTreeInfo

+ (NSString *)suggestedCopyNameFor:(NSString *)name existingNames:(NSArray<NSString *> *)existingNames
{
    NSString *base = [NSString stringWithFormat:@"Copie de %@", name];
    NSString *candidate = base;
    for (NSInteger i = 2; [existingNames containsObject:candidate]; i++) candidate = [NSString stringWithFormat:@"%@ (%ld)", base, (long)i];
    return candidate;
}

static NSError *CopyError(NSString *message)
{
    return [NSError errorWithDomain:@"MGTreeInfo" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

+ (NSURL *)copyTreeAtURL:(NSURL *)source name:(NSString *)name error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *parent = source.URLByDeletingLastPathComponent;
    // find_next_db_dir de Gramps : "%x" % int(time.time()), sans collision.
    long t = (long)[NSDate date].timeIntervalSince1970;
    NSURL *target = nil;
    do {
        target = [parent URLByAppendingPathComponent:[NSString stringWithFormat:@"%lx", t++] isDirectory:YES];
    } while ([fm fileExistsAtPath:target.path]);
    if (![fm createDirectoryAtURL:target withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions: @0700} error:error]) return nil;

    BOOL ok = YES;
    for (NSURL *item in [fm contentsOfDirectoryAtURL:source includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:NULL]) {
        NSString *file = item.lastPathComponent;
        if ([file isEqualToString:@"lock"] || [file isEqualToString:@"name.txt"] || [file hasPrefix:@"sqlite.db-"]) continue;
        NSURL *dest = [target URLByAppendingPathComponent:file];
        if ([file isEqualToString:@"sqlite.db"]) {
            sqlite3 *src = NULL, *dst = NULL;
            ok = sqlite3_open_v2(item.fileSystemRepresentation, &src, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK
              && sqlite3_open(dest.fileSystemRepresentation, &dst) == SQLITE_OK;
            sqlite3_backup *b = ok ? sqlite3_backup_init(dst, "main", src, "main") : NULL;
            ok = b && sqlite3_backup_step(b, -1) == SQLITE_DONE;
            if (b) sqlite3_backup_finish(b);
            sqlite3_close(src);
            sqlite3_close(dst);
            if (!ok && error) *error = CopyError(@"La copie de la base a échoué.");
        } else {
            ok = [fm copyItemAtURL:item toURL:dest error:error];
        }
        if (!ok) break;
    }
    if (ok) ok = [[name stringByAppendingString:@"\n"] writeToURL:[target URLByAppendingPathComponent:@"name.txt"] atomically:YES encoding:NSUTF8StringEncoding error:error];
    if (!ok) {
        [fm removeItemAtURL:target error:NULL];
        return nil;
    }
    return target;
}

/// Base vide de Gramps 6.0.8 (schéma 21), telle que Gramps la crée à la première ouverture
/// d'un arbre nouveau (référence : Fixtures/newdb/gramps-empty.json).
static NSArray<NSString *> *EmptySchema(void)
{
    return @[
        @"CREATE TABLE person (handle VARCHAR(50) PRIMARY KEY NOT NULL, given_name TEXT, surname TEXT, json_data TEXT, gramps_id TEXT, gender INTEGER, death_ref_index INTEGER, birth_ref_index INTEGER, change INTEGER, private INTEGER)",
        @"CREATE TABLE family (handle VARCHAR(50) PRIMARY KEY NOT NULL, json_data TEXT, gramps_id TEXT, father_handle VARCHAR(50), mother_handle VARCHAR(50), change INTEGER, private INTEGER)",
        @"CREATE TABLE source (handle VARCHAR(50) PRIMARY KEY NOT NULL, json_data TEXT, gramps_id TEXT, title TEXT, author TEXT, pubinfo TEXT, abbrev TEXT, change INTEGER, private INTEGER)",
        @"CREATE TABLE citation (handle VARCHAR(50) PRIMARY KEY NOT NULL, json_data TEXT, gramps_id TEXT, page TEXT, confidence INTEGER, source_handle VARCHAR(50), change INTEGER, private INTEGER)",
        @"CREATE TABLE event (handle VARCHAR(50) PRIMARY KEY NOT NULL, json_data TEXT, gramps_id TEXT, description TEXT, place VARCHAR(50), change INTEGER, private INTEGER)",
        @"CREATE TABLE media (handle VARCHAR(50) PRIMARY KEY NOT NULL, json_data TEXT, gramps_id TEXT, path TEXT, mime TEXT, desc TEXT, checksum TEXT, change INTEGER, private INTEGER)",
        @"CREATE TABLE place (handle VARCHAR(50) PRIMARY KEY NOT NULL, enclosed_by VARCHAR(50), json_data TEXT, gramps_id TEXT, title TEXT, long TEXT, lat TEXT, code TEXT, change INTEGER, private INTEGER)",
        @"CREATE TABLE repository (handle VARCHAR(50) PRIMARY KEY NOT NULL, json_data TEXT, gramps_id TEXT, name TEXT, change INTEGER, private INTEGER)",
        @"CREATE TABLE note (handle VARCHAR(50) PRIMARY KEY NOT NULL, json_data TEXT, gramps_id TEXT, format INTEGER, change INTEGER, private INTEGER)",
        @"CREATE TABLE tag (handle VARCHAR(50) PRIMARY KEY NOT NULL, json_data TEXT, name TEXT, color VARCHAR(13), priority INTEGER, change INTEGER)",
        @"CREATE TABLE reference (obj_handle VARCHAR(50), obj_class TEXT, ref_handle VARCHAR(50), ref_class TEXT)",
        @"CREATE TABLE name_group (name VARCHAR(50) PRIMARY KEY NOT NULL, grouping TEXT)",
        @"CREATE TABLE metadata (setting VARCHAR(50) PRIMARY KEY NOT NULL, json_data TEXT, value BLOB)",
        @"CREATE TABLE gender_stats (given_name TEXT, female INTEGER, male INTEGER, unknown INTEGER)",
        @"CREATE INDEX person_gramps_id ON person(gramps_id)",
        @"CREATE INDEX person_surname ON person(surname)",
        @"CREATE INDEX person_given_name ON person(given_name)",
        @"CREATE INDEX source_title ON source(title)",
        @"CREATE INDEX source_gramps_id ON source(gramps_id)",
        @"CREATE INDEX citation_page ON citation(page)",
        @"CREATE INDEX citation_gramps_id ON citation(gramps_id)",
        @"CREATE INDEX media_desc ON media(desc)",
        @"CREATE INDEX media_gramps_id ON media(gramps_id)",
        @"CREATE INDEX place_title ON place(title)",
        @"CREATE INDEX place_enclosed_by ON place(enclosed_by)",
        @"CREATE INDEX place_gramps_id ON place(gramps_id)",
        @"CREATE INDEX tag_name ON tag(name)",
        @"CREATE INDEX reference_ref_handle ON reference(ref_handle)",
        @"CREATE INDEX family_gramps_id ON family(gramps_id)",
        @"CREATE INDEX event_gramps_id ON event(gramps_id)",
        @"CREATE INDEX repository_gramps_id ON repository(gramps_id)",
        @"CREATE INDEX note_gramps_id ON note(gramps_id)",
        @"CREATE INDEX reference_obj_handle ON reference(obj_handle)",
    ];
}

static NSArray<NSArray<NSString *> *> *EmptyMetadata(void)
{
    return @[
        @[@"version", @"{\"type\":\"str\",\"value\":\"21\"}"],
        @[@"name_formats", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"researcher", @"{\"type\":\"Researcher\",\"value\":{\"street\":\"\",\"locality\":\"\",\"city\":\"\",\"county\":\"\",\"state\":\"\",\"country\":\"\",\"postal\":\"\",\"phone\":\"\",\"name\":\"\",\"addr\":\"\",\"email\":\"\",\"_class\":\"Researcher\"}}"],
        @[@"bookmarks", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"family_bookmarks", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"event_bookmarks", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"place_bookmarks", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"repo_bookmarks", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"source_bookmarks", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"citation_bookmarks", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"media_bookmarks", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"note_bookmarks", @"{\"type\":\"list\",\"value\":[]}"],
        @[@"event_names", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"fattr_names", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"pattr_names", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"sattr_names", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"marker_names", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"child_refs", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"family_rels", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"event_roles", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"name_types", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"origin_types", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"repo_types", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"note_types", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"sm_types", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"url_types", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"mattr_names", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"eattr_names", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"place_types", @"{\"type\":\"set\",\"value\":[]}"],
        @[@"cmap_index", @"{\"type\":\"int\",\"value\":0}"],
        @[@"smap_index", @"{\"type\":\"int\",\"value\":0}"],
        @[@"emap_index", @"{\"type\":\"int\",\"value\":0}"],
        @[@"pmap_index", @"{\"type\":\"int\",\"value\":0}"],
        @[@"fmap_index", @"{\"type\":\"int\",\"value\":0}"],
        @[@"lmap_index", @"{\"type\":\"int\",\"value\":0}"],
        @[@"omap_index", @"{\"type\":\"int\",\"value\":0}"],
        @[@"rmap_index", @"{\"type\":\"int\",\"value\":0}"],
        @[@"nmap_index", @"{\"type\":\"int\",\"value\":0}"],
    ];
}

+ (NSString *)suggestedNewNameWithExistingNames:(NSArray<NSString *> *)existingNames
{
    // find_next_db_name de Gramps : « %s %d » % (DEFAULT_TITLE, i), DEFAULT_TITLE = « Arbre familial ».
    for (NSInteger i = 1;; i++) {
        NSString *candidate = [NSString stringWithFormat:@"Arbre familial %ld", (long)i];
        if (![existingNames containsObject:candidate]) return candidate;
    }
}

static NSURL *NextTreeDirectory(NSURL *parent)
{
    long t = (long)[NSDate date].timeIntervalSince1970;
    NSURL *target = nil;
    do {
        target = [parent URLByAppendingPathComponent:[NSString stringWithFormat:@"%lx", t++] isDirectory:YES];
    } while ([[NSFileManager defaultManager] fileExistsAtPath:target.path]);
    return target;
}

+ (BOOL)createEmptyDatabaseAtURL:(NSURL *)fileURL error:(NSError **)error
{
    if ([[NSFileManager defaultManager] fileExistsAtPath:fileURL.path]) {
        if (error) *error = CopyError(@"Une base existe déjà à cet endroit.");
        return NO;
    }
    sqlite3 *db = NULL;
    if (sqlite3_open_v2(fileURL.fileSystemRepresentation, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL) != SQLITE_OK) {
        sqlite3_close(db);
        if (error) *error = CopyError(@"Impossible de créer le fichier de la base.");
        return NO;
    }
    BOOL ok = sqlite3_exec(db, "BEGIN", NULL, NULL, NULL) == SQLITE_OK;
    for (NSString *sql in EmptySchema()) {
        if (!ok) break;
        ok = sqlite3_exec(db, sql.UTF8String, NULL, NULL, NULL) == SQLITE_OK;
    }
    sqlite3_stmt *stmt = NULL;
    if (ok) ok = sqlite3_prepare_v2(db, "INSERT INTO metadata (setting, json_data) VALUES (?, ?)", -1, &stmt, NULL) == SQLITE_OK;
    for (NSArray *row in EmptyMetadata()) {
        if (!ok) break;
        sqlite3_reset(stmt);
        sqlite3_bind_text(stmt, 1, [row[0] UTF8String], -1, SQLITE_TRANSIENT);
        sqlite3_bind_text(stmt, 2, [row[1] UTF8String], -1, SQLITE_TRANSIENT);
        ok = sqlite3_step(stmt) == SQLITE_DONE;
    }
    sqlite3_finalize(stmt);
    ok = ok && sqlite3_exec(db, "COMMIT", NULL, NULL, NULL) == SQLITE_OK;
    sqlite3_close(db);
    if (!ok) {
        [[NSFileManager defaultManager] removeItemAtURL:fileURL error:NULL];
        if (error) *error = CopyError(@"La création de la base a échoué.");
    }
    return ok;
}

+ (NSURL *)createTreeNamed:(NSString *)name inDirectory:(NSURL *)parent error:(NSError **)error
{
    NSString *title = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!title.length) {
        if (error) *error = CopyError(@"Indiquez le nom de la base.");
        return nil;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm createDirectoryAtURL:parent withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    NSURL *target = NextTreeDirectory(parent);
    if (![fm createDirectoryAtURL:target withIntermediateDirectories:NO attributes:nil error:error]) return nil;
    // Comme Gramps : name.txt et database.txt sans fin de ligne.
    BOOL ok = [title writeToURL:[target URLByAppendingPathComponent:@"name.txt"] atomically:YES encoding:NSUTF8StringEncoding error:error]
           && [@"sqlite" writeToURL:[target URLByAppendingPathComponent:@"database.txt"] atomically:YES encoding:NSUTF8StringEncoding error:error]
           && [self createEmptyDatabaseAtURL:[target URLByAppendingPathComponent:@"sqlite.db"] error:error];
    if (!ok) {
        [fm removeItemAtURL:target error:NULL];
        return nil;
    }
    return target;
}

+ (BOOL)renameTreeAtURL:(NSURL *)directoryURL to:(NSString *)name error:(NSError **)error
{
    NSString *title = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!title.length) {
        if (error) *error = CopyError(@"Indiquez le nom de la base.");
        return NO;
    }
    MGTreeInfo *info = [self treeInfoForDirectory:directoryURL];
    if (!info) {
        if (error) *error = CopyError(@"Base introuvable.");
        return NO;
    }
    if (info.lockOwner) {
        if (error) *error = CopyError([NSString stringWithFormat:@"La base est ouverte (verrou : %@). Fermez-la avant de la renommer.", info.lockOwner]);
        return NO;
    }
    return [self writeName:title toTreeAtURL:directoryURL error:error];
}

+ (BOOL)writeName:(NSString *)name toTreeAtURL:(NSURL *)directoryURL error:(NSError **)error
{
    NSString *title = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!title.length) {
        if (error) *error = CopyError(@"Indiquez le nom de la base.");
        return NO;
    }
    return [title writeToURL:[directoryURL URLByAppendingPathComponent:@"name.txt"] atomically:YES encoding:NSUTF8StringEncoding error:error];
}

static NSString *ReadTrimmed(NSURL *url)
{
    NSString *s = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (instancetype)treeInfoForDirectory:(NSURL *)directoryURL
{
    NSURL *backendURL = [directoryURL URLByAppendingPathComponent:@"database.txt"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:backendURL.path]) return nil;
    MGTreeInfo *info = [[MGTreeInfo alloc] init];
    info.directoryURL = directoryURL;
    NSString *name = ReadTrimmed([directoryURL URLByAppendingPathComponent:@"name.txt"]);
    info.name = name.length ? name : directoryURL.lastPathComponent;
    info.backend = ReadTrimmed(backendURL) ?: @"";
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:[directoryURL URLByAppendingPathComponent:@"sqlite.db"].path error:NULL];
    info.lastModified = attrs.fileModificationDate;
    info.lockOwner = [MGGrampsLock lockOwnerForDirectory:directoryURL];
    info.cloud = [MGCloudStatus isCloudDirectory:directoryURL];
    info.hasCloudConflict = info.cloud && ([MGCloudStatus conflictFilesInDirectory:directoryURL].count > 0
                                           || [MGCloudStatus hasUnresolvedConflictsInDirectory:directoryURL]);
    return info;
}

+ (NSArray<MGTreeInfo *> *)treesInDirectory:(NSURL *)databasesDirectoryURL
{
    NSMutableArray *trees = [NSMutableArray array];
    NSArray<NSURL *> *children = [[NSFileManager defaultManager] contentsOfDirectoryAtURL:databasesDirectoryURL
                                                               includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                                                  options:NSDirectoryEnumerationSkipsHiddenFiles
                                                                                    error:NULL];
    for (NSURL *child in children) {
        NSNumber *isDir = nil;
        [child getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:NULL];
        if (!isDir.boolValue) continue;
        MGTreeInfo *info = [self treeInfoForDirectory:child];
        if (info) [trees addObject:info];
    }
    [trees sortUsingComparator:^NSComparisonResult(MGTreeInfo *a, MGTreeInfo *b) {
        return [a.name localizedStandardCompare:b.name];
    }];
    return trees;
}

- (BOOL)isSupportedBackend
{
    return [self.backend isEqualToString:@"sqlite"];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<MGTreeInfo %@ %@%@>", self.name, self.directoryURL.lastPathComponent,
            self.lockOwner ? [@" verrouillé par " stringByAppendingString:self.lockOwner] : @""];
}

@end
