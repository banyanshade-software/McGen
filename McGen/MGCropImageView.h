//
//  MGCropImageView.h
//  McGen
//
//  Image de l'acte dans la saisie d'un fait (L1.3) : on y dépose un fichier (glisser-déposer),
//  et on trace à la souris la zone à garder (recadrage, comme la zone d'une référence de média
//  dans Gramps). Double-clic : image entière.
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGCropImageView : NSView

/// Fichier de l'image (nil : aucune image).
@property (nonatomic, copy, nullable) NSURL *fileURL;
@property (nonatomic, strong, nullable) NSImage *image;
/// Zone gardée, normalisée (0…1, origine en haut à gauche) ; CGRectNull : image entière.
@property (nonatomic) CGRect region;
/// Appelé quand l'utilisateur dépose un fichier ou change la zone.
@property (nonatomic, copy, nullable) void (^changed)(void);
/// Texte affiché sans image.
@property (nonatomic, copy) NSString *placeholder;

/// Charge un fichier (image ou PDF) ; NO si ce n'est pas une image lisible.
- (BOOL)loadFileURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
