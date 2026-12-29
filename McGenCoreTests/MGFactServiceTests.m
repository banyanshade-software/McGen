//
//  MGFactServiceTests.m
//  McGenCoreTests
//
//  Aplatissement des indirections sur la base de test « cases » (données fictives) :
//  famille Testard – Exemplar (F0001), remariage Exemplar – de La Brosse (F0002).
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGFactService.h"
#import "MGGrampsEnums.h"

@interface MGFactServiceTests : XCTestCase
@property (nonatomic) MGGrampsDatabase *db;
@property (nonatomic) MGFactService *service;
@end

@implementation MGFactServiceTests

- (void)setUp
{
    self.db = MGOpenFixture(self, @"cases");
    self.service = [[MGFactService alloc] initWithDatabase:self.db];
}

- (NSString *)handleOf:(NSString *)grampsID
{
    return [[self.db objectWithGrampsID:grampsID kind:MGObjectKindPerson] handle];
}

- (NSArray<NSString *> *)eventIDsOf:(NSArray<MGFact *> *)facts
{
    NSMutableArray *ids = [NSMutableArray array];
    for (MGFact *f in facts) [ids addObject:f.event.grampsID];
    return ids;
}

- (MGFact *)fact:(NSString *)eventID in:(NSArray<MGFact *> *)facts
{
    for (MGFact *f in facts) if ([f.event.grampsID isEqualToString:eventID]) return f;
    return nil;
}

- (void)testMarriageAppearsForBothSpouses
{
    NSArray *husband = [self.service factsForPersonHandle:[self handleOf:@"I0001"] includeContext:NO];
    NSArray *wife = [self.service factsForPersonHandle:[self handleOf:@"I0002"] includeContext:NO];
    MGFact *m1 = [self fact:@"E0004" in:husband], *m2 = [self fact:@"E0004" in:wife];
    XCTAssertNotNil(m1);
    XCTAssertNotNil(m2);
    XCTAssertEqual(m1.origin, MGFactOriginFamily);
    XCTAssertEqualObjects(m1.spouseHandle, [self handleOf:@"I0002"]);
    XCTAssertEqualObjects(m2.spouseHandle, [self handleOf:@"I0001"]);
    XCTAssertEqualObjects(m1.family.grampsID, @"F0001");
    // Second mariage, uniquement chez l'épouse.
    XCTAssertNotNil([self fact:@"E0018" in:wife]);
    XCTAssertNil([self fact:@"E0018" in:husband]);
}

- (void)testFactCarriesSourceRepositoryAndCallNumber
{
    NSArray *facts = [self.service factsForPersonHandle:[self handleOf:@"I0001"] includeContext:NO];
    MGFact *birth = [self fact:@"E0001" in:facts];
    XCTAssertEqual(birth.origin, MGFactOriginPersonal);
    XCTAssertTrue(birth.isPrimary);
    XCTAssertEqual(birth.sources.count, 1u);
    MGFactSource *s = birth.sources.firstObject;
    XCTAssertEqualObjects(s.page, @"Naissances 1907, acte n° 9");
    XCTAssertEqualObjects(s.source.title, @"Montfleury — État civil");
    XCTAssertEqualObjects(s.repository.name, @"Archives départementales de Haute-Vallée");
    XCTAssertEqualObjects(s.callNumber, @"3E100");
    XCTAssertEqual(s.confidence, 3);
    XCTAssertEqual(birth.transcriptions.count, 1u);
    XCTAssertTrue([birth.transcriptions.firstObject.text hasPrefix:@"L'an mil neuf cent sept"]);
    XCTAssertEqual(birth.images.count, 0u);
    // L'informant figure parmi les personnes liées, avec son rôle.
    XCTAssertEqual(birth.participants.count, 1u);
    XCTAssertEqualObjects(birth.participants.firstObject.personHandle, [self handleOf:@"I0004"]);
    XCTAssertEqual(birth.participants.firstObject.role.value, MGEventRoleInformant);
}

- (void)testMarriageImageTranscriptAndWitness
{
    NSArray *facts = [self.service factsForPersonHandle:[self handleOf:@"I0001"] includeContext:NO];
    MGFact *m = [self fact:@"E0004" in:facts];
    XCTAssertEqual(m.images.count, 1u);
    MGFactImage *img = m.images.firstObject;
    XCTAssertEqualObjects(img.media.path, @"actes/acte-mariage.png");
    XCTAssertEqualObjects(img.citation.grampsID, @"C0002");
    XCTAssertTrue(img.mediaRef.hasRegion);
    XCTAssertEqual(m.transcriptions.count, 1u);
    // Personnes liées : l'épouse (rôle familial) puis le témoin.
    XCTAssertEqual(m.participants.count, 2u);
    XCTAssertEqualObjects(m.participants[0].personHandle, [self handleOf:@"I0002"]);
    XCTAssertEqual(m.participants[0].role.value, MGEventRoleFamily);
    XCTAssertEqualObjects(m.participants[1].personHandle, [self handleOf:@"I0004"]);
    XCTAssertEqual(m.participants[1].role.value, MGEventRoleWitness);
}

- (void)testCitationOnEventAndRefIsNotDuplicated
{
    NSArray *facts = [self.service factsForPersonHandle:[self handleOf:@"I0002"] includeContext:NO];
    MGFact *m = [self fact:@"E0018" in:facts];
    XCTAssertEqual(m.sources.count, 1u);
    XCTAssertEqualObjects(m.sources.firstObject.citation.grampsID, @"C0003");
    XCTAssertEqualObjects(m.spouseHandle, [self handleOf:@"I0006"]);
}

- (void)testWitnessSeesEventsAsParticipant
{
    NSArray *facts = [self.service factsForPersonHandle:[self handleOf:@"I0004"] includeContext:NO];
    XCTAssertEqualObjects([self eventIDsOf:facts], (@[@"E0001", @"E0004"]));
    MGFact *m = [self fact:@"E0004" in:facts];
    XCTAssertEqual(m.origin, MGFactOriginParticipant);
    XCTAssertFalse(m.isPrimary);
    XCTAssertEqual(m.role.value, MGEventRoleWitness);
    NSMutableSet *related = [NSMutableSet set];
    for (MGFactParticipant *p in m.participants) [related addObject:p.personHandle];
    XCTAssertEqualObjects(related, ([NSSet setWithObjects:[self handleOf:@"I0001"], [self handleOf:@"I0002"], nil]));
}

- (void)testChronologicalOrderWithContext
{
    NSArray *facts = [self.service factsForPersonHandle:[self handleOf:@"I0001"] includeContext:YES];
    // Naissance 1907, conscription 1928, profession 1930–1960, mariage 20/09/1930,
    // naissance du fils 1932, décès 1975, décès du fils 1990.
    XCTAssertEqualObjects([self eventIDsOf:facts], (@[@"E0001", @"E0007", @"E0006", @"E0004", @"E0005", @"E0002", @"E0019"]));
    MGFact *sonBirth = [self fact:@"E0005" in:facts];
    XCTAssertEqual(sonBirth.origin, MGFactOriginContext);
    XCTAssertEqual(sonBirth.relative, MGRelativeChild);
    XCTAssertEqualObjects(sonBirth.relativeHandle, [self handleOf:@"I0003"]);
    XCTAssertFalse(sonBirth.isPrimary);

    // Contexte côté enfant : décès du père et de la mère (la mère n'a pas de décès).
    NSArray *child = [self.service factsForPersonHandle:[self handleOf:@"I0003"] includeContext:YES];
    MGFact *fatherDeath = [self fact:@"E0002" in:child];
    XCTAssertEqual(fatherDeath.relative, MGRelativeFather);
    XCTAssertNil([self fact:@"E0001" in:child], @"pas de naissance des parents");
}

- (void)testUndatedFactsLastInLogicalOrder
{
    XCTAssertLessThan([MGFactService logicalOrderOfEventType:MGEventTypeBirth], [MGFactService logicalOrderOfEventType:MGEventTypeBaptism]);
    XCTAssertLessThan([MGFactService logicalOrderOfEventType:MGEventTypeResidence], [MGFactService logicalOrderOfEventType:MGEventTypeDeath]);
    XCTAssertLessThan([MGFactService logicalOrderOfEventType:MGEventTypeDeath], [MGFactService logicalOrderOfEventType:MGEventTypeBurial]);
    // I0005 : la date en texte seul (recensement E0013) n'a pas de valeur de tri : elle finit la liste.
    NSArray *facts = [self.service factsForPersonHandle:[self handleOf:@"I0005"] includeContext:NO];
    // Seul le recensement (date en texte seul, sans valeur de tri) n'est pas daté : il finit la
    // liste. La date suédoise invalide, gardée en texte, a une valeur de tri : elle est rangée.
    XCTAssertEqualObjects([facts.lastObject event].grampsID, @"E0013");
    MGFact *previous = nil;
    for (MGFact *f in facts) {
        if (previous && previous.date.sortValue && f.date.sortValue) XCTAssertLessThanOrEqual(previous.date.sortValue, f.date.sortValue);
        if (previous && !previous.date.sortValue) XCTAssertEqual(f.date.sortValue, 0);
        previous = f;
    }
}

- (void)testFamilyInfo
{
    // Octave : parents Testard – Exemplar, demi-sœur Clémence (remariage de la mère).
    MGFamilyInfo *octave = [self.service familyInfoForPersonHandle:[self handleOf:@"I0003"]];
    XCTAssertEqual(octave.parentFamilies.count, 1u);
    XCTAssertEqualObjects(octave.parentFamilies[0].fatherHandle, [self handleOf:@"I0001"]);
    XCTAssertEqualObjects(octave.parentFamilies[0].motherHandle, [self handleOf:@"I0002"]);
    XCTAssertEqual(octave.parentFamilies[0].fatherRelation.value, MGChildRefBirth);
    XCTAssertEqual(octave.siblings.count, 1u);
    XCTAssertEqualObjects(octave.siblings[0].personHandle, [self handleOf:@"I0007"]);
    XCTAssertTrue(octave.siblings[0].isHalf);
    XCTAssertEqual(octave.unions.count, 0u);

    // Clémence : adoptée par son père.
    MGFamilyInfo *clemence = [self.service familyInfoForPersonHandle:[self handleOf:@"I0007"]];
    XCTAssertEqual(clemence.parentFamilies[0].fatherRelation.value, MGChildRefAdopted);
    XCTAssertEqual(clemence.parentFamilies[0].motherRelation.value, MGChildRefBirth);
    XCTAssertTrue(clemence.siblings[0].isHalf);

    // Zéphirine : deux unions, chacune avec son mariage et ses enfants.
    MGFamilyInfo *zephirine = [self.service familyInfoForPersonHandle:[self handleOf:@"I0002"]];
    XCTAssertEqual(zephirine.unions.count, 2u);
    XCTAssertEqualObjects(zephirine.unions[0].spouseHandle, [self handleOf:@"I0001"]);
    XCTAssertEqualObjects(zephirine.unions[0].marriage.event.grampsID, @"E0004");
    XCTAssertEqualObjects(zephirine.unions[0].childHandles, @[[self handleOf:@"I0003"]]);
    XCTAssertEqualObjects(zephirine.unions[1].spouseHandle, [self handleOf:@"I0006"]);
    XCTAssertEqualObjects(zephirine.unions[1].marriage.event.grampsID, @"E0018");
    XCTAssertEqual(zephirine.parentFamilies.count, 0u);
}

- (void)testEveryPersonOfExampleBase
{
    // Robustesse : aucun plantage, chaque fait a son événement, et le mariage de chaque
    // famille figure chez ses deux parents.
    MGGrampsDatabase *example = MGOpenFixture(self, @"example");
    MGFactService *service = [[MGFactService alloc] initWithDatabase:example];
    __block NSUInteger checked = 0;
    [example enumerateObjectsOfKind:MGObjectKindFamily usingBlock:^(MGFamily *family, BOOL *stop) {
        if (!family.fatherHandle || !family.motherHandle || !family.eventRefs.count) return;
        NSString *eventHandle = family.eventRefs.firstObject.ref;
        for (NSString *parent in @[family.fatherHandle, family.motherHandle]) {
            BOOL found = NO;
            for (MGFact *f in [service factsForPersonHandle:parent includeContext:YES]) {
                XCTAssertNotNil(f.event);
                if ([f.event.handle isEqualToString:eventHandle]) found = YES;
            }
            XCTAssertTrue(found, @"famille %@", family.grampsID);
            checked++;
        }
    }];
    XCTAssertGreaterThan(checked, 100u);
}

- (void)testKeyActsAndOtherImages
{
    MGPersonActs *acts = [self.service actsForPersonHandle:[self handleOf:@"I0001"] facts:nil];
    XCTAssertEqual(acts.keyActs.count, 3u);
    MGActSlot *birth = acts.keyActs[0], *marriage = acts.keyActs[1], *death = acts.keyActs[2];
    XCTAssertEqual(birth.kind, MGActKindBirth);
    XCTAssertEqualObjects(birth.fact.event.grampsID, @"E0001");
    XCTAssertNil(birth.image);
    XCTAssertEqualObjects(marriage.fact.event.grampsID, @"E0004");
    XCTAssertEqualObjects(marriage.image.media.grampsID, @"O0001");
    XCTAssertEqualObjects(marriage.image.citation.grampsID, @"C0002");
    XCTAssertEqualObjects(death.fact.event.grampsID, @"E0002");
    // La photo attachée à la personne (autre zone de la même image) vient en miniature.
    XCTAssertEqual(acts.otherActs.count, 1u);
    XCTAssertNil(acts.otherActs[0].fact);
    XCTAssertEqualObjects(acts.otherActs[0].image.media.grampsID, @"O0001");

    // Sans mariage ni décès : cases vides.
    MGPersonActs *clemence = [self.service actsForPersonHandle:[self handleOf:@"I0007"] facts:nil];
    XCTAssertNil(clemence.keyActs[1].fact);
    XCTAssertNil(clemence.keyActs[2].fact);
    XCTAssertEqualObjects(clemence.keyActs[0].fact.event.grampsID, @"E0020");
}

- (void)testOccupations
{
    NSArray<MGOccupation *> *occ = [self.service occupationsForPersonHandle:[self handleOf:@"I0001"] facts:nil];
    XCTAssertEqual(occ.count, 1u);
    XCTAssertEqualObjects(occ[0].title, @"Cultivateur");
    XCTAssertEqualObjects(occ[0].fact.event.grampsID, @"E0006");
    XCTAssertEqual([self.service occupationsForPersonHandle:[self handleOf:@"I0002"] facts:nil].count, 0u);
}

@end
