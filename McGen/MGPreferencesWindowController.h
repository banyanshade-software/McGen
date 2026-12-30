//
//  MGPreferencesWindowController.h
//  McGen
//
//  Fenêtre Préférences (L1.5) : réglages de McGen, préférences partagées avec Gramps
//  (gramps.ini, une ligne modifiée à la fois) et réglages de la base ouverte (métadonnées).
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

/// Rouvrir la dernière base au lancement (oui par défaut).
FOUNDATION_EXPORT NSString *const MGReopenLastDatabaseKey;

@interface MGPreferencesWindowController : NSWindowController

- (instancetype)init;

/// Base dont l'onglet « Base » montre les réglages (celle de la fenêtre active ; nil : aucune).
@property (nonatomic, weak, nullable) MGTreeSession *session;

@end

NS_ASSUME_NONNULL_END
