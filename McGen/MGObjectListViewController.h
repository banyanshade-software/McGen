//
//  MGObjectListViewController.h
//  McGen
//
//  Panneau de gauche « Sources » : liste des sources, dépôts, lieux (en hiérarchie), médias,
//  notes et étiquettes, avec recherche (L1.4).
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MGObjectListKind) {
    MGObjectListSources = 0,
    MGObjectListRepositories,
    MGObjectListPlaces,
    MGObjectListMedia,
    MGObjectListNotes,
    MGObjectListTags,
};

FOUNDATION_EXPORT MGObjectKind MGObjectKindForListKind(MGObjectListKind kind);

@interface MGObjectListViewController : NSViewController

- (instancetype)initWithSession:(MGTreeSession *)session;

@property (nonatomic) MGObjectListKind listKind;
/// Objet choisi dans la liste (nil : aucun).
@property (nonatomic, copy, nullable) void (^objectChosen)(MGObjectListKind kind, NSString *_Nullable handle);
/// Bouton « + » : nouvel objet du type affiché.
@property (nonatomic, copy, nullable) void (^newObjectRequested)(MGObjectListKind kind);
@property (nonatomic, readonly, nullable) NSString *selectedHandle;

/// Recharge depuis la base (après une modification), en gardant la sélection.
- (void)reload;
/// Affiche le type et sélectionne l'objet.
- (void)selectHandle:(nullable NSString *)handle kind:(MGObjectListKind)kind;

/// Couleur d'une étiquette (« #rrggbb » ou « #rrrrggggbbbb »).
+ (nullable NSColor *)colorFromGramps:(nullable NSString *)value;
/// Libellé d'un objet pour les listes (titre, nom, début du texte…).
+ (NSString *)titleOfObject:(NSDictionary *)json kind:(MGObjectKind)kind session:(MGTreeSession *)session;

@end

NS_ASSUME_NONNULL_END
