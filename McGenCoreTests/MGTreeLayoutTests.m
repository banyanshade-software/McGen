//
//  MGTreeLayoutTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGTreeLayout.h"

@interface MGTreeLayoutTests : XCTestCase
@end

@implementation MGTreeLayoutTests

/// Graphe à partir de familles : @[famille, père ou NSNull, mère ou NSNull, @[enfants]].
- (MGFamilyGraph *)graphWithFamilies:(NSArray<NSArray *> *)families
{
    NSMutableDictionary<NSString *, NSMutableArray *> *parentFams = [NSMutableDictionary dictionary], *fams = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *genders = [NSMutableDictionary dictionary];
    NSMutableOrderedSet *persons = [NSMutableOrderedSet orderedSet];
    NSMutableArray *links = [NSMutableArray array];
    for (NSArray *f in families) {
        NSString *fh = f[0];
        NSString *father = [f[1] isKindOfClass:[NSString class]] ? f[1] : nil;
        NSString *mother = [f[2] isKindOfClass:[NSString class]] ? f[2] : nil;
        for (NSString *p in @[father ?: @"", mother ?: @""]) {
            if (!p.length) continue;
            [persons addObject:p];
            if (!fams[p]) fams[p] = [NSMutableArray array];
            [fams[p] addObject:fh];
        }
        if (father) genders[father] = @(MGGenderMale);
        if (mother) genders[mother] = @(MGGenderFemale);
        for (NSString *c in f[3]) {
            [persons addObject:c];
            if (!parentFams[c]) parentFams[c] = [NSMutableArray array];
            [parentFams[c] addObject:fh];
        }
        [links addObject:[[MGFamilyLink alloc] initWithHandle:fh father:father mother:mother children:f[3]]];
    }
    NSMutableArray *summaries = [NSMutableArray array];
    for (NSString *p in persons) {
        [summaries addObject:[[MGPersonSummary alloc] initWithHandle:p grampsID:p givenName:p surname:@"X"
                                                              gender:(MGGender)genders[p].integerValue
                                                      parentFamilies:parentFams[p] ?: @[] families:fams[p] ?: @[]]];
    }
    return [[MGFamilyGraph alloc] initWithSummaries:summaries families:links];
}

/// Ascendance complète sur `depth` générations au-dessus de « R » (ancêtres nommés par chemin).
- (MGFamilyGraph *)fullPedigreeGraph:(NSInteger)depth
{
    NSMutableArray *families = [NSMutableArray array];
    NSMutableArray *level = [NSMutableArray arrayWithObject:@"R"];
    for (NSInteger g = 1; g <= depth; g++) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSString *child in level) {
            NSString *f = [child stringByAppendingString:@"f"], *m = [child stringByAppendingString:@"m"];
            [families addObject:@[[@"F" stringByAppendingString:child], f, m, @[child]]];
            [next addObjectsFromArray:@[f, m]];
        }
        level = next;
    }
    return [self graphWithFamilies:families];
}

static CGFloat MidX(MGTreeNode *n) { return CGRectGetMidX(n.frame); }

- (MGTreeLayout *)layoutFor:(MGFamilyGraph *)graph
{
    return [[MGTreeLayout alloc] initWithGraph:graph metrics:[MGTreeMetrics defaultMetrics]];
}

- (void)assertNoOverlap:(MGTreeLayoutResult *)r
{
    for (MGTreeNode *a in r.nodes) {
        for (MGTreeNode *b in r.nodes) {
            if (a == b) continue;
            XCTAssertFalse(CGRectIntersectsRect(CGRectInset(a.frame, 0.5, 0.5), CGRectInset(b.frame, 0.5, 0.5)),
                           @"%@ chevauche %@", a, b);
        }
    }
}

- (void)testParentsAndChildren
{
    MGFamilyGraph *g = [self graphWithFamilies:@[@[@"F1", @"A", @"B", @[@"C", @"C2"]], @[@"F2", @"C", @"W", @[@"K1", @"K2"]]]];
    MGTreeLayoutResult *r = [[self layoutFor:g] layoutForRoot:@"C" ancestors:1 descendants:1];
    MGTreeNode *root = [r nodeWithKey:@"R"];
    XCTAssertEqualObjects(root.handle, @"C");
    XCTAssertEqualWithAccuracy(MidX(root), 0, 0.01);
    XCTAssertEqualWithAccuracy(CGRectGetMidY(root.frame), 0, 0.01);
    MGTreeNode *father = [r nodeWithKey:@"AF"], *mother = [r nodeWithKey:@"AM"];
    XCTAssertEqualObjects(father.handle, @"A");
    XCTAssertEqualObjects(mother.handle, @"B");
    XCTAssertEqualWithAccuracy(MidX(father), -MidX(mother), 0.01);   // symétriques au-dessus
    XCTAssertLessThan(MidX(father), 0);
    XCTAssertLessThan(CGRectGetMaxY(father.frame), CGRectGetMinY(root.frame));
    XCTAssertEqualWithAccuracy(father.scale, [MGTreeMetrics defaultMetrics].ratio, 0.001);
    // Conjoint à droite, enfants au-dessous, centrés sous le couple.
    MGTreeNode *spouse = [r nodeWithKey:@"S0"];
    XCTAssertEqualObjects(spouse.handle, @"W");
    XCTAssertGreaterThan(MidX(spouse), 0);
    MGTreeNode *k1 = [r nodeWithKey:@"D0.0"], *k2 = [r nodeWithKey:@"D0.1"];
    XCTAssertEqualObjects(k1.handle, @"K1");
    XCTAssertLessThan(MidX(k1), MidX(k2));
    CGFloat anchor = (CGRectGetMaxX(root.frame) + CGRectGetMinX(spouse.frame)) / 2;
    XCTAssertEqualWithAccuracy((MidX(k1) + MidX(k2)) / 2, anchor, 0.01);
    XCTAssertGreaterThan(CGRectGetMinY(k1.frame), CGRectGetMaxY(root.frame));
    // Le frère n'est pas affiché ; pas de génération cachée.
    XCTAssertEqual([r nodesWithHandle:@"C2"].count, 0u);
    XCTAssertFalse(father.hasHiddenAncestors);
    XCTAssertGreaterThan(r.edges.count, 6u);
    [self assertNoOverlap:r];
}

- (void)testUnknownParent
{
    MGFamilyGraph *g = [self graphWithFamilies:@[@[@"F1", @"A", [NSNull null], @[@"C"]], @[@"F2", [NSNull null], @"M", @[@"A"]]]];
    MGTreeLayoutResult *r = [[self layoutFor:g] layoutForRoot:@"C" ancestors:2 descendants:0];
    MGTreeNode *father = [r nodeWithKey:@"AF"];
    XCTAssertEqualObjects(father.handle, @"A");
    XCTAssertEqualWithAccuracy(MidX(father), 0, 0.01);          // seul parent : à l'aplomb
    XCTAssertNil([r nodeWithKey:@"AM"]);
    MGTreeNode *grandmother = [r nodeWithKey:@"AFM"];
    XCTAssertEqualObjects(grandmother.handle, @"M");
    XCTAssertEqualWithAccuracy(MidX(grandmother), 0, 0.01);
    XCTAssertEqual(r.nodes.count, 3u);
}

- (void)testMultipleUnions
{
    MGFamilyGraph *g = [self graphWithFamilies:@[@[@"F1", @"P", @"S1", @[@"K1", @"K2"]],
                                                 @[@"F2", @"P", @"S2", @[@"K3"]],
                                                 @[@"F3", @"P", [NSNull null], @[@"K4"]]]];
    MGTreeLayoutResult *r = [[self layoutFor:g] layoutForRoot:@"P" ancestors:0 descendants:1];
    MGTreeNode *s1 = [r nodeWithKey:@"S0"], *s2 = [r nodeWithKey:@"S1"];
    XCTAssertGreaterThan(MidX(s1), 0);   // premier conjoint à droite
    XCTAssertLessThan(MidX(s2), 0);      // deuxième à gauche
    XCTAssertNil([r nodeWithKey:@"S2"]); // conjoint inconnu : pas de case
    MGTreeNode *k1 = [r nodeWithKey:@"D0.0"], *k3 = [r nodeWithKey:@"D1.0"], *k4 = [r nodeWithKey:@"D2.0"];
    // Enfants groupés par union, dans l'ordre des conjoints : S2 (gauche), sans conjoint (centre), S1 (droite).
    XCTAssertLessThan(MidX(k3), MidX(k4));
    XCTAssertLessThan(MidX(k4), MidX(k1));
    [self assertNoOverlap:r];
    // Un conjoint qui a d'autres unions est signalé.
    MGFamilyGraph *g2 = [self graphWithFamilies:@[@[@"F1", @"P", @"S", @[]], @[@"F2", @"Q", @"S", @[]]]];
    MGTreeNode *s = [[[self layoutFor:g2] layoutForRoot:@"P" ancestors:0 descendants:0] nodeWithKey:@"S0"];
    XCTAssertTrue(s.hasOtherUnions);
}

- (void)testScaleAndNoOverlapOnFullPedigree
{
    MGTreeMetrics *m = [MGTreeMetrics defaultMetrics];
    m.ratio = 0.75;
    m.minScale = 0.35;
    MGTreeLayout *layout = [[MGTreeLayout alloc] initWithGraph:[self fullPedigreeGraph:5] metrics:m];
    MGTreeLayoutResult *r = [layout layoutForRoot:@"R" ancestors:5 descendants:0];
    XCTAssertEqual(r.nodes.count, 63u);   // 1 + 2 + 4 + 8 + 16 + 32
    MGTreeNode *g2 = [r nodeWithKey:@"AFM"], *g5 = [r nodeWithKey:@"AFFFFF"];
    XCTAssertEqualWithAccuracy(g2.scale, 0.5625, 0.001);
    XCTAssertEqualWithAccuracy(g5.scale, 0.35, 0.001);           // s_min
    XCTAssertEqual(g5.generation, -5);
    [self assertNoOverlap:r];
    // Les pères à gauche des mères à chaque génération.
    XCTAssertLessThan(MidX([r nodeWithKey:@"AFF"]), MidX([r nodeWithKey:@"AFM"]));
    XCTAssertLessThan(MidX([r nodeWithKey:@"AFM"]), MidX([r nodeWithKey:@"AMF"]));
}

- (void)testHiddenGenerationsAreMarked
{
    MGTreeLayoutResult *r = [[self layoutFor:[self fullPedigreeGraph:3]] layoutForRoot:@"R" ancestors:1 descendants:0];
    XCTAssertTrue([r nodeWithKey:@"AF"].hasHiddenAncestors);
    XCTAssertFalse([r nodeWithKey:@"R"].hasHiddenAncestors);
    MGFamilyGraph *g = [self graphWithFamilies:@[@[@"F1", @"P", @"S", @[@"K"]], @[@"F2", @"K", @"W", @[@"GK"]]]];
    MGTreeLayoutResult *d = [[self layoutFor:g] layoutForRoot:@"P" ancestors:0 descendants:1];
    XCTAssertTrue([d nodeWithKey:@"D0.0"].hasHiddenDescendants);
    MGTreeLayoutResult *d0 = [[self layoutFor:g] layoutForRoot:@"P" ancestors:0 descendants:0];
    XCTAssertTrue([d0 nodeWithKey:@"R"].hasHiddenDescendants);
}

- (void)testPedigreeCollapse
{
    // Les parents de R sont cousins : le couple GF/GM apparaît deux fois.
    MGFamilyGraph *g = [self graphWithFamilies:@[@[@"F0", @"GF", @"GM", @[@"U1", @"U2"]],
                                                 @[@"F1", @"U1", @"X", @[@"Fa"]],
                                                 @[@"F2", @"Y", @"U2", @[@"Mo"]],
                                                 @[@"F3", @"Fa", @"Mo", @[@"R"]]]];
    MGTreeLayoutResult *r = [[self layoutFor:g] layoutForRoot:@"R" ancestors:3 descendants:0];
    NSArray *gf = [r nodesWithHandle:@"GF"];
    XCTAssertEqual(gf.count, 2u);
    XCTAssertNotEqualObjects([gf[0] key], [gf[1] key]);
    [self assertNoOverlap:r];
}

- (void)testAutomaticGenerationLimit
{
    MGTreeLayout *layout = [self layoutFor:[self fullPedigreeGraph:10]];
    MGTreeMetrics *m = layout.metrics;
    // Grande vue : plafond de générations.
    MGTreeLayoutResult *big = [layout layoutForRoot:@"R" fittingSize:CGSizeMake(100000, 100000)];
    XCTAssertEqual(big.ancestorGenerations, MIN(10, m.maxGenerations));   // toutes les générations connues
    XCTAssertEqual(big.descendantGenerations, 0);
    // Panneau ordinaire : cases assez larges, et une génération de plus ne le serait pas.
    CGSize pane = CGSizeMake(520, 640);
    MGTreeLayoutResult *r = [layout layoutForRoot:@"R" fittingSize:pane];
    XCTAssertTrue([layout isReadable:r]);
    XCTAssertGreaterThanOrEqual(r.ancestorGenerations, 5);
    MGTreeLayoutResult *more = [layout layoutForRoot:@"R" ancestors:r.ancestorGenerations + 1 descendants:0 fittingSize:pane];
    XCTAssertFalse([layout isReadable:more]);
    // Agrandir la vue montre plus de générations.
    MGTreeLayoutResult *wide = [layout layoutForRoot:@"R" fittingSize:CGSizeMake(1600, 1000)];
    XCTAssertGreaterThan(wide.ancestorGenerations, r.ancestorGenerations);
    // Vue minuscule : au moins les parents.
    XCTAssertEqual([layout layoutForRoot:@"R" fittingSize:CGSizeMake(40, 40)].ancestorGenerations, 1);
}

- (void)testFarAncestorsShrinkToFitWidth
{
    MGTreeLayout *layout = [self layoutFor:[self fullPedigreeGraph:6]];
    CGSize pane = CGSizeMake(600, 900);
    MGTreeLayoutResult *r = [layout layoutForRoot:@"R" ancestors:6 descendants:0 fittingSize:pane];
    // Chaque rangée tient dans la largeur : cases horizontales, de plus en plus petites.
    for (NSInteger g = 1; g <= 6; g++) {
        CGFloat minX = INFINITY, maxX = -INFINITY, width = 0, height = 0;
        for (MGTreeNode *n in r.nodes) {
            if (n.generation != -g) continue;
            minX = MIN(minX, CGRectGetMinX(n.frame));
            maxX = MAX(maxX, CGRectGetMaxX(n.frame));
            width = n.frame.size.width;
            height = n.frame.size.height;
        }
        XCTAssertLessThanOrEqual(maxX - minX, pane.width + 1, @"génération %ld", (long)g);
        XCTAssertGreaterThan(width, height * 0.99, @"génération %ld : case horizontale", (long)g);
    }
    XCTAssertFalse([r nodeWithKey:@"AF"].textHidden);                  // parents : texte
    XCTAssertTrue([r nodeWithKey:@"AFFFFFF"].textHidden);              // 64 cases : sans texte
    XCTAssertLessThan([r nodeWithKey:@"AFFFFFF"].frame.size.width, [r nodeWithKey:@"AFFFFF"].frame.size.width);
    [self assertNoOverlap:r];
    XCTAssertLessThan(MidX([r nodeWithKey:@"AFFFFFF"]), MidX([r nodeWithKey:@"AFFFFFM"]));
}

- (void)testManyDescendantGenerationsShrinkToFit
{
    // R : 6 enfants, chacun 5 enfants, chacun 3 enfants.
    NSMutableArray *families = [NSMutableArray array];
    NSMutableArray *kids = [NSMutableArray array];
    for (int i = 0; i < 6; i++) {
        NSString *c = [NSString stringWithFormat:@"C%d", i];
        [kids addObject:c];
        NSMutableArray *gk = [NSMutableArray array];
        for (int j = 0; j < 5; j++) {
            NSString *g = [NSString stringWithFormat:@"G%d.%d", i, j];
            [gk addObject:g];
            [families addObject:@[[@"FG" stringByAppendingString:g], g, [NSNull null],
                                  @[[g stringByAppendingString:@"a"], [g stringByAppendingString:@"b"], [g stringByAppendingString:@"c"]]]];
        }
        [families addObject:@[[@"FC" stringByAppendingString:c], c, [NSNull null], gk]];
    }
    [families addObject:@[@"F0", @"R", @"W", kids]];
    MGTreeLayout *layout = [self layoutFor:[self graphWithFamilies:families]];
    CGSize pane = CGSizeMake(600, 800);
    MGTreeLayoutResult *r = [layout layoutForRoot:@"R" fittingSize:pane];
    XCTAssertEqual(r.descendantGenerations, 3);
    XCTAssertTrue([layout isReadable:r]);
    for (NSInteger g = 1; g <= 3; g++) {
        CGFloat minX = INFINITY, maxX = -INFINITY;
        for (MGTreeNode *n in r.nodes) if (n.generation == g) { minX = MIN(minX, CGRectGetMinX(n.frame)); maxX = MAX(maxX, CGRectGetMaxX(n.frame)); }
        XCTAssertLessThanOrEqual((maxX - minX) * r.fitScale, pane.width + 1, @"génération %ld", (long)g);
    }
    XCTAssertTrue([r nodesWithHandle:@"G0.0a"].firstObject.textHidden || [r nodesWithHandle:@"G0.0a"].firstObject.labelOnly);
    [self assertNoOverlap:r];
}

- (void)testSpouseSideFollowsFatherMotherOrder
{
    MGFamilyGraph *g = [self graphWithFamilies:@[@[@"F1", @"H", @"W", @[@"K"]]]];
    MGTreeLayoutResult *husband = [[self layoutFor:g] layoutForRoot:@"H" ancestors:0 descendants:1];
    MGTreeLayoutResult *wife = [[self layoutFor:g] layoutForRoot:@"W" ancestors:0 descendants:1];
    XCTAssertGreaterThan(MidX([husband nodeWithKey:@"S0"]), 0);   // l'épouse à droite du mari
    XCTAssertLessThan(MidX([wife nodeWithKey:@"S0"]), 0);         // le mari à gauche de l'épouse
}

- (void)testDescendantsMarriedTogetherAreDrawnOnce
{
    // R → A → C et R → B → D ; C épouse D (cousins) : leur enfant E et son fils G ne sont
    // dessinés qu'une fois, avec une liaison en pointillé depuis le second parent.
    MGFamilyGraph *g = [self graphWithFamilies:@[@[@"F0", @"R", @"W", @[@"A", @"B"]], @[@"F1", @"A", @"X", @[@"C"]],
                                                 @[@"F2", @"Y", @"B", @[@"D"]], @[@"F3", @"C", @"D", @[@"E"]], @[@"F4", @"E", @"Z", @[@"G"]]]];
    MGTreeLayoutResult *r = [[self layoutFor:g] layoutForRoot:@"R" ancestors:0 descendants:4];
    XCTAssertEqual([r nodesWithHandle:@"E"].count, 1u);
    XCTAssertEqual([r nodesWithHandle:@"G"].count, 1u);
    XCTAssertEqual([r nodesWithHandle:@"C"].count, 1u);
    XCTAssertEqual([r nodesWithHandle:@"D"].count, 1u);
    NSUInteger shared = 0;
    for (MGTreeEdge *e in r.edges) if (e.isShared) shared++;
    XCTAssertEqual(shared, 1u);
    MGTreeNode *c = [r nodesWithHandle:@"C"].firstObject, *d = [r nodesWithHandle:@"D"].firstObject;
    XCTAssertFalse(c.hasHiddenDescendants);
    XCTAssertFalse(d.hasHiddenDescendants);
    // Pas de chevauchement.
    for (MGTreeNode *a in r.nodes) for (MGTreeNode *b in r.nodes) {
        if (a != b) XCTAssertFalse(CGRectIntersectsRect(CGRectInset(a.frame, 0.5, 0.5), b.frame), @"%@ / %@", a.key, b.key);
    }
}

- (void)testLargeFamilyWraps
{
    NSMutableArray *kids = [NSMutableArray array];
    for (int i = 0; i < 10; i++) [kids addObject:[NSString stringWithFormat:@"K%d", i]];
    MGFamilyGraph *g = [self graphWithFamilies:@[@[@"F1", @"P", @"W", kids]]];
    MGTreeLayout *layout = [self layoutFor:g];
    MGTreeLayoutResult *r = [layout layoutForRoot:@"P" fittingSize:CGSizeMake(500, 800)];
    XCTAssertEqual(r.descendantGenerations, 1);
    NSMutableSet *rows = [NSMutableSet set];
    for (MGTreeNode *n in r.nodes) if (n.role == MGTreeNodeDescendant) [rows addObject:@(round(CGRectGetMinY(n.frame)))];
    XCTAssertGreaterThan(rows.count, 1u);                    // plusieurs lignes
    XCTAssertLessThanOrEqual(r.bounds.size.width, 500 + 1);  // tient en largeur sans réduction
    XCTAssertEqualWithAccuracy(r.fitScale, 1, 0.001);
    [self assertNoOverlap:r];
    // Les enfants restent dans l'ordre, ligne par ligne.
    MGTreeNode *k0 = [r nodeWithKey:@"D0.0"], *k1 = [r nodeWithKey:@"D0.1"];
    XCTAssertLessThan(CGRectGetMidX(k0.frame), CGRectGetMidX(k1.frame));
    // Sans contrainte de largeur : une seule rangée.
    MGTreeLayoutResult *flat = [layout layoutForRoot:@"P" ancestors:0 descendants:1];
    NSMutableSet *flatRows = [NSMutableSet set];
    for (MGTreeNode *n in flat.nodes) if (n.role == MGTreeNodeDescendant) [flatRows addObject:@(round(CGRectGetMinY(n.frame)))];
    XCTAssertEqual(flatRows.count, 1u);
}

- (void)testFixtureMultipleUnions
{
    MGGrampsDatabase *db = MGOpenFixture(self, @"cases");
    MGFamilyGraph *graph = [[MGFamilyGraph alloc] initWithSummaries:[db personSummaries] families:[db familyLinks]];
    NSString *(^h)(NSString *) = ^NSString *(NSString *gid) { return [[db objectWithGrampsID:gid kind:MGObjectKindPerson] handle]; };
    // Zéphirine : mariée à Anatole (fils Octave) puis à Basile (fille adoptive Clémence).
    MGTreeLayoutResult *r = [[self layoutFor:graph] layoutForRoot:h(@"I0002") fittingSize:CGSizeMake(800, 600)];
    XCTAssertEqualObjects([r nodeWithKey:@"S0"].handle, h(@"I0001"));
    XCTAssertEqualObjects([r nodeWithKey:@"S1"].handle, h(@"I0006"));
    MGTreeNode *octave = [r nodesWithHandle:h(@"I0003")].firstObject, *clemence = [r nodesWithHandle:h(@"I0007")].firstObject;
    XCTAssertNotNil(octave);
    XCTAssertNotNil(clemence);
    // Zéphirine est une femme : premier mari à sa gauche (ordre père / mère), le second à droite.
    XCTAssertLessThan(MidX([r nodeWithKey:@"S0"]), 0);
    XCTAssertGreaterThan(MidX([r nodeWithKey:@"S1"]), 0);
    XCTAssertGreaterThan(MidX(clemence), MidX(octave));   // union de droite (Basile)
    [self assertNoOverlap:r];
    // Octave : ses parents ; sa mère a une autre union.
    MGTreeLayoutResult *o = [[self layoutFor:graph] layoutForRoot:h(@"I0003") fittingSize:CGSizeMake(800, 600)];
    XCTAssertEqualObjects([o nodeWithKey:@"AF"].handle, h(@"I0001"));
    XCTAssertEqualObjects([o nodeWithKey:@"AM"].handle, h(@"I0002"));
    XCTAssertTrue([o nodeWithKey:@"AM"].hasOtherUnions);
}

- (void)testExampleBaseRobustness
{
    // Toutes les personnes de la base d'exemple : pas de plantage ni de chevauchement.
    MGGrampsDatabase *db = MGOpenFixture(self, @"example");
    NSArray *summaries = [db personSummaries];
    MGFamilyGraph *graph = [[MGFamilyGraph alloc] initWithSummaries:summaries families:[db familyLinks]];
    MGTreeLayout *layout = [self layoutFor:graph];
    NSUInteger i = 0;
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    for (MGPersonSummary *s in summaries) {
        if (i++ % 7) continue;   // un échantillon (≈ 300 personnes)
        MGTreeLayoutResult *r = [layout layoutForRoot:s.handle fittingSize:CGSizeMake(600, 700)];
        XCTAssertGreaterThan(r.nodes.count, 0u);
        [self assertNoOverlap:r];
    }
    double perLayout = (CFAbsoluteTimeGetCurrent() - t0) * 1000 / (summaries.count / 7.0);
    XCTAssertLessThan(perLayout, 50, @"%.1f ms par disposition", perLayout);
}

@end
