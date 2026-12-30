//
//  MGDatabaseWriterTests.m
//  McGenCoreTests
//
//  Moteur d'écriture sur des copies des bases de test : création, modification, suppression
//  avec retrait des références, statistiques, métadonnées ; cohérence des colonnes secondaires
//  et de la table reference après chaque action ; annulation totale = base identique.
//

#import <XCTest/XCTest.h>
#import <sqlite3.h>
#import "MGTestSupport.h"
#import "MGDatabaseWriter.h"
#import "MGGrampsSchema.h"
#import "MGGrampsJSON.h"
#import "MGGrampsConfig.h"

@interface MGDatabaseWriterTests : XCTestCase
@property (nonatomic, strong) NSURL *directory;
@property (nonatomic, strong) MGGrampsDatabase *db;
@property (nonatomic, strong) MGDatabaseWriter *writer;
@end

@implementation MGDatabaseWriterTests

- (void)openCopyOf:(NSString *)name
{
    self.directory = [[NSFileManager defaultManager].temporaryDirectory URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
    XCTAssertTrue([[NSFileManager defaultManager] copyItemAtURL:MGFixtureDatabaseURL(name) toURL:self.directory error:NULL]);
    NSError *error = nil;
    self.db = [[MGGrampsDatabase alloc] initWithDirectoryURL:self.directory readOnly:NO error:&error];
    XCTAssertNotNil(self.db, @"%@", error);
    self.writer = [[MGDatabaseWriter alloc] initWithDatabase:self.db config:[[MGGrampsConfig alloc] initWithString:@""]];
    self.writer.clock = ^NSDate *{ return [NSDate dateWithTimeIntervalSince1970:1800000000]; };
}

- (void)tearDown
{
    [self.db close];
    if (self.directory) [[NSFileManager defaultManager] removeItemAtURL:self.directory error:NULL];
}

#pragma mark Outils

static id Value(sqlite3_stmt *st, int i)
{
    switch (sqlite3_column_type(st, i)) {
        case SQLITE_INTEGER: return @(sqlite3_column_int64(st, i));
        case SQLITE_FLOAT: return @(sqlite3_column_double(st, i));
        case SQLITE_NULL: return [NSNull null];
        case SQLITE_BLOB: return [NSData dataWithBytes:sqlite3_column_blob(st, i) length:(NSUInteger)sqlite3_column_bytes(st, i)];
        default: { const unsigned char *t = sqlite3_column_text(st, i); return t ? @((const char *)t) : @""; }
    }
}

- (NSArray *)rowsWithFormat:(NSString *)format arg:(NSString *)arg
{
    return [self rows:[format stringByReplacingOccurrencesOfString:@"%@" withString:arg]];
}

- (NSArray *)rows:(NSString *)sql
{
    sqlite3 *h = NULL;
    sqlite3_open_v2([self.directory URLByAppendingPathComponent:@"sqlite.db"].fileSystemRepresentation, &h, SQLITE_OPEN_READONLY, NULL);
    sqlite3_stmt *st;
    NSMutableArray *rows = [NSMutableArray array];
    XCTAssertEqual(sqlite3_prepare_v2(h, sql.UTF8String, -1, &st, NULL), SQLITE_OK, @"%s", sqlite3_errmsg(h));
    while (sqlite3_step(st) == SQLITE_ROW) {
        NSMutableArray *row = [NSMutableArray array];
        for (int i = 0; i < sqlite3_column_count(st); i++) [row addObject:Value(st, i)];
        [rows addObject:row];
    }
    sqlite3_finalize(st);
    sqlite3_close(h);
    return rows;
}

/// Contenu complet de la base (hors compteurs d'identifiants, qu'on ne décrémente pas).
- (NSDictionary *)dump
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (MGObjectKind k = MGObjectKindPerson; k <= MGObjectKindTag; k++) {
        NSString *t = MGTableNameForKind(k);
        d[t] = [self rowsWithFormat:@"SELECT * FROM %@ ORDER BY handle" arg:t];
    }
    d[@"reference"] = [self rows:@"SELECT * FROM reference ORDER BY obj_handle, ref_handle"];
    d[@"gender_stats"] = [self rows:@"SELECT * FROM gender_stats ORDER BY given_name"];
    d[@"metadata"] = [self rows:@"SELECT * FROM metadata WHERE setting NOT LIKE '%map_index' ORDER BY setting"];
    return d;
}

/// Colonnes secondaires et références de chaque objet conformes à son JSON.
- (void)assertConsistent
{
    NSMutableDictionary<NSString *, NSMutableSet *> *refs = [NSMutableDictionary dictionary];
    for (NSArray *r in [self rows:@"SELECT obj_handle, ref_class, ref_handle FROM reference"]) {
        if (!refs[r[0]]) refs[r[0]] = [NSMutableSet set];
        [refs[r[0]] addObject:@[r[1], r[2]]];
    }
    for (MGObjectKind k = MGObjectKindPerson; k <= MGObjectKindTag; k++) {
        NSArray *cols = [MGGrampsSchema secondaryColumnsForKind:k];
        NSString *sql = [NSString stringWithFormat:@"SELECT handle, json_data, %@ FROM %@", [cols componentsJoinedByString:@", "], MGTableNameForKind(k)];
        for (NSArray *row in [self rows:sql]) {
            NSDictionary *json = [MGGrampsJSON objectWithString:row[1]];
            NSDictionary *values = [MGGrampsSchema secondaryValuesForKind:k json:json];
            for (NSUInteger i = 0; i < cols.count; i++) XCTAssertEqualObjects(values[cols[i]], row[i + 2], @"%@ . %@", row[0], cols[i]);
            XCTAssertEqualObjects([MGGrampsSchema referencesOfJSON:json], refs[row[0]] ?: [NSSet set], @"références de %@", row[0]);
            XCTAssertEqualObjects([MGGrampsJSON stringWithObject:json], row[1]);
            [refs removeObjectForKey:row[0]];
        }
    }
    XCTAssertEqual(refs.count, 0u, @"références d'objets disparus : %@", refs.allKeys);
}

- (NSString *)h:(NSString *)gid kind:(MGObjectKind)kind
{
    NSString *sql = [NSString stringWithFormat:@"SELECT handle FROM %@ WHERE gramps_id = '%@'", MGTableNameForKind(kind), gid];
    return [self rows:sql].firstObject[0];
}

#pragma mark Tests

- (void)testHandlesAndIDs
{
    XCTAssertEqualObjects([MGDatabaseWriter formatGrampsID:@"I%04d" index:42], @"I0042");
    XCTAssertEqualObjects([MGDatabaseWriter formatGrampsID:@"F%d" index:7], @"F7");
    XCTAssertEqualObjects([MGDatabaseWriter formatGrampsID:@"P-%05d-x" index:3], @"P-00003-x");
    [self openCopyOf:@"cases"];
    __block NSString *handle = nil, *gid1 = nil, *gid2 = nil;
    [self.writer performTransaction:@"ids" error:NULL block:^BOOL(MGWriteTransaction *t, NSError **e) {
        handle = [t newHandle];
        gid1 = [t nextGrampsIDForKind:MGObjectKindPerson];
        gid2 = [t nextGrampsIDForKind:MGObjectKindPerson];
        return YES;
    }];
    // Format de Gramps : temps × 10 000 en hexadécimal (au moins 8 chiffres), puis le hasard.
    NSString *timePart = [NSString stringWithFormat:@"%08llx", 18000000000000ULL];
    XCTAssertTrue([handle hasPrefix:timePart]);
    XCTAssertGreaterThanOrEqual(handle.length, 16u);
    // Compteur à 0 dans la base : I0000 est libre, puis I0008 après les I0001…I0007 existants.
    XCTAssertEqualObjects(gid1, @"I0000");
    XCTAssertEqualObjects(gid2, @"I0008");
    XCTAssertEqualObjects([self rows:@"SELECT json_data FROM metadata WHERE setting = 'pmap_index'"].firstObject[0], @"{\"type\":\"int\",\"value\":9}");
}

- (void)testCreateModifyPersonAndUndoAll
{
    [self openCopyOf:@"cases"];
    NSDictionary *initial = [self dump];
    NSError *error = nil;
    __block NSString *handle = nil;
    MGChangeSet *create = [self.writer performTransaction:@"Nouvelle personne" error:&error block:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSMutableDictionary *p = [t newObjectOfKind:MGObjectKindPerson];
        p[@"gender"] = @1;
        p[@"primary_name"][@"first_name"] = @"Gaspard Émile";
        NSMutableDictionary *s = [MGGrampsJSON templateForClass:@"Surname"];
        s[@"surname"] = @"Fictier";
        p[@"primary_name"][@"surname_list"] = [NSMutableArray arrayWithObject:s];
        handle = p[@"handle"];
        return [t commitObject:p kind:MGObjectKindPerson error:e];
    }];
    XCTAssertNotNil(create, @"%@", error);
    XCTAssertEqual(create.changes.count, 1u);
    NSArray *row = [self rowsWithFormat:@"SELECT given_name, surname, gramps_id, gender, change FROM person WHERE handle = '%@'" arg:handle].firstObject;
    XCTAssertEqualObjects(row, (@[@"Gaspard Émile", @"Fictier", @"I0000", @1, @1800000000]));
    // Homme : compté dans la colonne « female » de gender_stats, comme le fait Gramps.
    XCTAssertEqualObjects([self rows:@"SELECT female, male, unknown FROM gender_stats WHERE given_name = 'Gaspard'"].firstObject, (@[@1, @0, @0]));
    [self assertConsistent];

    // Modification : prénom et type de nom personnalisé.
    MGChangeSet *edit = [self.writer performTransaction:@"Modifier" error:&error block:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSMutableDictionary *p = [t objectWithHandle:handle kind:MGObjectKindPerson];
        p[@"primary_name"][@"first_name"] = @"Gustave";
        p[@"primary_name"][@"type"] = [@{@"_class": @"NameType", @"value": @0, @"string": @"Nom de plume"} mutableCopy];
        return [t commitObject:p kind:MGObjectKindPerson error:e];
    }];
    XCTAssertNotNil(edit);
    XCTAssertEqualObjects([self rows:@"SELECT female FROM gender_stats WHERE given_name = 'Gaspard'"].firstObject[0], @0);
    XCTAssertEqualObjects([self rows:@"SELECT female FROM gender_stats WHERE given_name = 'Gustave'"].firstObject[0], @1);
    XCTAssertTrue([[self rows:@"SELECT json_data FROM metadata WHERE setting = 'name_types'"].firstObject[0] containsString:@"Nom de plume"]);
    [self assertConsistent];

    // Annulation des deux actions : la base revient à l'identique.
    XCTAssertTrue([self.writer applyChangeSet:edit reverse:YES error:&error], @"%@", error);
    XCTAssertTrue([self.writer applyChangeSet:create reverse:YES error:&error], @"%@", error);
    NSDictionary *after = [self dump];
    for (NSString *table in initial) XCTAssertEqualObjects(after[table], initial[table], @"table %@", table);
    // Rétablissement.
    XCTAssertTrue([self.writer applyChangeSet:create reverse:NO error:&error]);
    XCTAssertTrue([self.writer applyChangeSet:edit reverse:NO error:&error]);
    XCTAssertEqualObjects([self rowsWithFormat:@"SELECT given_name FROM person WHERE handle = '%@'" arg:handle].firstObject[0], @"Gustave");
    [self assertConsistent];
}

- (void)testDeletePersonCleansFamiliesAndReferences
{
    [self openCopyOf:@"cases"];
    NSDictionary *initial = [self dump];
    NSString *anatole = [self h:@"I0001" kind:MGObjectKindPerson];
    NSString *family = [self h:@"F0001" kind:MGObjectKindFamily];
    NSError *error = nil;
    MGChangeSet *set = [self.writer performTransaction:@"Supprimer" error:&error block:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t deletePersonWithHandle:anatole error:e];
    }];
    XCTAssertNotNil(set, @"%@", error);
    XCTAssertEqual([self rowsWithFormat:@"SELECT 1 FROM person WHERE handle = '%@'" arg:anatole].count, 0u);
    // La famille garde la mère et l'enfant, sans père.
    NSDictionary *f = [MGGrampsJSON objectWithString:[self rowsWithFormat:@"SELECT json_data FROM family WHERE handle = '%@'" arg:family].firstObject[0]];
    XCTAssertEqualObjects(f[@"father_handle"], [NSNull null]);
    XCTAssertNotEqualObjects(f[@"mother_handle"], [NSNull null]);
    // Plus aucune référence vers lui (le témoin Hippolyte n'avait pas de lien direct).
    XCTAssertEqual([self rowsWithFormat:@"SELECT 1 FROM reference WHERE ref_handle = '%@'" arg:anatole].count, 0u);
    [self assertConsistent];
    XCTAssertTrue([self.writer applyChangeSet:set reverse:YES error:&error], @"%@", error);
    NSDictionary *after = [self dump];
    for (NSString *table in initial) XCTAssertEqualObjects(after[table], initial[table], @"table %@", table);
}

- (void)testDeleteEventFixesBirthAndDeathIndexes
{
    [self openCopyOf:@"cases"];
    NSString *anatole = [self h:@"I0001" kind:MGObjectKindPerson];
    NSString *birth = [self h:@"E0001" kind:MGObjectKindEvent];
    NSDictionary *before = [MGGrampsJSON objectWithString:[self rowsWithFormat:@"SELECT json_data FROM person WHERE handle = '%@'" arg:anatole].firstObject[0]];
    NSInteger deathIndex = [before[@"death_ref_index"] integerValue];
    XCTAssertEqual([before[@"birth_ref_index"] integerValue], 0);
    MGChangeSet *set = [self.writer performTransaction:@"Supprimer l'événement" error:NULL block:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t removeObjectWithHandle:birth kind:MGObjectKindEvent error:e];
    }];
    XCTAssertNotNil(set);
    NSDictionary *p = [MGGrampsJSON objectWithString:[self rowsWithFormat:@"SELECT json_data FROM person WHERE handle = '%@'" arg:anatole].firstObject[0]];
    XCTAssertEqualObjects(p[@"birth_ref_index"], @(-1));
    XCTAssertEqualObjects(p[@"death_ref_index"], @(deathIndex - 1));   // la liste a perdu sa première référence
    [self assertConsistent];
}

- (void)testDeleteCitationAndNoteEverywhere
{
    [self openCopyOf:@"cases"];
    NSString *citation = [self h:@"C0002" kind:MGObjectKindCitation];
    NSUInteger referrers = [self rowsWithFormat:@"SELECT DISTINCT obj_handle FROM reference WHERE ref_handle = '%@'" arg:citation].count;
    XCTAssertGreaterThan(referrers, 0u);
    MGChangeSet *set = [self.writer performTransaction:@"Supprimer la citation" error:NULL block:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t removeObjectWithHandle:citation kind:MGObjectKindCitation error:e];
    }];
    XCTAssertEqual(set.changes.count, referrers + 1);
    XCTAssertEqual([self rowsWithFormat:@"SELECT 1 FROM reference WHERE ref_handle = '%@'" arg:citation].count, 0u);
    [self assertConsistent];
}

- (void)testCustomEventTypeAndRollback
{
    [self openCopyOf:@"cases"];
    NSDictionary *initial = [self dump];
    // Une action qui échoue ne laisse aucune trace.
    NSError *error = nil;
    MGChangeSet *failed = [self.writer performTransaction:@"Échec" error:&error block:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSMutableDictionary *ev = [t newObjectOfKind:MGObjectKindEvent];
        [t commitObject:ev kind:MGObjectKindEvent error:e];
        *e = [NSError errorWithDomain:@"test" code:1 userInfo:nil];
        return NO;
    }];
    XCTAssertNil(failed);
    XCTAssertEqualObjects([self dump], initial);
    MGChangeSet *set = [self.writer performTransaction:@"Événement" error:&error block:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSMutableDictionary *ev = [t newObjectOfKind:MGObjectKindEvent];
        ev[@"type"] = [@{@"_class": @"EventType", @"value": @0, @"string": @"Tirage au sort"} mutableCopy];
        ev[@"description"] = @"Classe 1928";
        return [t commitObject:ev kind:MGObjectKindEvent error:e];
    }];
    XCTAssertNotNil(set);
    XCTAssertTrue([[self rows:@"SELECT json_data FROM metadata WHERE setting = 'event_names'"].firstObject[0] containsString:@"Tirage au sort"]);
    [self assertConsistent];
    XCTAssertTrue([self.writer applyChangeSet:set reverse:YES error:&error]);
    XCTAssertEqualObjects([self dump], initial);
}

- (void)testDefaultPersonAndBackup
{
    [self openCopyOf:@"cases"];
    NSURL *backups = [self.directory URLByAppendingPathComponent:@"sauvegardes" isDirectory:YES];
    self.writer.backupDirectoryURL = backups;
    NSString *octave = [self h:@"I0003" kind:MGObjectKindPerson];
    MGChangeSet *set = [self.writer performTransaction:@"Référence" error:NULL block:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t setDefaultPersonHandle:octave error:e];
    }];
    XCTAssertNotNil(set);
    XCTAssertEqualObjects(self.db.defaultPersonHandle, octave);
    XCTAssertNotNil(self.writer.backupFileURL);
    XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:self.writer.backupFileURL.path]);
    // La sauvegarde est l'état d'avant la première écriture.
    MGGrampsDatabase *saved = [[MGGrampsDatabase alloc] initWithDirectoryURL:self.directory readOnly:YES error:NULL];
    XCTAssertNotNil(saved);
    sqlite3 *b = NULL;
    sqlite3_open_v2(self.writer.backupFileURL.fileSystemRepresentation, &b, SQLITE_OPEN_READONLY, NULL);
    sqlite3_stmt *st;
    sqlite3_prepare_v2(b, "SELECT json_data FROM metadata WHERE setting = 'default-person-handle'", -1, &st, NULL);
    BOOL hasDefault = sqlite3_step(st) == SQLITE_ROW;
    sqlite3_finalize(st);
    sqlite3_close(b);
    XCTAssertFalse(hasDefault);
    XCTAssertTrue([self.writer applyChangeSet:set reverse:YES error:NULL]);
    XCTAssertNil(self.db.defaultPersonHandle);
}

- (void)testReadOnlyDatabaseRefusesWrites
{
    MGGrampsDatabase *ro = MGOpenFixture(self, @"cases");
    MGDatabaseWriter *w = [[MGDatabaseWriter alloc] initWithDatabase:ro config:[[MGGrampsConfig alloc] initWithString:@""]];
    NSError *error = nil;
    XCTAssertNil([w performTransaction:@"x" error:&error block:^BOOL(MGWriteTransaction *t, NSError **e) { return YES; }]);
    XCTAssertNotNil(error);
}

@end
