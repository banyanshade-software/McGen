//
//  MGFanView.h
//  McGen
//
//  Roue des ancêtres (specs détaillées §6.6) : dessin Core Graphics de MGFanLayout. Couleurs
//  Gramps par sexe ; texte le long de l'anneau pour les générations proches, selon le rayon
//  ensuite, rien quand le secteur est trop petit (infobulle au survol). Clic : personne active,
//  fondu enchaîné vers la nouvelle roue.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"
#import "MGFanLayout.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGFanView : NSView

- (instancetype)initWithSession:(MGTreeSession *)session;

- (void)showPerson:(nullable NSString *)handle animated:(BOOL)animated;
@property (nonatomic, readonly, nullable) NSString *rootHandle;
@property (nonatomic, readonly, nullable) MGFanLayoutResult *currentLayout;

@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);
/// Recharge le graphe familial (après une modification de la base) et redessine.
- (void)reloadData;
/// Roue des descendants (sinon des ancêtres).
@property (nonatomic) BOOL showsDescendants;
@property (nonatomic, copy, nullable) NSString *_Nullable (^tooltipProvider)(NSString *handle);

@end

NS_ASSUME_NONNULL_END
