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
#import "MGEditActions.h"
#import "MGFactActions.h"
#import "MGObjectActions.h"
#import "MGDateParser.h"

@interface MGCompatibilityBenchTests : XCTestCase
@end

@implementation MGCompatibilityBenchTests {
    NSMutableDictionary<NSString *, NSString *> *_named;   // « as » des actions : handles créés
}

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
    NSNumber *fact = [self performFactAction:a transaction:t db:db error:e];
    if (fact) return fact.boolValue;
    NSNumber *object = [self performObjectAction:a transaction:t db:db error:e];
    if (object) return object.boolValue;
    // Actions d'édition de McGen (MGEditActions), comparées à celles de Gramps.
    NSString *(^H)(NSString *, MGObjectKind) = ^NSString *(NSString *gid, MGObjectKind k) { return HandleOf(t, db, gid, k); };
    if ([op isEqualToString:@"add_person"])
        return [t createPersonWithGiven:a[@"first"] surname:a[@"surname"] gender:(MGGender)[a[@"gender"] integerValue] error:e] != nil;
    if ([op isEqualToString:@"add_family"])
        return [t createFamilyWithFather:H(a[@"father"], MGObjectKindPerson) mother:H(a[@"mother"], MGObjectKindPerson) children:@[] error:e] != nil;
    if ([op isEqualToString:@"add_child"])
        return [t addChild:H(a[@"child"], MGObjectKindPerson) toFamily:H(a[@"family"], MGObjectKindFamily) error:e];
    if ([op isEqualToString:@"add_parent"])
        return [t addParent:H(a[@"parent"], MGObjectKindPerson) asFather:[a[@"father"] boolValue] toChild:H(a[@"child"], MGObjectKindPerson) error:e];
    if ([op isEqualToString:@"set_relation"]) {
        NSString *child = H(a[@"child"], MGObjectKindPerson);
        NSString *family = [[[t objectWithHandle:child kind:MGObjectKindPerson][@"parent_family_list"] firstObject] copy];
        return [t setRelationOfChild:child inFamily:family toFather:[a[@"frel"] integerValue] toMother:[a[@"mrel"] integerValue] error:e];
    }
    if ([op isEqualToString:@"remove_child"])
        return [t removeChild:H(a[@"child"], MGObjectKindPerson) fromFamily:H(a[@"family"], MGObjectKindFamily) error:e];
    if ([op isEqualToString:@"add_sibling"])
        return [t addSibling:H(a[@"sibling"], MGObjectKindPerson) toPerson:H(a[@"person"], MGObjectKindPerson) error:e];
    if ([op isEqualToString:@"add_spouse"])
        return [t addSpouse:H(a[@"spouse"], MGObjectKindPerson) toPerson:H(a[@"person"], MGObjectKindPerson) error:e] != nil;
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

#pragma mark Faits et actes (L1.3)

/// Handle d'un objet : « $nom » (créé par une action précédente) ou identifiant Gramps.
- (NSString *)ref:(NSString *)value kind:(MGObjectKind)kind db:(MGGrampsDatabase *)db
{
    if (!value.length) return nil;
    if ([value hasPrefix:@"$"]) return _named[[value substringFromIndex:1]];
    return [[db objectWithGrampsID:value kind:kind] handle];
}

- (BOOL)name:(NSDictionary *)a handle:(NSString *)handle
{
    if (!handle) return NO;
    if (a[@"as"]) _named[a[@"as"]] = handle;
    return YES;
}

static NSDictionary *DateOf(NSDictionary *a)
{
    if (a[@"date_text"]) return [MGDateParser dateJSONFromString:a[@"date_text"]];
    return a[@"date"] ? DateJSON(a[@"date"]) : nil;
}

/// nil si l'action n'est pas une édition d'objet (L1.4).
- (NSNumber *)performObjectAction:(NSDictionary *)a transaction:(MGWriteTransaction *)t db:(MGGrampsDatabase *)db error:(NSError **)e
{
    NSString *op = a[@"op"];
    NSString *(^R)(NSString *, MGObjectKind) = ^NSString *(NSString *v, MGObjectKind k) { return [self ref:v kind:k db:db]; };
    NSDictionary *kinds = @{@"person": @(MGObjectKindPerson), @"place": @(MGObjectKindPlace), @"source": @(MGObjectKindSource),
                            @"family": @(MGObjectKindFamily), @"event": @(MGObjectKindEvent)};
    MGObjectKind kind = (MGObjectKind)[kinds[a[@"kind"] ?: @"person"] integerValue];
    NSInteger type = [a[@"type"] integerValue];
    if ([op isEqualToString:@"set_mediapath"]) return @([t setMediaPath:a[@"path"] error:e]);
    if ([op isEqualToString:@"set_researcher"]) return @([t setResearcher:a error:e]);
    if ([op isEqualToString:@"update_place"])
        return @([t updatePlace:R(a[@"place"], MGObjectKindPlace) name:a[@"name"] type:type
                     enclosedBy:([a[@"enclosed_by"] isKindOfClass:[NSString class]] ? R(a[@"enclosed_by"], MGObjectKindPlace) : nil)
                       latitude:a[@"lat"] longitude:a[@"long"] code:a[@"code"] error:e]);
    if ([op isEqualToString:@"update_source"])
        return @([t updateSource:R(a[@"source"], MGObjectKindSource) title:a[@"title"] author:a[@"author"]
                         pubInfo:a[@"pubinfo"] abbreviation:a[@"abbrev"] error:e]);
    if ([op isEqualToString:@"set_repo_refs"]) {
        NSMutableArray *refs = [NSMutableArray array];
        for (NSArray *pair in a[@"refs"]) [refs addObject:@[R(pair[0], MGObjectKindRepository) ?: @"", pair[1]]];
        return @([t setRepositoryRefs:refs ofSource:R(a[@"source"], MGObjectKindSource) error:e]);
    }
    if ([op isEqualToString:@"update_repository"])
        return @([t updateRepository:R(a[@"repository"], MGObjectKindRepository) name:a[@"name"] type:type error:e]);
    if ([op isEqualToString:@"update_media"]) {
        NSURL *file = [MGRepositoryRootURL() URLByAppendingPathComponent:[@"Fixtures/bench" stringByAppendingPathComponent:a[@"path"]]];
        return @([t updateMedia:R(a[@"media"], MGObjectKindMedia) path:a[@"path"] description:a[@"description"]
                           date:DateOf(a) fileURL:file error:e]);
    }
    if ([op isEqualToString:@"add_note"])
        return @([self name:a handle:[t addNoteWithText:a[@"text"] type:type toObject:R(a[@"object"], kind) kind:kind error:e]]);
    if ([op isEqualToString:@"update_note"])
        return @([t updateNote:R(a[@"note"], MGObjectKindNote) text:a[@"text"] type:type error:e]);
    if ([op isEqualToString:@"add_tag"])
        return @([self name:a handle:[t createTagWithName:a[@"name"] color:a[@"color"] error:e]]);
    if ([op isEqualToString:@"update_tag"])
        return @([t updateTag:R(a[@"tag"], MGObjectKindTag) name:a[@"name"] color:a[@"color"] error:e]);
    if ([op isEqualToString:@"set_tags"]) {
        NSMutableArray *tags = [NSMutableArray array];
        for (NSString *tag in a[@"tags"]) [tags addObject:R(tag, MGObjectKindTag) ?: @""];
        return @([t setTags:tags ofObject:R(a[@"object"], kind) kind:kind error:e]);
    }
    return nil;
}

/// nil si l'action n'est pas une saisie de fait.
- (NSNumber *)performFactAction:(NSDictionary *)a transaction:(MGWriteTransaction *)t db:(MGGrampsDatabase *)db error:(NSError **)e
{
    NSString *op = a[@"op"];
    NSString *(^R)(NSString *, MGObjectKind) = ^NSString *(NSString *v, MGObjectKind k) { return [self ref:v kind:k db:db]; };
    NSInteger type = [a[@"type"] integerValue], role = [a[@"role"] integerValue];
    if ([op isEqualToString:@"add_place"])
        return @([self name:a handle:[t createPlaceWithName:a[@"name"] type:type enclosedBy:R(a[@"enclosed_by"], MGObjectKindPlace) error:e]]);
    if ([op isEqualToString:@"add_event_full"] || [op isEqualToString:@"add_family_event"]) {
        NSString *ev = [t createEventOfType:type custom:a[@"custom"] date:DateOf(a) place:R(a[@"place"], MGObjectKindPlace)
                                description:a[@"description"] error:e];
        if (![self name:a handle:ev]) return @NO;
        if ([op isEqualToString:@"add_event_full"])
            return @([t addEvent:ev toPerson:R(a[@"person"], MGObjectKindPerson) role:MGEventRolePrimary customRole:nil error:e]);
        NSString *child = R(a[@"child_of"], MGObjectKindPerson);
        NSString *family = [[t objectWithHandle:child kind:MGObjectKindPerson][@"parent_family_list"] firstObject];
        return @([t addEvent:ev toFamily:family error:e]);
    }
    if ([op isEqualToString:@"add_participant"])
        return @([t addEvent:R(a[@"event"], MGObjectKindEvent) toPerson:R(a[@"person"], MGObjectKindPerson) role:role customRole:a[@"custom_role"] error:e]);
    if ([op isEqualToString:@"set_role"])
        return @([t setRole:role customRole:a[@"custom_role"] ofPerson:R(a[@"person"], MGObjectKindPerson) inEvent:R(a[@"event"], MGObjectKindEvent) error:e]);
    if ([op isEqualToString:@"remove_participant"])
        return @([t removePerson:R(a[@"person"], MGObjectKindPerson) fromEvent:R(a[@"event"], MGObjectKindEvent) error:e]);
    if ([op isEqualToString:@"update_event"])
        return @([t updateEvent:R(a[@"event"], MGObjectKindEvent) type:type custom:a[@"custom"] date:DateOf(a)
                          place:R(a[@"place"], MGObjectKindPlace) description:a[@"description"] error:e]);
    if ([op isEqualToString:@"add_repository"])
        return @([self name:a handle:[t createRepositoryWithName:a[@"name"] error:e]]);
    if ([op isEqualToString:@"add_source"])
        return @([self name:a handle:[t createSourceWithTitle:a[@"title"] author:a[@"author"] repository:R(a[@"repository"], MGObjectKindRepository)
                                                   callNumber:a[@"call_number"] error:e]]);
    if ([op isEqualToString:@"add_citation_full"])
        return @([self name:a handle:[t addCitationToEvent:R(a[@"event"], MGObjectKindEvent) source:R(a[@"source"], MGObjectKindSource)
                                                      page:a[@"page"] confidence:[a[@"confidence"] integerValue] error:e]]);
    if ([op isEqualToString:@"update_citation"])
        return @([t updateCitation:R(a[@"citation"], MGObjectKindCitation) source:nil page:a[@"page"] confidence:[a[@"confidence"] integerValue] error:e]);
    if ([op isEqualToString:@"set_transcription"])
        return @([self name:a handle:[t setTranscription:a[@"text"] note:R(a[@"note"], MGObjectKindNote) ofCitation:R(a[@"citation"], MGObjectKindCitation) error:e]]);
    if ([op isEqualToString:@"add_media"]) {
        NSURL *file = [MGRepositoryRootURL() URLByAppendingPathComponent:[@"Fixtures/bench" stringByAppendingPathComponent:a[@"file"]]];
        return @([self name:a handle:[t addMediaFile:file storedPath:a[@"file"] toCitation:R(a[@"citation"], MGObjectKindCitation)
                                                rect:a[@"rect"] error:e]]);
    }
    if ([op isEqualToString:@"set_rect"]) {
        id rect = a[@"rect"];
        return @([t setRect:[rect isKindOfClass:[NSArray class]] ? rect : nil ofMedia:R(a[@"media"], MGObjectKindMedia)
                 inCitation:R(a[@"citation"], MGObjectKindCitation) error:e]);
    }
    return nil;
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
    _named = [NSMutableDictionary dictionary];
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
    XCTAssertEqual([expected[@"person"] count], 11u);                                  // 7 + 5 − 1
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
