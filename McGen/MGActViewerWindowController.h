//
//  MGActViewerWindowController.h
//  McGen
//
//  Visionneuse d'actes (specs détaillées §6.9) : image en pleine résolution avec zoom et
//  défilement, bascule zone recadrée / image entière (la zone y est alors encadrée),
//  navigation entre les images d'un même acte, transcription complète en vis-à-vis.
//

#import <Cocoa/Cocoa.h>
#import "MGActReference.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGActViewerWindowController : NSWindowController <NSWindowDelegate>

- (instancetype)initWithSession:(MGTreeSession *)session;

/// Affiche l'acte : l'image visée (ou la première image du fait), et toutes ses transcriptions.
- (void)showReference:(MGActReference *)reference;

/// Pour les tests : image affichée, mode zone, texte de la transcription.
@property (nonatomic, readonly) NSInteger imageIndex;
@property (nonatomic, readonly) NSInteger imageCount;
@property (nonatomic, readonly) BOOL showsRegion;
@property (nonatomic, readonly) NSString *transcriptionText;

- (IBAction)showNextImage:(nullable id)sender;
- (IBAction)showPreviousImage:(nullable id)sender;
- (IBAction)zoomIn:(nullable id)sender;
- (IBAction)zoomOut:(nullable id)sender;
- (IBAction)zoomToFit:(nullable id)sender;
- (IBAction)toggleRegion:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END
