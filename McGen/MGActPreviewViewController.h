//
//  MGActPreviewViewController.h
//  McGen
//
//  Aperçu d'un acte au survol (specs détaillées §6.9) : en-tête (fait, source, cote), puis
//  la zone de l'image ajustée à 480 × 360 pt au plus, ou les 15 premières lignes de la
//  transcription. Fichier introuvable : chemin attendu affiché.
//

#import <Cocoa/Cocoa.h>
#import "MGActReference.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGActPreviewViewController : NSViewController

- (instancetype)initWithSession:(MGTreeSession *)session reference:(MGActReference *)reference;

@property (nonatomic, readonly) MGActReference *reference;

/// Les 15 premières lignes d'un texte (et « … » s'il y en a plus).
+ (NSString *)excerptOfText:(NSString *)text maxLines:(NSUInteger)maxLines;

@end

NS_ASSUME_NONNULL_END
