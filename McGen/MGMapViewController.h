//
//  MGMapViewController.h
//  McGen
//
//  Vue Carte du panneau de gauche (specs détaillées §6.8, L1.6) : lieux des événements sur une
//  carte MapKit, regroupés ; filtre de personnes (toute la base, personne active, ancêtres,
//  descendants, étiquette) et de catégories d'événements ; un clic sur un lieu ouvre la liste de
//  ses événements, dont les personnes sont cliquables.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MGMapScope) {
    MGMapScopeAll = 0,
    MGMapScopePerson = 1,                 ///< personne active seulement
    MGMapScopeAncestors = 2,
    MGMapScopeDescendants = 3,
    MGMapScopeAncestorsAndDescendants = 4,
    MGMapScopeTag = 5,
};

@interface MGMapViewController : NSViewController

- (instancetype)initWithSession:(MGTreeSession *)session;

@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);

/// Personne active (filtres relatifs à la personne).
- (void)showPerson:(nullable NSString *)handle;

@property (nonatomic) MGMapScope scope;
@property (nonatomic, copy, nullable) NSString *tagHandle;   ///< pour MGMapScopeTag
@property (nonatomic) MGMapCategory categories;

/// Lieux affichés (après filtre).
@property (nonatomic, readonly) NSArray<MGMapPlace *> *places;
/// Texte de la ligne d'état (« 12 lieux, 40 événements… »).
@property (nonatomic, readonly) NSString *statusText;

/// Zoom (facteur appliqué à l'étendue : < 1 rapproche) ; cadrage sur les lieux affichés.
- (void)zoomBy:(double)factor;
- (void)fitToPlaces;

/// Couleur des repères d'une catégorie.
+ (NSColor *)colorForCategory:(MGMapCategory)category;

/// Liste des événements d'un ou plusieurs lieux (contenu du popover), liens « mcgen-person:handle ».
- (NSAttributedString *)eventListForPlaces:(NSArray<MGMapPlace *> *)places;

@end

NS_ASSUME_NONNULL_END
