//
//  MGGrampsSchemaTests.m
//  McGenCoreTests
//
//  Les colonnes secondaires et les références calculées par McGen sont exactement celles que
//  Gramps a écrites dans ses propres bases (bases de test importées par Gramps).
//

#import <XCTest/XCTest.h>
#import <sqlite3.h>
#import "MGTestSupport.h"
#import "MGGrampsSchema.h"
#import "MGGrampsJSON.h"

@interface MGGrampsSchemaTests : XCTestCase
@end

@implementation MGGrampsSchemaTests

static id ColumnValue(sqlite3_stmt *st, int i)
{
    switch (sqlite3_column_type(st, i)) {
        case SQLITE_INTEGER: return @(sqlite3_column_int64(st, i));
        case SQLITE_FLOAT: return @(sqlite3_column_double(st, i));
        case SQLITE_NULL: return [NSNull null];
        default: return [NSString stringWithUTF8String:(const char *)sqlite3_column_text(st, i)] ?: @"";
    }
}

- (void)checkDatabase:(NSString *)name
{
    sqlite3 *db = NULL;
    NSString *path = [MGFixtureDatabaseURL(name).path stringByAppendingPathComponent:@"sqlite.db"];
    XCTAssertEqual(sqlite3_open_v2(path.fileSystemRepresentation, &db, SQLITE_OPEN_READONLY, NULL), SQLITE_OK);

    // Références écrites par Gramps : obj_handle → {(classe, handle)}.
    NSMutableDictionary<NSString *, NSMutableSet *> *grampsRefs = [NSMutableDictionary dictionary];
    sqlite3_stmt *st;
    sqlite3_prepare_v2(db, "SELECT obj_handle, ref_class, ref_handle FROM reference", -1, &st, NULL);
    while (sqlite3_step(st) == SQLITE_ROW) {
        NSString *obj = ColumnValue(st, 0);
        if (!grampsRefs[obj]) grampsRefs[obj] = [NSMutableSet set];
        [grampsRefs[obj] addObject:@[ColumnValue(st, 1), ColumnValue(st, 2)]];
    }
    sqlite3_finalize(st);

    NSUInteger objects = 0, refRows = 0;
    for (MGObjectKind kind = MGObjectKindPerson; kind <= MGObjectKindTag; kind++) {
        NSArray *columns = [MGGrampsSchema secondaryColumnsForKind:kind];
        NSString *sql = [NSString stringWithFormat:@"SELECT handle, json_data, %@ FROM %@", [columns componentsJoinedByString:@", "], [MGGrampsSchema tableForKind:kind]];
        XCTAssertEqual(sqlite3_prepare_v2(db, sql.UTF8String, -1, &st, NULL), SQLITE_OK, @"%s", sqlite3_errmsg(db));
        while (sqlite3_step(st) == SQLITE_ROW) {
            NSString *handle = ColumnValue(st, 0);
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:[ColumnValue(st, 1) dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            NSDictionary *values = [MGGrampsSchema secondaryValuesForKind:kind json:json];
            for (NSUInteger i = 0; i < columns.count; i++) {
                id expected = ColumnValue(st, (int)i + 2), actual = values[columns[i]];
                XCTAssertEqualObjects(actual, expected, @"%@ %@ . %@", name, handle, columns[i]);
            }
            // Réécriture octet pour octet identique à celle de Gramps.
            NSString *original = ColumnValue(st, 1);
            XCTAssertEqualObjects([MGGrampsJSON stringWithObject:json], original, @"%@ %@ : JSON", name, handle);
            NSSet *refs = [MGGrampsSchema referencesOfJSON:json];
            NSSet *expected = grampsRefs[handle] ?: [NSSet set];
            XCTAssertEqualObjects(refs, expected, @"%@ %@ %@", name, [MGGrampsSchema classNameForKind:kind], handle);
            objects++;
            refRows += refs.count;
        }
        sqlite3_finalize(st);
    }
    sqlite3_close(db);
    XCTAssertGreaterThan(objects, 10u);
    NSLog(@"%@ : %lu objets, %lu références vérifiés", name, (unsigned long)objects, (unsigned long)refRows);
}

- (void)testCasesMatchGramps { [self checkDatabase:@"cases"]; }
- (void)testDataMatchesGramps { [self checkDatabase:@"data"]; }
- (void)testExampleMatchesGramps { [self checkDatabase:@"example"]; }

- (void)testTemplates
{
    NSMutableDictionary *p = [MGGrampsJSON templateForClass:@"Person"];
    XCTAssertEqualObjects(p[@"_class"], @"Person");
    XCTAssertEqualObjects(p[@"birth_ref_index"], @(-1));
    XCTAssertEqualObjects([MGGrampsJSON stringWithObject:[MGGrampsJSON templateForClass:@"EventRoleType"]],
                          @"{\"_class\":\"EventRoleType\",\"value\":1,\"string\":\"\"}");
    XCTAssertEqual([MGGrampsJSON defaultValueForType:@"EventType"], 12);   // Gramps : naissance par défaut
    NSDictionary *surname = @{@"_class": @"Surname", @"surname": @"Lévêque \"le\" / x\n"};
    NSString *expected = @"{\"surname\":\"Lévêque \\\"le\\\" / x\\n\",\"_class\":\"Surname\"}";
    XCTAssertEqualObjects([MGGrampsJSON stringWithObject:surname], expected);
}

@end
