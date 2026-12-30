//
//  MGTreeView.h
//  McGen
//
//  Vue Arbre (specs détaillées §6.5) : cases dessinées en Core Animation à partir de
//  MGTreeLayout. Au changement de personne active, les cases communes glissent vers leur
//  nouvelle place (0,35 s), les autres apparaissent ou s'estompent. Survol : surbrillance et
//  infobulle ; clic : personne active ; zoom (pincement, ⌘+/⌘−/⌘0) et défilement manuels.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"
#import "MGTreeLayout.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGTreeView : NSView

- (instancetype)initWithSession:(MGTreeSession *)session;

/// Personne active ; recadre (avec animation si demandé).
- (void)showPerson:(nullable NSString *)handle animated:(BOOL)animated;
@property (nonatomic, readonly, nullable) NSString *rootHandle;

/// Clic sur une case.
@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);
/// Texte de l'infobulle d'une personne (dates et lieux complets).
@property (nonatomic, copy, nullable) NSString *_Nullable (^tooltipProvider)(NSString *handle);

/// Menu contextuel d'une personne (clic droit sur sa case).
@property (nonatomic, copy, nullable) NSMenu *_Nullable (^contextMenuProvider)(NSString *handle);

/// Recharge le graphe familial (après une modification de la base) et redessine.
- (void)reloadData;

/// Disposition affichée (tests).
@property (nonatomic, readonly, nullable) MGTreeLayoutResult *currentLayout;

- (IBAction)zoomIn:(nullable id)sender;
- (IBAction)zoomOut:(nullable id)sender;
- (IBAction)resetZoom:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END
