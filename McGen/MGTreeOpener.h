//
//  MGTreeOpener.h
//  McGen
//
//  Ouverture d'une base avec toutes ses vérifications (specs détaillées § 3.1, § 5) :
//  base Gramps valide, téléchargement iCloud complet, copies de conflit, verrou Gramps
//  (Forcer / Lecture seule / Annuler), puis ouverture SQLite.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGTreeOpener : NSObject

/// Ouvre la base ; affiche lui-même dialogues et erreurs. nil si annulé ou impossible.
/// `quiet` : en cas d'erreur, ne pas afficher d'alerte (réouverture automatique au lancement).
+ (nullable MGTreeSession *)openTreeAtURL:(NSURL *)directoryURL quiet:(BOOL)quiet;

@end

NS_ASSUME_NONNULL_END
