//
//  MGMainWindowController.h
//  McGen
//
//  Fenêtre principale d'une base (specs détaillées § 6.2) : panneau de navigation à gauche
//  (Arbre, Roue, Liste, Carte), fiche de la personne à droite, séparateur mémorisé,
//  barre d'outils (Précédent / Suivant, Accueil, choix de la vue).
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

/// Envoyée à la fermeture de la fenêtre (objet : le contrôleur), après fermeture de la session.
FOUNDATION_EXPORT NSNotificationName const MGMainWindowDidCloseNotification;

typedef NS_ENUM(NSInteger, MGLeftPane) {
    MGLeftPaneTree = 0,
    MGLeftPaneFan = 1,
    MGLeftPaneList = 2,
    MGLeftPaneMap = 3,
    MGLeftPaneSources = 4,
};

@interface MGMainWindowController : NSWindowController

- (instancetype)initWithSession:(MGTreeSession *)session;

@property (nonatomic, readonly) MGTreeSession *session;

- (void)goToPerson:(NSString *)handle;
- (IBAction)goBack:(nullable id)sender;
- (IBAction)goForward:(nullable id)sender;
- (IBAction)goHome:(nullable id)sender;
/// sender : NSSegmentedControl (segment choisi) ou NSMenuItem (tag = MGLeftPane).
- (IBAction)selectLeftPane:(nullable id)sender;
/// ⌘F : onglet Liste, focus sur le champ de recherche.
- (IBAction)findPerson:(nullable id)sender;

// Édition (L1.2) : menu Personne, fiche, menu contextuel de l'arbre.
- (IBAction)newPerson:(nullable id)sender;
- (IBAction)editPerson:(nullable id)sender;
- (IBAction)addFather:(nullable id)sender;
- (IBAction)addMother:(nullable id)sender;
- (IBAction)addSpouse:(nullable id)sender;
- (IBAction)addChild:(nullable id)sender;
- (IBAction)addSibling:(nullable id)sender;
- (IBAction)setHomePerson:(nullable id)sender;
- (IBAction)deletePerson:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END
