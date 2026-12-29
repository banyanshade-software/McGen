//
//  MGPersonSheetViewController.h
//  McGen
//
//  Panneau de droite : fiche de la personne active. L0.2 : version minimale (identité,
//  naissance, décès, famille avec noms cliquables). Fiche complète en L0.3.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGPersonSheetViewController : NSViewController

- (instancetype)initWithSession:(MGTreeSession *)session;

/// Appelé quand l'utilisateur clique sur le nom d'une personne.
@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);

- (void)showPerson:(nullable NSString *)handle;

@end

NS_ASSUME_NONNULL_END
