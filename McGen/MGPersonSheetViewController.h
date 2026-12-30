//
//  MGPersonSheetViewController.h
//  McGen
//
//  Panneau de droite : fiche de la personne active (specs détaillées §6.9) — en-tête avec
//  photo, famille, détails, chronologie des faits avec leurs sources. Un seul texte
//  (NSTextView) : sélectionnable, à la mise en page fluide ; les noms sont des liens
//  « mcgen://person/<handle> » et les titres de section des liens de repli.
//  La petite carte (L0.7) et l'aperçu des actes au survol (L0.4) viendront s'y ajouter.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGPersonSheetViewController : NSViewController <NSTextViewDelegate>

- (instancetype)initWithSession:(MGTreeSession *)session;

/// Appelé quand l'utilisateur clique sur le nom d'une personne.
@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);

- (void)showPerson:(nullable NSString *)handle;

/// Base modifiable : la fiche affiche des liens d'action (« modifier », « + père »…).
@property (nonatomic) BOOL editable;
/// Demande d'édition : « modifier », « pere », « mere », « conjoint », « enfant:<famille> », « fratrie ».
@property (nonatomic, copy, nullable) void (^editRequested)(NSString *request);
/// Clic sur la petite carte : vue Carte de la personne.
@property (nonatomic, copy, nullable) void (^mapRequested)(NSString *handle);

/// Texte affiché (pour les tests et l'accessibilité).
@property (nonatomic, readonly) NSAttributedString *renderedText;

@end

NS_ASSUME_NONNULL_END
