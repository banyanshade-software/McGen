//
//  MGPersonListViewController.h
//  McGen
//
//  Onglet « Liste » du panneau de gauche : index des personnes (L0.2, version simple ;
//  regroupement par patronyme et recherche en L0.5).
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGPersonListViewController : NSViewController

- (instancetype)initWithSession:(MGTreeSession *)session;

/// Appelé quand l'utilisateur choisit une personne.
@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);

/// Sélectionne et rend visible une personne (sans rappeler personChosen).
- (void)revealPerson:(nullable NSString *)handle;

@end

NS_ASSUME_NONNULL_END
