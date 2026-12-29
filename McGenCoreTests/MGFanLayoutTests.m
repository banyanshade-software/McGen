//
//  MGFanLayoutTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGFanLayout.h"

@interface MGFanLayoutTests : XCTestCase
@end

@implementation MGFanLayoutTests

/// Ascendance complète sur `depth` générations au-dessus de « R ».
- (MGFamilyGraph *)pedigree:(NSInteger)depth missing:(NSSet<NSString *> *)missing
{
    NSMutableArray *summaries = [NSMutableArray array], *links = [NSMutableArray array];
    NSMutableDictionary *parentFams = [NSMutableDictionary dictionary], *fams = [NSMutableDictionary dictionary];
    NSMutableArray *level = [NSMutableArray arrayWithObject:@"R"];
    NSMutableArray *all = [NSMutableArray arrayWithObject:@"R"];
    for (NSInteger g = 1; g <= depth; g++) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSString *c in level) {
            NSString *f = [c stringByAppendingString:@"F"], *m = [c stringByAppendingString:@"M"];
            BOOL hasF = ![missing containsObject:f], hasM = ![missing containsObject:m];
            if (!hasF && !hasM) continue;
            NSString *fh = [@"fam" stringByAppendingString:c];
            [links addObject:[[MGFamilyLink alloc] initWithHandle:fh father:hasF ? f : nil mother:hasM ? m : nil children:@[c]]];
            parentFams[c] = @[fh];
            if (hasF) { fams[f] = @[fh]; [next addObject:f]; [all addObject:f]; }
            if (hasM) { fams[m] = @[fh]; [next addObject:m]; [all addObject:m]; }
        }
        level = next;
    }
    for (NSString *p in all) {
        [summaries addObject:[[MGPersonSummary alloc] initWithHandle:p grampsID:p givenName:p surname:@"X" gender:MGGenderUnknown
                                                      parentFamilies:parentFams[p] ?: @[] families:fams[p] ?: @[]]];
    }
    return [[MGFamilyGraph alloc] initWithSummaries:summaries families:links];
}

- (MGFanLayout *)layout:(MGFamilyGraph *)g { return [[MGFanLayout alloc] initWithGraph:g metrics:[MGFanMetrics defaultMetrics]]; }

- (void)testSectorsAngles
{
    MGFanLayoutResult *r = [[self layout:[self pedigree:3 missing:[NSSet set]]] layoutForRoot:@"R" generations:3 radius:300];
    XCTAssertEqual(r.sectors.count, 14u);   // 2 + 4 + 8
    MGFanSector *f = [r sectorWithKey:@"F"], *m = [r sectorWithKey:@"M"];
    XCTAssertEqualObjects(f.handle, @"RF");
    XCTAssertEqualWithAccuracy(f.startAngle, -M_PI, 1e-9);    // père à gauche
    XCTAssertEqualWithAccuracy(f.endAngle, 0, 1e-9);
    XCTAssertEqualWithAccuracy(m.startAngle, 0, 1e-9);        // mère à droite
    XCTAssertEqualWithAccuracy(m.endAngle, M_PI, 1e-9);
    MGFanSector *ff = [r sectorWithKey:@"FF"], *fm = [r sectorWithKey:@"FM"];
    XCTAssertEqualWithAccuracy(ff.endAngle, -M_PI / 2, 1e-9);
    XCTAssertEqualWithAccuracy(fm.startAngle, -M_PI / 2, 1e-9);
    XCTAssertEqualWithAccuracy(fm.endAngle, 0, 1e-9);
    // Anneaux contigus, de plus en plus fins, dans le rayon donné.
    XCTAssertEqualWithAccuracy(f.innerRadius, r.rootRadius, 1e-9);
    XCTAssertEqualWithAccuracy(ff.innerRadius, f.outerRadius, 1e-9);
    XCTAssertLessThan(ff.outerRadius - ff.innerRadius, f.outerRadius - f.innerRadius);
    XCTAssertEqualWithAccuracy(r.outerRadius, 300, 1e-6);
    XCTAssertTrue([r sectorWithKey:@"FFF"].hasHiddenAncestors == NO);
}

- (void)testHitTesting
{
    MGFanLayoutResult *r = [[self layout:[self pedigree:2 missing:[NSSet set]]] layoutForRoot:@"R" generations:2 radius:200];
    CGFloat mid1 = ([r innerRadiusOfGeneration:1] + [r outerRadiusOfGeneration:1]) / 2;
    XCTAssertEqualObjects([r sectorAtPoint:CGPointMake(-mid1, 0)].key, @"F");            // à gauche
    XCTAssertEqualObjects([r sectorAtPoint:CGPointMake(mid1, 0)].key, @"M");             // à droite
    CGFloat mid2 = ([r innerRadiusOfGeneration:2] + [r outerRadiusOfGeneration:2]) / 2;
    XCTAssertEqualObjects([r sectorAtPoint:CGPointMake(-mid2 * 0.7, -mid2 * 0.7)].key, @"FM");   // en haut à gauche
    XCTAssertEqualObjects([r sectorAtPoint:CGPointMake(-mid2 * 0.7, mid2 * 0.7)].key, @"FF");    // en bas à gauche
    XCTAssertNil([r sectorAtPoint:CGPointZero]);
    XCTAssertNil([r sectorAtPoint:CGPointMake(500, 0)]);
}

- (void)testUnknownAncestorsLeaveGaps
{
    MGFanLayoutResult *r = [[self layout:[self pedigree:3 missing:[NSSet setWithObjects:@"RM", nil]]] layoutForRoot:@"R" generations:3 radius:300];
    XCTAssertNil([r sectorWithKey:@"M"]);
    XCTAssertNil([r sectorWithKey:@"MF"]);
    XCTAssertNotNil([r sectorWithKey:@"FMF"]);
    XCTAssertEqual(r.sectors.count, 7u);   // 1 + 2 + 4 du côté paternel
}

- (void)testGenerationLimit
{
    MGFanLayout *layout = [self layout:[self pedigree:12 missing:[NSSet set]]];
    MGFanLayoutResult *small = [layout layoutForRoot:@"R" fittingRadius:120];
    MGFanLayoutResult *large = [layout layoutForRoot:@"R" fittingRadius:600];
    XCTAssertGreaterThanOrEqual(small.generations, 4);
    XCTAssertGreaterThan(large.generations, small.generations);   // plus grand : plus de générations
    // La dernière génération reste visible ; une de plus ne le serait pas.
    CGFloat in = [large innerRadiusOfGeneration:large.generations], out = [large outerRadiusOfGeneration:large.generations];
    XCTAssertGreaterThanOrEqual(2 * M_PI / pow(2, large.generations) * (in + out) / 2, layout.metrics.minArc - 0.01);
    XCTAssertTrue([large sectorWithKey:[@"" stringByPaddingToLength:large.generations withString:@"F" startingAtIndex:0]].hasHiddenAncestors);
    // Ascendance courte : toutes les générations connues.
    MGFanLayout *shallow = [self layout:[self pedigree:3 missing:[NSSet set]]];
    XCTAssertEqual([shallow layoutForRoot:@"R" fittingRadius:600].generations, 3);
    XCTAssertEqual([shallow layoutForRoot:@"R" fittingRadius:5].generations, 1);   // au moins les parents
}

- (void)testExampleBase
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"example");
    NSArray *summaries = [db personSummaries];
    MGFamilyGraph *graph = [[MGFamilyGraph alloc] initWithSummaries:summaries families:[db familyLinks]];
    MGFanLayout *layout = [self layout:graph];
    NSString *sarah = [[db objectWithGrampsID:@"I0001" kind:MGObjectKindPerson] handle];
    MGFanLayoutResult *r = [layout layoutForRoot:sarah fittingRadius:300];
    XCTAssertGreaterThanOrEqual(r.generations, 7);
    // Secteurs d'une même génération sans recouvrement.
    for (MGFanSector *a in r.sectors) for (MGFanSector *b in r.sectors) {
        if (a == b || a.generation != b.generation) continue;
        XCTAssertTrue(a.endAngle <= b.startAngle + 1e-9 || b.endAngle <= a.startAngle + 1e-9, @"%@ / %@", a, b);
    }
}

@end
