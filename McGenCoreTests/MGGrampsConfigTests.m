//
//  MGGrampsConfigTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGGrampsConfig.h"

@interface MGGrampsConfigTests : XCTestCase
@end

@implementation MGGrampsConfigTests

- (void)testPythonLiterals
{
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"'I%04d'"], @"I%04d");
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"\"double\""], @"double");
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"'l\\'arbre'"], @"l'arbre");
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"'\\xe9t\\u00e9'"], @"été");
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"0"], @0);
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"-12"], @(-12));
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"16.95"], @16.95);
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"True"], @YES);
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"False"], @NO);
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"None"], [NSNull null]);
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"['#bbe68a', '#304918']"], (@[@"#bbe68a", @"#304918"]));
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"[2, 23.5, [1, 'a'], ()]"], (@[@2, @23.5, @[@1, @"a"], @[]]));
    XCTAssertEqualObjects([MGGrampsConfig parsePythonLiteral:@"[]"], @[]);
    XCTAssertNil([MGGrampsConfig parsePythonLiteral:@"'unterminated"]);
    XCTAssertNil([MGGrampsConfig parsePythonLiteral:@"[1, 2"]);
    XCTAssertNil([MGGrampsConfig parsePythonLiteral:@"garbage here"]);
}

- (void)testIniParsing
{
    NSString *ini = @";; Gramps key file\n"
                    @";; Automatically created at 2026/12/28 23:32:18\n"
                    @"\n"
                    @"[database]\n"
                    @";;autobackup=0\n"
                    @";;backup-path='/Users/someone'\n"
                    @"path='/Users/someone/grampsdb'\n"
                    @"\n"
                    @"[preferences]\n"
                    @";;iprefix='I%04d'\n"
                    @"fprefix='FAM%05d'\n"
                    @"name-format=2\n"
                    @"last-views=['dashboardview', 'personview', '']\n";
    MGGrampsConfig *config = [[MGGrampsConfig alloc] initWithString:ini];
    XCTAssertEqualObjects(config.databaseDirectoryURL.path, @"/Users/someone/grampsdb");
    XCTAssertTrue([config isUserSetConfigKey:@"database.path"]);
    XCTAssertFalse([config isUserSetConfigKey:@"database.backup-path"]);
    XCTAssertEqualObjects([config stringForConfigKey:@"database.backup-path"], @"/Users/someone");
    XCTAssertEqual([config integerForConfigKey:@"database.autobackup"], 0);
    XCTAssertEqualObjects(config.personIDPrefix, @"I%04d");
    XCTAssertEqualObjects([config stringForConfigKey:@"preferences.fprefix"], @"FAM%05d");
    XCTAssertEqual(config.nameFormat, 2);
    XCTAssertEqualObjects([config valueForConfigKey:@"preferences.last-views"], (@[@"dashboardview", @"personview", @""]));
    // Absente du fichier : valeur par défaut connue de McGen
    XCTAssertEqualObjects([config stringForConfigKey:@"preferences.nprefix"], @"N%04d");
    XCTAssertEqual(config.dateFormat, 0);
    XCTAssertNil([config valueForConfigKey:@"nosuch.key"]);
}

- (void)testEmptyConfigUsesDefaults
{
    MGGrampsConfig *config = [[MGGrampsConfig alloc] initWithString:@""];
    XCTAssertEqualObjects(config.personIDPrefix, @"I%04d");
    XCTAssertEqual(config.nameFormat, 1);
    XCTAssertTrue([config.databaseDirectoryURL.path hasSuffix:@"gramps/grampsdb"]);
}

- (void)testDefaultLocationReadsRealFileIfPresent
{
    NSURL *url = [MGGrampsConfig defaultConfigURL];
    if (!url) return;   // Gramps non installé sur cette machine
    MGGrampsConfig *config = [MGGrampsConfig defaultConfig];
    XCTAssertEqualObjects(config.URL, url);
    XCTAssertNotNil(config.databaseDirectoryURL);
}

@end
