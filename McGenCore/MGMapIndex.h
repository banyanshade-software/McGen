//
//  MGMapIndex.h
//  McGenCore
//
//  Données de la vue Carte (L1.6) : les événements placés de la base, rattachés à leurs
//  personnes (rôle principal ; parents pour un événement familial), regroupés par lieu localisé,
//  et filtrés par personnes (ancêtres, descendants, étiquette) et par catégorie d'événement.
//

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>
#import "MGGrampsDatabase.h"
#import "MGPlaceLocator.h"
#import "MGFamilyGraph.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, MGMapCategory) {
    MGMapCategoryBirth = 1 << 0,       ///< naissance, baptêmes
    MGMapCategoryMarriage = 1 << 1,    ///< événements familiaux (mariage, contrat, divorce…)
    MGMapCategoryDeath = 1 << 2,       ///< décès, inhumation, crémation
    MGMapCategoryResidence = 1 << 3,   ///< résidence, recensement
    MGMapCategoryOther = 1 << 4,
    MGMapCategoryAll = 0x1f,
};

/// Un événement placé.
@interface MGMapEvent : NSObject
@property (nonatomic, readonly) NSString *eventHandle;
@property (nonatomic, readonly) NSString *placeHandle;
@property (nonatomic, readonly) NSInteger type;                 ///< EventType de Gramps
@property (nonatomic, readonly) NSString *customType;           ///< type personnalisé (sinon vide)
@property (nonatomic, readonly) MGMapCategory category;
@property (nonatomic, readonly, nullable) MGDate *date;
@property (nonatomic, readonly) int64_t sortValue;              ///< 0 si non daté
/// Personnes concernées : rôle principal, ou père et mère pour un événement familial.
@property (nonatomic, readonly) NSArray<NSString *> *personHandles;
@property (nonatomic, readonly, nullable) NSString *familyHandle;
@end

/// Un lieu localisé et ses événements (triés par date).
@interface MGMapPlace : NSObject
@property (nonatomic, readonly) NSString *placeHandle;
@property (nonatomic, readonly) CLLocationCoordinate2D coordinate;
@property (nonatomic, readonly, getter=isApproximate) BOOL approximate;
@property (nonatomic, readonly) NSArray<MGMapEvent *> *events;
@property (nonatomic, readonly) NSUInteger personCount;
@end

@interface MGMapIndex : NSObject

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database locator:(MGPlaceLocator *)locator NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Catégorie d'un type d'événement de Gramps.
+ (MGMapCategory)categoryOfEventType:(NSInteger)type;

/// Lieux localisés de leurs événements. `persons` nil : toute la base (y compris les événements
/// sans personne) ; sinon seuls les événements d'au moins une de ces personnes.
- (NSArray<MGMapPlace *> *)placesForPersons:(nullable NSSet<NSString *> *)persons categories:(MGMapCategory)categories;

/// Nombre d'événements placés dont le lieu (et ses lieux englobants) n'a pas de coordonnées,
/// pour le dernier appel de placesForPersons:categories:.
@property (nonatomic, readonly) NSUInteger lastUnlocatedCount;

/// Événements placés lus (le premier appel lit la base).
@property (nonatomic, readonly) NSArray<MGMapEvent *> *allEvents;

/// La personne et ses ancêtres, ou ses descendants (toutes unions), dans le graphe.
+ (NSSet<NSString *> *)ancestorsOf:(NSString *)handle inGraph:(MGFamilyGraph *)graph;
+ (NSSet<NSString *> *)descendantsOf:(NSString *)handle inGraph:(MGFamilyGraph *)graph;

@end

NS_ASSUME_NONNULL_END
