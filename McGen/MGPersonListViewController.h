//
//  MGPersonListViewController.h
//  McGen
//
//  Onglet « Liste » du panneau de gauche (specs détaillées §6.7) : index des personnes groupé
//  par patronyme, avec un champ de recherche incrémentale au-dessus (nom, prénoms, identifiant,
//  année ; insensible à la casse et aux accents).
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGPersonListViewController : NSViewController <NSSearchFieldDelegate>

- (instancetype)initWithSession:(MGTreeSession *)session;

/// Appelé quand l'utilisateur choisit une personne.
@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);

/// Sélectionne et rend visible une personne (sans rappeler personChosen).
- (void)revealPerson:(nullable NSString *)handle;

/// Recharge l'index (après une modification de la base).
- (void)reloadIndex;

/// Donne le focus au champ de recherche (⌘F).
- (void)focusSearchField;

/// Recherche courante (pour les tests) et groupes affichés.
@property (nonatomic, copy) NSString *searchText;
/// Filtres (étiquette, sexe, vivant ou décédé).
@property (nonatomic, copy) MGPersonFilter *filter;
@property (nonatomic, readonly) NSArray<MGPersonGroup *> *displayedGroups;

@end

NS_ASSUME_NONNULL_END
