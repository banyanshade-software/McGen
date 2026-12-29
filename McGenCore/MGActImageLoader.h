//
//  MGActImageLoader.h
//  McGenCore
//
//  Images des actes (specs détaillées §3.4 et §6.9) : localisation du fichier (absolu, relatif
//  au `media-path`, URL distante), fichier introuvable signalé, chargement réduit et mis en
//  cache (les scans d'actes sont souvent très grands), recadrage sur la zone de la référence.
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "MGModel.h"

NS_ASSUME_NONNULL_BEGIN

@class MGGrampsDatabase;

typedef NS_ENUM(NSInteger, MGMediaAvailability) {
    MGMediaAvailable,   ///< fichier local présent
    MGMediaMissing,     ///< fichier local introuvable (ou chemin vide)
    MGMediaRemote,      ///< URL http(s), chargée à la demande
};

/// Taille maximale (pixels) des images réduites pour la fiche et les aperçus.
extern const CGFloat MGActImagePreviewPixelSize;

@interface MGActImageLoader : NSObject

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// URL résolue du média (fichier ou http), nil si le chemin est vide.
- (nullable NSURL *)URLForMedia:(MGMedia *)media;
- (MGMediaAvailability)availabilityOfMedia:(MGMedia *)media;

/// Image du média, réduite à `maxPixelSize` (0 : pleine résolution), orientation appliquée.
/// Synchrone pour un fichier local ; pour une URL distante, renvoie l'image si elle est déjà
/// chargée, sinon NULL (voir `loadRemoteMedia:completion:`). Le résultat est mis en cache.
- (nullable CGImageRef)imageForMedia:(MGMedia *)media maxPixelSize:(CGFloat)maxPixelSize CF_RETURNS_NOT_RETAINED;

/// Charge une image distante ; `completion` est appelé sur la file principale (succès ou non).
- (void)loadRemoteMedia:(MGMedia *)media completion:(void (^)(BOOL success))completion;

/// Zone `region` (normalisée, origine en haut à gauche) de l'image ; l'image entière si la zone
/// est vide ou la couvre. Résultat +1.
+ (nullable CGImageRef)copyImage:(CGImageRef)image croppedToRegion:(CGRect)region CF_RETURNS_RETAINED;

/// Image de la référence (zone recadrée ou image entière), réduite ; NULL si indisponible.
- (nullable CGImageRef)copyImageForMediaRef:(MGMediaRef *)ref media:(MGMedia *)media
                                     region:(BOOL)region maxPixelSize:(CGFloat)maxPixelSize CF_RETURNS_RETAINED;

- (void)purgeCache;

@end

NS_ASSUME_NONNULL_END
