//
//  MGGrampsDatabase.m
//  McGenCore
//

#import "MGGrampsDatabase.h"
#import "MGGrampsDatabase+Internal.h"
#include <sqlite3.h>
#include <sys/stat.h>

NSErrorDomain const MGGrampsErrorDomain = @"fr.mcgen.gramps";
NSString *const MGSQLiteErrorCodeKey = @"MGSQLiteErrorCode";

#pragma mark - Résumés et liens

@interface MGPersonSummary ()
@property (nonatomic, readwrite) NSString *handle;
@property (nonatomic, readwrite) NSString *grampsID;
@property (nonatomic, readwrite) NSString *givenName;
@property (nonatomic, readwrite) NSString *surname;
@property (nonatomic, readwrite) MGGender gender;
@property (nonatomic, readwrite, nullable) MGDate *birthDate;
@property (nonatomic, readwrite, nullable) MGDate *deathDate;
@property (nonatomic, readwrite) NSString *callName;
@property (nonatomic, readwrite) NSArray<NSString *> *parentFamilyHandles;
@property (nonatomic, readwrite) NSArray<NSString *> *familyHandles;
@property (nonatomic, readwrite) NSArray<NSString *> *tagHandles;
@property (nonatomic, readwrite) BOOL hasDeath;
@end

@implementation MGFamilyLink
- (instancetype)initWithHandle:(NSString *)handle father:(NSString *)father mother:(NSString *)mother children:(NSArray<NSString *> *)children
{
    self = [super init];
    if (self) {
        _handle = [handle copy];
        _fatherHandle = father.length ? [father copy] : nil;
        _motherHandle = mother.length ? [mother copy] : nil;
        _childHandles = [children copy] ?: @[];
    }
    return self;
}
@end

@implementation MGPersonSummary
- (instancetype)initWithHandle:(NSString *)handle grampsID:(NSString *)grampsID givenName:(NSString *)givenName
                       surname:(NSString *)surname gender:(MGGender)gender
                parentFamilies:(NSArray<NSString *> *)parentFamilies families:(NSArray<NSString *> *)families
{
    self = [self initWithHandle:handle grampsID:grampsID givenName:givenName surname:surname gender:gender birthDate:nil deathDate:nil];
    if (self) {
        _parentFamilyHandles = [parentFamilies copy];
        _familyHandles = [families copy];
    }
    return self;
}
- (instancetype)initWithHandle:(NSString *)handle grampsID:(NSString *)grampsID givenName:(NSString *)givenName
                       surname:(NSString *)surname gender:(MGGender)gender
                     birthDate:(MGDate *)birthDate deathDate:(MGDate *)deathDate
{
    self = [super init];
    if (self) {
        _handle = [handle copy];
        _grampsID = [grampsID copy];
        _givenName = [givenName copy];
        _surname = [surname copy];
        _gender = gender;
        _birthDate = birthDate;
        _deathDate = deathDate;
        _callName = @"";
        _parentFamilyHandles = @[];
        _familyHandles = @[];
        _tagHandles = @[];
    }
    return self;
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<MGPersonSummary %@ %@ %@>", self.grampsID, self.surname, self.givenName];
}
@end

@interface MGBacklink ()
@property (nonatomic, readwrite) NSString *handle;
@property (nonatomic, readwrite) NSString *grampsClass;
@end

@implementation MGBacklink
@end

#pragma mark - Base

@implementation MGGrampsDatabase {
    sqlite3 *_db;
    NSCache<NSString *, MGGrampsObject *> *_cache;
    NSDictionary<NSString *, id> *_metadata;
    int64_t _dataVersion;
    struct stat _fileStat;
}

+ (NSInteger)supportedSchemaVersion
{
    return 21;
}

+ (BOOL)isGrampsDatabaseDirectory:(NSURL *)directoryURL
{
    return [[NSFileManager defaultManager] fileExistsAtPath:[directoryURL URLByAppendingPathComponent:@"database.txt"].path];
}

static NSString *ReadTextFile(NSURL *url)
{
    NSString *s = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSError *MakeError(MGGrampsError code, NSString *message, NSDictionary *extra)
{
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:extra ?: @{}];
    info[NSLocalizedDescriptionKey] = message;
    return [NSError errorWithDomain:MGGrampsErrorDomain code:code userInfo:info];
}

- (NSError *)sqliteError:(int)rc context:(NSString *)context
{
    NSString *msg = _db ? @(sqlite3_errmsg(_db)) : @(sqlite3_errstr(rc));
    return MakeError(MGGrampsErrorSQLite,
                     [NSString stringWithFormat:@"Erreur SQLite (%@) : %@", context, msg],
                     @{MGSQLiteErrorCodeKey: @(rc)});
}

- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL readOnly:(BOOL)readOnly error:(NSError **)error
{
    self = [super init];
    if (!self) return nil;
    _directoryURL = directoryURL;
    _readOnly = readOnly;
    _cache = [[NSCache alloc] init];
    _cache.countLimit = 20000;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *backendURL = [directoryURL URLByAppendingPathComponent:@"database.txt"];
    NSURL *sqliteURL = [directoryURL URLByAppendingPathComponent:@"sqlite.db"];
    if (![fm fileExistsAtPath:backendURL.path] || ![fm fileExistsAtPath:sqliteURL.path]) {
        if (error) *error = MakeError(MGGrampsErrorNotADatabase,
                                      [NSString stringWithFormat:@"« %@ » n'est pas une base Gramps.", directoryURL.lastPathComponent], nil);
        return nil;
    }
    NSString *backend = ReadTextFile(backendURL);
    if (![backend isEqualToString:@"sqlite"]) {
        if (error) *error = MakeError(MGGrampsErrorUnsupportedBackend,
                                      [NSString stringWithFormat:@"Cette base utilise le moteur « %@ » : seul SQLite est pris en charge.", backend], nil);
        return nil;
    }
    _treeName = ReadTextFile([directoryURL URLByAppendingPathComponent:@"name.txt"]) ?: directoryURL.lastPathComponent;

    int flags = (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE) | SQLITE_OPEN_FULLMUTEX;
    int rc = sqlite3_open_v2(sqliteURL.fileSystemRepresentation, &_db, flags, NULL);
    if (rc != SQLITE_OK) {
        if (error) *error = [self sqliteError:rc context:@"ouverture"];
        [self close];
        return nil;
    }
    sqlite3_busy_timeout(_db, 5000);
    [self noteFileState];

    if (![self loadMetadata:error]) {
        [self close];
        return nil;
    }
    id version = _metadata[@"version"];
    _schemaVersion = [version respondsToSelector:@selector(integerValue)] ? [version integerValue] : 0;
    if (_schemaVersion != MGGrampsDatabase.supportedSchemaVersion) {
        NSString *msg = _schemaVersion > MGGrampsDatabase.supportedSchemaVersion
            ? [NSString stringWithFormat:@"Cette base a été créée par une version plus récente de Gramps (schéma %ld). McGen prend en charge Gramps 6.0 (schéma %ld).", (long)_schemaVersion, (long)MGGrampsDatabase.supportedSchemaVersion]
            : [NSString stringWithFormat:@"Cette base a été créée par une version plus ancienne de Gramps (schéma %ld). Ouvrez-la avec Gramps 6 pour la mettre à niveau.", (long)_schemaVersion];
        if (error) *error = MakeError(MGGrampsErrorUnsupportedSchema, msg, nil);
        [self close];
        return nil;
    }
    return self;
}

- (void)dealloc
{
    [self close];
}

- (void)close
{
    if (_db) {
        sqlite3_close_v2(_db);
        _db = NULL;
    }
    [_cache removeAllObjects];
}

#pragma mark - Modifications extérieures

- (NSURL *)sqliteURL { return [self.directoryURL URLByAppendingPathComponent:@"sqlite.db"]; }

- (int64_t)currentDataVersion
{
    __block int64_t v = -1;
    [self query:@"PRAGMA data_version" bindings:@[] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) { v = sqlite3_column_int64(stmt, 0); }];
    return v;
}

- (void)noteFileState
{
    if (stat(self.sqliteURL.fileSystemRepresentation, &_fileStat) != 0) memset(&_fileStat, 0, sizeof _fileStat);
    _dataVersion = [self currentDataVersion];
}

- (BOOL)fileWasReplaced
{
    struct stat st;
    if (stat(self.sqliteURL.fileSystemRepresentation, &st) != 0) return YES;
    return st.st_ino != _fileStat.st_ino || st.st_dev != _fileStat.st_dev;
}

- (BOOL)hasExternalChanges
{
    if (!_db) return NO;
    return [self fileWasReplaced] || [self currentDataVersion] != _dataVersion;
}

- (BOOL)reloadAfterExternalChange:(NSError **)error
{
    if ([self fileWasReplaced]) {
        if (_db) { sqlite3_close_v2(_db); _db = NULL; }
        int flags = (self.readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE) | SQLITE_OPEN_FULLMUTEX;
        int rc = sqlite3_open_v2(self.sqliteURL.fileSystemRepresentation, &_db, flags, NULL);
        if (rc != SQLITE_OK) {
            if (error) *error = [self sqliteError:rc context:@"réouverture"];
            if (_db) { sqlite3_close_v2(_db); _db = NULL; }
            return NO;
        }
        sqlite3_busy_timeout(_db, 5000);
    }
    [_cache removeAllObjects];
    _treeName = ReadTextFile([self.directoryURL URLByAppendingPathComponent:@"name.txt"]) ?: self.directoryURL.lastPathComponent;
    BOOL ok = [self loadMetadata:error];
    [self noteFileState];
    return ok;
}

#pragma mark - Requêtes

/// Exécute une requête préparée ; le bloc est appelé pour chaque ligne.
- (BOOL)query:(NSString *)sql
     bindings:(NSArray *)bindings
        error:(NSError **)error
          row:(void (^)(sqlite3_stmt *stmt, BOOL *stop))rowBlock
{
    if (!_db) return NO;
    sqlite3_stmt *stmt = NULL;
    int rc = sqlite3_prepare_v2(_db, sql.UTF8String, -1, &stmt, NULL);
    if (rc != SQLITE_OK) {
        if (error) *error = [self sqliteError:rc context:sql];
        return NO;
    }
    int idx = 1;
    for (id value in bindings) {
        if ([value isKindOfClass:[NSString class]]) {
            sqlite3_bind_text(stmt, idx, [value UTF8String], -1, SQLITE_TRANSIENT);
        } else if ([value isKindOfClass:[NSNumber class]]) {
            const char *t = [value objCType];
            if (strcmp(t, "d") == 0 || strcmp(t, "f") == 0) sqlite3_bind_double(stmt, idx, [value doubleValue]);
            else sqlite3_bind_int64(stmt, idx, [value longLongValue]);
        } else {
            sqlite3_bind_null(stmt, idx);
        }
        idx++;
    }
    BOOL stop = NO;
    while (!stop && (rc = sqlite3_step(stmt)) == SQLITE_ROW) {
        if (rowBlock) rowBlock(stmt, &stop);
    }
    BOOL ok = stop || rc == SQLITE_DONE;
    if (!ok && error) *error = [self sqliteError:rc context:sql];
    sqlite3_finalize(stmt);
    return ok;
}

- (sqlite3 *)sqliteHandle { return _db; }

- (BOOL)execute:(NSString *)sql bindings:(NSArray *)bindings error:(NSError **)error
{
    return [self query:sql bindings:bindings error:error row:nil];
}

- (void)invalidateAfterWrite
{
    [_cache removeAllObjects];
    [self loadMetadata:NULL];
}

static NSString *ColumnString(sqlite3_stmt *stmt, int col)
{
    const unsigned char *text = sqlite3_column_text(stmt, col);
    return text ? [NSString stringWithUTF8String:(const char *)text] : nil;
}

static NSData *ColumnData(sqlite3_stmt *stmt, int col)
{
    const void *bytes = sqlite3_column_blob(stmt, col);
    int length = sqlite3_column_bytes(stmt, col);
    return bytes ? [NSData dataWithBytes:bytes length:(NSUInteger)length] : nil;
}

static id ParseJSON(NSData *data)
{
    if (!data) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
}

#pragma mark - Métadonnées

- (BOOL)loadMetadata:(NSError **)error
{
    NSMutableDictionary *metadata = [NSMutableDictionary dictionary];
    BOOL ok = [self query:@"SELECT setting, json_data FROM metadata" bindings:@[] error:error row:^(sqlite3_stmt *stmt, BOOL *stop) {
        NSString *key = ColumnString(stmt, 0);
        NSDictionary *doc = ParseJSON(ColumnData(stmt, 1));
        if (key && [doc isKindOfClass:[NSDictionary class]] && doc[@"value"]) {
            metadata[key] = doc[@"value"];
        }
    }];
    if (!ok) {
        if (error && *error) {
            NSError *underlying = *error;
            *error = MakeError(MGGrampsErrorNotADatabase,
                               @"Cette base n'est pas au format de Gramps 6 (métadonnées illisibles).",
                               @{NSUnderlyingErrorKey: underlying});
        }
        return NO;
    }
    _metadata = metadata;
    return YES;
}

- (id)metadataValueForKey:(NSString *)key
{
    return _metadata[key];
}

- (NSString *)defaultPersonHandle
{
    id v = _metadata[@"default-person-handle"];
    return ([v isKindOfClass:[NSString class]] && [v length]) ? v : nil;
}

- (NSString *)mediaPath
{
    id v = _metadata[@"media-path"];
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

- (void)reloadTreeName
{
    _treeName = ReadTextFile([_directoryURL URLByAppendingPathComponent:@"name.txt"]) ?: _directoryURL.lastPathComponent;
}

#pragma mark - Objets

- (NSUInteger)countOfKind:(MGObjectKind)kind
{
    __block NSUInteger count = 0;
    NSString *sql = [NSString stringWithFormat:@"SELECT count(*) FROM %@", MGTableNameForKind(kind)];
    [self query:sql bindings:@[] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
        count = (NSUInteger)sqlite3_column_int64(stmt, 0);
    }];
    return count;
}

- (NSArray<NSString *> *)handlesOfKind:(MGObjectKind)kind
{
    NSMutableArray *handles = [NSMutableArray array];
    NSString *sql = [NSString stringWithFormat:@"SELECT handle FROM %@", MGTableNameForKind(kind)];
    [self query:sql bindings:@[] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
        NSString *h = ColumnString(stmt, 0);
        if (h) [handles addObject:h];
    }];
    return handles;
}

- (NSMutableDictionary *)JSONForHandle:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error
{
    __block NSData *data = nil;
    NSString *sql = [NSString stringWithFormat:@"SELECT json_data FROM %@ WHERE handle = ?", MGTableNameForKind(kind)];
    if (![self query:sql bindings:@[handle ?: @""] error:error row:^(sqlite3_stmt *stmt, BOOL *stop) {
        data = ColumnData(stmt, 0);
        *stop = YES;
    }]) {
        return nil;
    }
    if (!data) return nil;
    id json = ParseJSON(data);
    if (![json isKindOfClass:[NSMutableDictionary class]]) {
        if (error) *error = MakeError(MGGrampsErrorCorruptObject,
                                      [NSString stringWithFormat:@"Objet illisible : %@ %@", MGClassNameForKind(kind), handle], nil);
        return nil;
    }
    return json;
}

- (MGGrampsObject *)objectWithHandle:(NSString *)handle kind:(MGObjectKind)kind
{
    if (!handle.length) return nil;
    NSString *key = [NSString stringWithFormat:@"%ld:%@", (long)kind, handle];
    MGGrampsObject *obj = [_cache objectForKey:key];
    if (obj) return obj;
    NSMutableDictionary *json = [self JSONForHandle:handle kind:kind error:NULL];
    if (!json) return nil;
    obj = [[MGClassForKind(kind) alloc] initWithJSON:json];
    [_cache setObject:obj forKey:key];
    return obj;
}

- (MGGrampsObject *)objectWithGrampsID:(NSString *)grampsID kind:(MGObjectKind)kind
{
    __block NSString *handle = nil;
    NSString *sql = [NSString stringWithFormat:@"SELECT handle FROM %@ WHERE gramps_id = ?", MGTableNameForKind(kind)];
    [self query:sql bindings:@[grampsID ?: @""] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
        handle = ColumnString(stmt, 0);
        *stop = YES;
    }];
    return handle ? [self objectWithHandle:handle kind:kind] : nil;
}

- (void)enumerateObjectsOfKind:(MGObjectKind)kind usingBlock:(void (^)(__kindof MGGrampsObject *, BOOL *))block
{
    Class cls = MGClassForKind(kind);
    NSString *sql = [NSString stringWithFormat:@"SELECT json_data FROM %@", MGTableNameForKind(kind)];
    [self query:sql bindings:@[] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
        id json = ParseJSON(ColumnData(stmt, 0));
        if ([json isKindOfClass:[NSMutableDictionary class]]) {
            block([[cls alloc] initWithJSON:json], stop);
        }
    }];
}

- (MGPerson *)personWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindPerson]; }
- (MGFamily *)familyWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindFamily]; }
- (MGEvent *)eventWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindEvent]; }
- (MGPlace *)placeWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindPlace]; }
- (MGCitation *)citationWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindCitation]; }
- (MGSource *)sourceWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindSource]; }
- (MGMedia *)mediaWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindMedia]; }
- (MGNote *)noteWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindNote]; }
- (MGRepository *)repositoryWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindRepository]; }
- (MGTag *)tagWithHandle:(NSString *)h { return [self objectWithHandle:h kind:MGObjectKindTag]; }

- (NSArray<MGBacklink *> *)backlinksToHandle:(NSString *)handle grampsClass:(NSString *)grampsClass
{
    NSMutableArray *links = [NSMutableArray array];
    NSString *sql = grampsClass
        ? @"SELECT obj_handle, obj_class FROM reference WHERE ref_handle = ? AND obj_class = ?"
        : @"SELECT obj_handle, obj_class FROM reference WHERE ref_handle = ?";
    NSArray *bindings = grampsClass ? @[handle ?: @"", grampsClass] : @[handle ?: @""];
    [self query:sql bindings:bindings error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
        MGBacklink *link = [[MGBacklink alloc] init];
        link.handle = ColumnString(stmt, 0) ?: @"";
        link.grampsClass = ColumnString(stmt, 1) ?: @"";
        [links addObject:link];
    }];
    return links;
}

#pragma mark - Index des personnes

- (NSArray<MGPersonSummary *> *)personSummaries
{
    // 1. Personnes : colonnes secondaires + références de naissance et décès.
    NSMutableArray<MGPersonSummary *> *summaries = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray *> *birthEvents = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSMutableArray *> *deathEvents = [NSMutableDictionary dictionary];
    [self query:@"SELECT handle, gramps_id, given_name, surname, gender, json_data FROM person"
       bindings:@[] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
        MGPersonSummary *s = [[MGPersonSummary alloc] initWithHandle:@"" grampsID:@"" givenName:@"" surname:@""
                                                              gender:MGGenderUnknown birthDate:nil deathDate:nil];
        s.handle = ColumnString(stmt, 0) ?: @"";
        s.grampsID = ColumnString(stmt, 1) ?: @"";
        s.givenName = ColumnString(stmt, 2) ?: @"";
        s.surname = ColumnString(stmt, 3) ?: @"";
        s.gender = (MGGender)sqlite3_column_int(stmt, 4);
        id json = ParseJSON(ColumnData(stmt, 5));
        if ([json isKindOfClass:[NSDictionary class]]) {
            MGPerson *person = [[MGPerson alloc] initWithJSON:json];
            s.callName = person.primaryName.call ?: @"";
            s.parentFamilyHandles = person.parentFamilyHandles ?: @[];
            s.familyHandles = person.familyHandles ?: @[];
            NSArray *tags = json[@"tag_list"];
            s.tagHandles = [tags isKindOfClass:[NSArray class]] ? tags : @[];
            NSString *birth = person.birthRef.ref, *death = person.deathRef.ref;
            if (birth.length) {
                if (!birthEvents[birth]) birthEvents[birth] = [NSMutableArray array];
                [birthEvents[birth] addObject:s];
            }
            if (death.length) {
                s.hasDeath = YES;
                if (!deathEvents[death]) deathEvents[death] = [NSMutableArray array];
                [deathEvents[death] addObject:s];
            }
        }
        [summaries addObject:s];
    }];

    // 2. Dates des événements de naissance et de décès (un seul parcours de la table event).
    if (birthEvents.count || deathEvents.count) {
        [self query:@"SELECT handle, json_data FROM event" bindings:@[] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
            NSString *h = ColumnString(stmt, 0);
            NSArray *births = h ? birthEvents[h] : nil;
            NSArray *deaths = h ? deathEvents[h] : nil;
            if (!births && !deaths) return;
            id json = ParseJSON(ColumnData(stmt, 1));
            if (![json isKindOfClass:[NSDictionary class]]) return;
            MGDate *date = [[MGEvent alloc] initWithJSON:json].date;
            if (!date || date.isEmpty) return;
            for (MGPersonSummary *s in births) s.birthDate = date;
            for (MGPersonSummary *s in deaths) s.deathDate = date;
        }];
    }
    return summaries;
}

- (NSArray<MGFamilyLink *> *)familyLinks
{
    NSMutableArray *links = [NSMutableArray array];
    [self query:@"SELECT handle, json_data FROM family" bindings:@[] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
        id json = ParseJSON(ColumnData(stmt, 1));
        if (![json isKindOfClass:[NSDictionary class]]) return;
        MGFamily *f = [[MGFamily alloc] initWithJSON:json];
        [links addObject:[[MGFamilyLink alloc] initWithHandle:ColumnString(stmt, 0) ?: f.handle father:f.fatherHandle
                                                       mother:f.motherHandle children:f.childHandles]];
    }];
    return links;
}

#pragma mark - Médias

/// expand_path() de Gramps : variables d'environnement ($VAR, ${VAR}) et « ~ ».
static NSString *ExpandPath(NSString *path)
{
    NSDictionary *env = [[NSProcessInfo processInfo] environment];
    NSMutableString *result = [NSMutableString string];
    NSScanner *scanner = [NSScanner scannerWithString:path];
    scanner.charactersToBeSkipped = nil;
    NSCharacterSet *nameChars = [NSCharacterSet characterSetWithCharactersInString:
                                 @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"];
    while (!scanner.isAtEnd) {
        NSString *chunk = nil;
        if ([scanner scanUpToString:@"$" intoString:&chunk]) [result appendString:chunk];
        if (scanner.isAtEnd) break;
        scanner.scanLocation += 1;   // '$'
        NSString *name = nil;
        BOOL braced = [scanner scanString:@"{" intoString:NULL];
        [scanner scanCharactersFromSet:nameChars intoString:&name];
        if (braced) [scanner scanString:@"}" intoString:NULL];
        NSString *value = name ? env[name] : nil;
        if (value) {
            [result appendString:value];
        } else {
            [result appendFormat:braced ? @"${%@}" : @"$%@", name ?: @""];
        }
    }
    return [result stringByExpandingTildeInPath];
}

- (NSURL *)resolvedMediaBaseURL
{
    NSString *mpath = self.mediaPath;
    if (!mpath) {
        mpath = [NSSearchPathForDirectoriesInDomains(NSPicturesDirectory, NSUserDomainMask, YES) firstObject]
            ?: NSHomeDirectory();
    }
    mpath = ExpandPath(mpath);
    if (!mpath.isAbsolutePath) {
        mpath = [self.directoryURL.path stringByAppendingPathComponent:mpath];
    }
    return [NSURL fileURLWithPath:mpath.stringByStandardizingPath isDirectory:YES];
}

- (NSURL *)resolvedURLForMediaPath:(NSString *)path
{
    if ([path hasPrefix:@"http://"] || [path hasPrefix:@"https://"]) {
        NSURL *url = [NSURL URLWithString:path];
        if (url) return url;
    }
    if (path.isAbsolutePath) return [NSURL fileURLWithPath:path];
    return [[self.resolvedMediaBaseURL URLByAppendingPathComponent:path] URLByStandardizingPath];
}

@end
