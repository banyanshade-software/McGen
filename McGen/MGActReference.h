//
//  MGActReference.h
//  McGen
//
//  Désigne un acte affiché dans la fiche : le fait, et l'image ou la transcription visée
//  (aucune des deux : la source seule). Porté par l'attribut MGActAttributeName du texte de
//  la fiche, pour l'aperçu au survol et la visionneuse au clic.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

extern NSAttributedStringKey const MGActAttributeName;

@interface MGActReference : NSObject

+ (instancetype)referenceWithFact:(nullable MGFact *)fact image:(nullable MGFactImage *)image note:(nullable MGNote *)note;

@property (nonatomic, readonly, nullable) MGFact *fact;
@property (nonatomic, readonly, nullable) MGFactImage *image;
@property (nonatomic, readonly, nullable) MGNote *note;

/// En-tête de l'acte : titre du fait et date ; source et n° d'acte ; dépôt et cote.
- (NSArray<NSString *> *)headerLinesWithSession:(MGTreeSession *)session;

/// Source de l'image (sa citation) ou, à défaut, première source du fait.
- (nullable MGFactSource *)primarySource;

@end

NS_ASSUME_NONNULL_END
