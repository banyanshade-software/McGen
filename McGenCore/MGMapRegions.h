//
//  MGMapRegions.h
//  McGenCore
//
//  Zone de la petite carte (specs détaillées §6.9) : une zone à peu près fixe, propre à
//  chaque base. À l'ouverture, les lieux des événements sont regroupés en régions (grille
//  de 2°, cases voisines assez peuplées) ; chaque région a un cadre robuste (5 % des points
//  extrêmes écartés de chaque côté). Les zones possibles sont, de la plus petite à la plus
//  grande : chaque région, puis les unions de régions. Pour une personne, on garde la zone
//  actuelle si elle contient tous ses lieux, sinon on prend la plus petite qui les contient
//  tous (100 %) ; à défaut (lieu isolé), sa région principale élargie juste assez.
//  Ajout ou modification d'un lieu ou d'un événement (V1) : appeler -rebuild.
//

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

NS_ASSUME_NONNULL_BEGIN

@class MGGrampsDatabase, MGPlaceLocator;

/// Cadre géographique (degrés).
typedef struct {
    double minLatitude, maxLatitude, minLongitude, maxLongitude;
} MGGeoBox;

extern const MGGeoBox MGGeoBoxWorld;
BOOL MGGeoBoxContains(MGGeoBox box, CLLocationCoordinate2D c);
BOOL MGGeoBoxEqual(MGGeoBox a, MGGeoBox b);

@interface MGMapRegions : NSObject

/// Calcul à partir de points pondérés (tests) : NSValue de CLLocationCoordinate2D, poids 1 chacun.
- (instancetype)initWithCoordinates:(NSArray<NSValue *> *)coordinates NS_DESIGNATED_INITIALIZER;
/// Calcul à partir des lieux de tous les événements de la base.
- (instancetype)initWithDatabase:(MGGrampsDatabase *)database locator:(MGPlaceLocator *)locator;
- (instancetype)init NS_UNAVAILABLE;

/// Recalcule les régions (après ajout ou modification de lieux ou d'événements).
- (void)rebuild;

/// Régions trouvées (cadres non élargis), de la plus peuplée à la moins peuplée.
@property (nonatomic, readonly) NSUInteger regionCount;
- (MGGeoBox)boxOfRegion:(NSUInteger)index;

/// Zones possibles, de la plus petite à la plus grande, avec marge et proportions `aspect`
/// (largeur / hauteur de la carte).
- (NSArray<NSValue *> *)candidateBoxesWithAspect:(CGFloat)aspect;

/// Zone pour ces lieux : `current` si elle les contient tous (et n'est pas vide), sinon la plus
/// petite zone possible qui les contient tous, sinon la région qui en contient le plus élargie
/// pour les contenir tous. Sans lieu : `current`, à défaut la première zone.
- (MGGeoBox)boxForCoordinates:(NSArray<NSValue *> *)coordinates current:(MGGeoBox)current aspect:(CGFloat)aspect;

@end

NS_ASSUME_NONNULL_END
