//
//  MGCompatibilityBenchTests.m
//  McGenCoreTests
//
//  Banc de compatibilité du moteur d'écriture (L1.1). Les actions de Fixtures/bench/actions.json
//  sont exécutées par McGen sur une copie de la base « cases » ; le résultat doit être identique à
//  celui de Gramps pour les mêmes actions (Fixtures/bench/gramps, produit par
//  Fixtures/make-bench.sh), hors handles (remplacés par les identifiants) et horodatages.
//  Avec MCGEN_BENCH_OUT, la base produite est copiée là pour être vérifiée par Gramps.
//

#import <XCTest/XCTest.h>
#import <sqlite3.h>
#import "MGTestSupport.h"
#import "MGDatabaseWriter.h"
#import "MGGrampsJSON.h"
#import "MGGrampsConfig.h"
#import "MGDate.h"

@interface MGCompatibilityBenchTests : XCTestCase
@end

@implementation MGCompatibilityBenchTests

#pragma mark Actions (au niveau du moteur, comme l'outil Gramps du banc)

static NSString *HandleOf(MGWriteTransaction *t, MGGrampsDatabase *db, NSString *gid, MGObjectKind kind)
{
    return [[db objectWithGrampsID:gid kind:kind] handle];
}

static NSMutableDictionary *DateJSON(NSArray *ymd)
{
    NSInteger y = [ymd[0] integerValue], m = [ymd[1] integerValue], d = [ymd[2] integerValue];
    NSMutableDictionary *date = [MGGrampsJSON templateForClass:@"Date"];
    date[@"dateval"] = [@[@(d), @(m), @(y), @NO] mutableCopy];
    date[@"sortval"] = @([MGDate sortValueForCalendar:0 year:MAX(y, 1) month:MAX(m, 1) day:MAX(d, 1)]);
    return date;
}

- (BOOL)perform:(NSDictionary *)a transaction:(MGWriteTransaction *)t db:(MGGrampsDatabase *)db error:(NSError **)e
{
    NSString *op = a[@"op"];
    if ([op isEqualToString:@"add_person"]) {
        NSMutableDictionary *p = [t newObjectOfKind:MGObjectKindPerson];
        p[@"gender"] = a[@"gender"];
        p[@"primary_name"][@"first_name"] = a[@"first"];
        NSMutableDictionary *s = [MGGrampsJSON templateForClass:@"Surname"];
        s[@"surname"] = a[@"surname"];
        p[@"primary_name"][@"surname_list"] = [NSMutableArray arrayWithObject:s];
        return [t commitObject:p kind:MGObjectKindPerson error:e];
    }
    if ([op isEqualToString:@"add_family"]) {
        NSString *fh = nil;
        NSMutableDictionary *f = [t newObjectOfKind:MGObjectKindFamily];
        fh = f[@"handle"];
        NSString *father = HandleOf(t, db, a[@"father"], MGObjectKindPerson), *mother = HandleOf(t, db, a[@"mother"], MGObjectKindPerson);
        f[@"father_handle"] = father;
        f[@"mother_handle"] = mother;
        if (![t commitObject:f kind:MGObjectKindFamily error:e]) return NO;
        for (NSString *h in @[father, mother]) {
            NSMutableDictionary *p = [t objectWithHandle:h kind:MGObjectKindPerson];
            [p[@"family_list"] addObject:fh];
            if (![t commitObject:p kind:MGObjectKindPerson error:e]) return NO;
        }
        return YES;
    }
    if ([op isEqualToString:@"add_child"]) {
        NSString *fh = HandleOf(t, db, a[@"family"], MGObjectKindFamily), *ch = HandleOf(t, db, a[@"child"], MGObjectKindPerson);
        NSMutableDictionary *f = [t objectWithHandle:fh kind:MGObjectKindFamily];
        NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"ChildRef"];
        ref[@"ref"] = ch;
        [f[@"child_ref_list"] addObject:ref];
        if (![t commitObject:f kind:MGObjectKindFamily error:e]) return NO;
        NSMutableDictionary *c = [t objectWithHandle:ch kind:MGObjectKindPerson];
        [c[@"parent_family_list"] addObject:fh];
        return [t commitObject:c kind:MGObjectKindPerson error:e];
    }
    if ([op isEqualToString:@"add_event"]) {
        NSString *ph = HandleOf(t, db, a[@"person"], MGObjectKindPerson);
        NSMutableDictionary *ev = [t newObjectOfKind:MGObjectKindEvent];
        NSInteger type = [a[@"type"] integerValue];
        ev[@"type"] = [@{@"_class": @"EventType", @"value": @(type), @"string": a[@"custom"] ?: @""} mutableCopy];
        ev[@"date"] = DateJSON(a[@"date"]);
        ev[@"description"] = a[@"description"] ?: @"";
        if (a[@"place"]) ev[@"place"] = HandleOf(t, db, a[@"place"], MGObjectKindPlace);
        if (![t commitObject:ev kind:MGObjectKindEvent error:e]) return NO;
        NSMutableDictionary *p = [t objectWithHandle:ph kind:MGObjectKindPerson];
        NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"EventRef"];
        ref[@"ref"] = ev[@"handle"];
        ref[@"role"] = [@{@"_class": @"EventRoleType", @"value": @1, @"string": @""} mutableCopy];
        [p[@"event_ref_list"] addObject:ref];
        NSInteger index = (NSInteger)[p[@"event_ref_list"] count] - 1;
        if (type == 12 && [p[@"birth_ref_index"] integerValue] == -1) p[@"birth_ref_index"] = @(index);
        if (type == 13 && [p[@"death_ref_index"] integerValue] == -1) p[@"death_ref_index"] = @(index);
        return [t commitObject:p kind:MGObjectKindPerson error:e];
    }
    if ([op isEqualToString:@"add_citation"]) {
        NSMutableDictionary *c = [t newObjectOfKind:MGObjectKindCitation];
        c[@"source_handle"] = HandleOf(t, db, a[@"source"], MGObjectKindSource);
        c[@"page"] = a[@"page"];
        c[@"confidence"] = a[@"confidence"];
        if (![t commitObject:c kind:MGObjectKindCitation error:e]) return NO;
        NSMutableDictionary *ev = [t objectWithHandle:HandleOf(t, db, a[@"event"], MGObjectKindEvent) kind:MGObjectKindEvent];
        [ev[@"citation_list"] addObject:c[@"handle"]];
        return [t commitObject:ev kind:MGObjectKindEvent error:e];
    }
    if ([op isEqualToString:@"rename"]) {
        NSMutableDictionary *p = [t objectWithHandle:HandleOf(t, db, a[@"person"], MGObjectKindPerson) kind:MGObjectKindPerson];
        p[@"primary_name"][@"first_name"] = a[@"first"];
        return [t commitObject:p kind:MGObjectKindPerson error:e];
    }
    if ([op isEqualToString:@"delete_person"]) return [t deletePersonWithHandle:HandleOf(t, db, a[@"person"], MGObjectKindPerson) error:e];
    if ([op isEqualToString:@"delete_event"]) return [t removeObjectWithHandle:HandleOf(t, db, a[@"event"], MGObjectKindEvent) kind:MGObjectKindEvent error:e];
    if ([op isEqualToString:@"delete_citation"]) return [t removeObjectWithHandle:HandleOf(t, db, a[@"citation"], MGObjectKindCitation) kind:MGObjectKindCitation error:e];
    if ([op isEqualToString:@"set_default"]) return [t setDefaultPersonHandle:HandleOf(t, db, a[@"person"], MGObjectKindPerson) error:e];
    *e = [NSError errorWithDomain:@"bench" code:1 userInfo:@{NSLocalizedDescriptionKey: op}];
    return NO;
}

#pragma mark Comparaison

static NSArray *Rows(NSString *dbPath, NSString *sql)
{
    sqlite3 *h = NULL;
    sqlite3_open_v2(dbPath.fileSystemRepresentation, &h, SQLITE_OPEN_READONLY, NULL);
    sqlite3_stmt *st;
    NSMutableArray *rows = [NSMutableArray array];
    if (sqlite3_prepare_v2(h, sql.UTF8String, -1, &st, NULL) == SQLITE_OK) {
        while (sqlite3_step(st) == SQLITE_ROW) {
            NSMutableArray *row = [NSMutableArray array];
            for (int i = 0; i < sqlite3_column_count(st); i++) {
                switch (sqlite3_column_type(st, i)) {
                    case SQLITE_INTEGER: [row addObject:@(sqlite3_column_int64(st, i))]; break;
                    case SQLITE_NULL: [row addObject:[NSNull null]]; break;
                    case SQLITE_BLOB: [row addObject:[NSData dataWithBytes:sqlite3_column_blob(st, i) length:(NSUInteger)sqlite3_column_bytes(st, i)]]; break;
                    default: { const unsigned char *t = sqlite3_column_text(st, i); [row addObject:t ? @((const char *)t) : @""]; }
                }
            }
            [rows addObject:row];
        }
        sqlite3_finalize(st);
    }
    sqlite3_close(h);
    return rows;
}

/// handle → « Classe:identifiant » (étiquettes : leur nom).
static NSDictionary *HandleMap(NSString *dbPath)
{
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    for (MGObjectKind k = MGObjectKindPerson; k <= MGObjectKindTag; k++) {
        NSString *col = k == MGObjectKindTag ? @"name" : @"gramps_id";
        for (NSArray *r in Rows(dbPath, [NSString stringWithFormat:@"SELECT handle, %@ FROM %@", col, MGTableNameForKind(k)]))
            map[r[0]] = [NSString stringWithFormat:@"%@:%@", MGClassNameForKind(k), r[1]];
    }
    return map;
}

static id Normalize(id v, NSDictionary *map)
{
    if ([v isKindOfClass:[NSString class]]) return map[v] ?: v;
    if ([v isKindOfClass:[NSArray class]]) {
        NSMutableArray *a = [NSMutableArray array];
        for (id x in v) [a addObject:Normalize(x, map)];
        return a;
    }
    if ([v isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        for (NSString *k in v) if (![k isEqualToString:@"change"]) d[k] = Normalize(v[k], map);
        return d;
    }
    return v;
}

/// Contenu normalisé d'une base : objets par identifiant, références, statistiques, métadonnées.
static NSDictionary *Snapshot(NSString *dbPath)
{
    NSDictionary *map = HandleMap(dbPath);
    NSMutableDictionary *snap = [NSMutableDictionary dictionary];
    for (MGObjectKind k = MGObjectKindPerson; k <= MGObjectKindTag; k++) {
        NSMutableDictionary *objects = [NSMutableDictionary dictionary];
        for (NSArray *r in Rows(dbPath, [NSString stringWithFormat:@"SELECT * FROM %@", MGTableNameForKind(k)])) {
            NSMutableArray *cells = [NSMutableArray array];
            NSString *key = nil;
            for (id cell in r) {
                if ([cell isKindOfClass:[NSString class]] && [cell hasPrefix:@"{"]) {
                    NSDictionary *json = [MGGrampsJSON objectWithString:cell];
                    [cells addObject:Normalize(json, map)];
                } else {
                    [cells addObject:Normalize(cell, map)];
                }
                if (!key && [cell isKindOfClass:[NSString class]] && map[cell]) key = map[cell];
            }
            // La colonne change (horodatage) diffère : on retire les entiers > 10^9.
            NSMutableArray *kept = [NSMutableArray array];
            for (id c in cells) if (!([c isKindOfClass:[NSNumber class]] && [c longLongValue] > 1000000000)) [kept addObject:c];
            objects[key ?: [NSString stringWithFormat:@"?%lu", (unsigned long)objects.count]] = kept;
        }
        snap[MGTableNameForKind(k)] = objects;
    }
    NSMutableSet *refs = [NSMutableSet set];
    for (NSArray *r in Rows(dbPath, @"SELECT obj_handle, obj_class, ref_handle, ref_class FROM reference")) [refs addObject:Normalize(r, map)];
    snap[@"reference"] = refs;
    snap[@"gender_stats"] = [NSSet setWithArray:Rows(dbPath, @"SELECT * FROM gender_stats")];
    NSMutableDictionary *meta = [NSMutableDictionary dictionary];
    for (NSArray *r in Rows(dbPath, @"SELECT setting, json_data FROM metadata")) {
        NSDictionary *doc = [MGGrampsJSON objectWithString:r[1]];
        id value = Normalize(doc[@"value"], map);
        if ([doc[@"type"] isEqual:@"set"]) value = [NSSet setWithArray:value];
        meta[r[0]] = value ?: [NSNull null];
    }
    snap[@"metadata"] = meta;
    return snap;
}

- (void)testSameResultAsGramps
{
    NSURL *reference = [MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures/bench/gramps/sqlite.db"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:reference.path]) {
        XCTFail(@"Référence Gramps absente : lancer Fixtures/make-bench.sh");
        return;
    }
    NSURL *dir = [[NSFileManager defaultManager].temporaryDirectory URLByAppendingPathComponent:[NSUUID UUID].UUIDString isDirectory:YES];
    XCTAssertTrue([[NSFileManager defaultManager] copyItemAtURL:MGFixtureDatabaseURL(@"cases") toURL:dir error:NULL]);
    NSError *error = nil;
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:dir readOnly:NO error:&error];
    XCTAssertNotNil(db, @"%@", error);
    MGDatabaseWriter *writer = [[MGDatabaseWriter alloc] initWithDatabase:db config:[[MGGrampsConfig alloc] initWithString:@""]];
    NSData *data = [NSData dataWithContentsOfURL:[MGRepositoryRootURL() URLByAppendingPathComponent:@"Fixtures/bench/actions.json"]];
    NSArray *actions = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    XCTAssertGreaterThan(actions.count, 5u);
    for (NSDictionary *a in actions) {
        MGChangeSet *set = [writer performTransaction:a[@"op"] error:&error block:^BOOL(MGWriteTransaction *t, NSError **e) {
            return [self perform:a transaction:t db:db error:e];
        }];
        XCTAssertNotNil(set, @"%@ : %@", a[@"op"], error);
    }
    [db close];

    NSString *mine = [dir URLByAppendingPathComponent:@"sqlite.db"].path;
    NSDictionary *expected = Snapshot(reference.path), *actual = Snapshot(mine);
    // La comparaison porte bien sur le résultat des actions.
    XCTAssertEqual([expected[@"person"] count], 9u);                                   // 7 + 3 − 1
    XCTAssertNotNil(expected[@"person"][@"Person:I0009"]);
    XCTAssertNil(expected[@"person"][@"Person:I0004"]);
    XCTAssertTrue([expected[@"metadata"][@"event_names"] containsObject:@"Tirage au sort"]);
    XCTAssertEqualObjects(expected[@"metadata"][@"default-person-handle"], @"Person:I0003");
    XCTAssertGreaterThan([expected[@"reference"] count], 40u);
    for (NSString *table in expected) {
        if ([expected[table] isKindOfClass:[NSDictionary class]] && ![table isEqualToString:@"metadata"]) {
            NSDictionary *e = expected[table], *a = actual[table];
            XCTAssertEqualObjects([NSSet setWithArray:a.allKeys], [NSSet setWithArray:e.allKeys], @"objets de %@", table);
            for (NSString *key in e) XCTAssertEqualObjects(a[key], e[key], @"%@ %@", table, key);
        } else if ([table isEqualToString:@"metadata"]) {
            NSDictionary *e = expected[table], *a = actual[table];
            for (NSString *key in e) XCTAssertEqualObjects(a[key], e[key], @"metadata %@", key);
            XCTAssertEqualObjects([NSSet setWithArray:a.allKeys], [NSSet setWithArray:e.allKeys], @"clés de metadata");
        } else {
            XCTAssertEqualObjects(actual[table], expected[table], @"%@", table);
        }
    }

    NSString *out = NSProcessInfo.processInfo.environment[@"MCGEN_BENCH_OUT"];
    if (out.length) {
        [[NSFileManager defaultManager] removeItemAtPath:out error:NULL];
        [[NSFileManager defaultManager] copyItemAtURL:dir toURL:[NSURL fileURLWithPath:out] error:NULL];
    }
    [[NSFileManager defaultManager] removeItemAtURL:dir error:NULL];
}

@end
