//
//  MGActImageLoaderTests.m
//  McGenCoreTests
//

#import <XCTest/XCTest.h>
#import "MGTestSupport.h"
#import "MGActImageLoader.h"
#import "MGFactService.h"

@interface MGActImageLoaderTests : XCTestCase
@property (nonatomic, strong) MGGrampsDatabase *db;
@property (nonatomic, strong) MGActImageLoader *loader;
@end

@implementation MGActImageLoaderTests

- (void)setUp
{
    self.db = MGOpenFixture(self, @"cases");
    self.loader = [[MGActImageLoader alloc] initWithDatabase:self.db];
}

- (MGMedia *)mediaWithPath:(NSString *)path
{
    return [[MGMedia alloc] initWithJSON:@{@"_class": @"Media", @"handle": @"x", @"gramps_id": @"O9999",
                                           @"path": path, @"mime": @"image/jpeg", @"desc": @""}];
}

- (MGMedia *)fixtureMedia
{
    return (MGMedia *)[self.db objectWithGrampsID:@"O0001" kind:MGObjectKindMedia];
}

- (void)testAvailability
{
    XCTAssertEqual([self.loader availabilityOfMedia:self.fixtureMedia], MGMediaAvailable);
    XCTAssertEqual([self.loader availabilityOfMedia:[self mediaWithPath:@"actes/absent.jpg"]], MGMediaMissing);
    XCTAssertEqual([self.loader availabilityOfMedia:[self mediaWithPath:@""]], MGMediaMissing);
    XCTAssertEqual([self.loader availabilityOfMedia:[self mediaWithPath:@"actes"]], MGMediaMissing);   // répertoire
    XCTAssertEqual([self.loader availabilityOfMedia:[self mediaWithPath:@"https://example.org/a.jpg"]], MGMediaRemote);
    XCTAssertNil([self.loader URLForMedia:[self mediaWithPath:@""]]);
    // Média de la base dont le fichier manque (naissance d'Octave).
    MGMedia *absent = (MGMedia *)[self.db objectWithGrampsID:@"O0002" kind:MGObjectKindMedia];
    XCTAssertEqual([self.loader availabilityOfMedia:absent], MGMediaMissing);
    XCTAssertTrue([[self.loader URLForMedia:absent].path hasSuffix:@"Fixtures/actes/acte-absent.jpg"]);
}

- (void)testMissingImageStillListedAsAct
{
    // Une image introuvable reste l'image de l'acte (la fiche la signale comme introuvable).
    MGFactService *service = [[MGFactService alloc] initWithDatabase:self.db];
    NSString *octave = [[self.db objectWithGrampsID:@"I0003" kind:MGObjectKindPerson] handle];
    MGActSlot *birth = [service actsForPersonHandle:octave facts:nil].keyActs[0];
    XCTAssertEqualObjects(birth.fact.event.grampsID, @"E0005");
    XCTAssertEqualObjects(birth.image.media.grampsID, @"O0002");
    XCTAssertEqual([self.loader availabilityOfMedia:birth.image.media], MGMediaMissing);
}

- (void)testLoadAndCache
{
    CGImageRef full = [self.loader imageForMedia:self.fixtureMedia maxPixelSize:0];
    XCTAssertTrue(full != NULL);
    XCTAssertEqual(CGImageGetWidth(full), 100u);
    XCTAssertEqual(CGImageGetHeight(full), 61u);
    XCTAssertEqual([self.loader imageForMedia:self.fixtureMedia maxPixelSize:0], full);   // cache
    CGImageRef small = [self.loader imageForMedia:self.fixtureMedia maxPixelSize:50];
    XCTAssertEqual(MAX(CGImageGetWidth(small), CGImageGetHeight(small)), 50u);
    XCTAssertTrue([self.loader imageForMedia:[self mediaWithPath:@"actes/absent.jpg"] maxPixelSize:0] == NULL);
    // Une image distante non encore chargée n'est pas disponible (et pas d'accès réseau ici).
    XCTAssertTrue([self.loader imageForMedia:[self mediaWithPath:@"https://example.invalid/a.jpg"] maxPixelSize:0] == NULL);
}

- (void)testRegionCrop
{
    CGImageRef full = [self.loader imageForMedia:self.fixtureMedia maxPixelSize:0];
    CGImageRef crop = [MGActImageLoader copyImage:full croppedToRegion:CGRectMake(0.10, 0.20, 0.50, 0.60)];
    XCTAssertEqual(CGImageGetWidth(crop), 50u);
    XCTAssertEqual(CGImageGetHeight(crop), 37u);   // 0.2×61=12.2 … 0.8×61=48.8 → arrondi extérieur 12…49
    CGImageRelease(crop);
    CGImageRef whole = [MGActImageLoader copyImage:full croppedToRegion:CGRectMake(0, 0, 1, 1)];
    XCTAssertEqual(whole, full);
    CGImageRelease(whole);
    CGImageRef empty = [MGActImageLoader copyImage:full croppedToRegion:CGRectZero];
    XCTAssertEqual(CGImageGetWidth(empty), 100u);
    CGImageRelease(empty);

    // Référence de la citation du mariage : zone 10,20 → 60,80.
    MGCitation *citation = (MGCitation *)[self.db objectWithGrampsID:@"C0002" kind:MGObjectKindCitation];
    MGMediaRef *ref = citation.mediaRefs.firstObject;
    CGImageRef zone = [self.loader copyImageForMediaRef:ref media:self.fixtureMedia region:YES maxPixelSize:0];
    XCTAssertEqual(CGImageGetWidth(zone), 50u);
    CGImageRelease(zone);
    CGImageRef entire = [self.loader copyImageForMediaRef:ref media:self.fixtureMedia region:NO maxPixelSize:0];
    XCTAssertEqual(CGImageGetWidth(entire), 100u);
    CGImageRelease(entire);
}

@end
