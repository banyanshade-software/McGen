//
//  MGEditSession.h
//  McGenCore
//
//  Session d'édition d'une base (specs détaillées §4.5–4.6, §7) : le moteur d'écriture, un
//  NSUndoManager sans limite (une action = un groupe d'annulation = une transaction), la
//  sauvegarde avant la première écriture (database.backup-path de gramps.ini), les écritures
//  coordonnées pour une base iCloud, et une notification après chaque changement.
//

#import <Foundation/Foundation.h>
#import "MGDatabaseWriter.h"

NS_ASSUME_NONNULL_BEGIN

/// Notification postée après chaque action, annulation ou rétablissement ; objet : la session ;
/// userInfo[MGChangeSetKey] : le MGChangeSet appliqué.
extern NSNotificationName const MGDatabaseDidChangeNotification;
extern NSString *const MGChangeSetKey;

@interface MGEditSession : NSObject

/// `database` ouverte en lecture-écriture. `coordinated` : écritures sous NSFileCoordinator (iCloud).
- (instancetype)initWithDatabase:(MGGrampsDatabase *)database config:(MGGrampsConfig *)config coordinated:(BOOL)coordinated NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) MGDatabaseWriter *writer;
@property (nonatomic, readonly) NSUndoManager *undoManager;
@property (nonatomic, readonly) BOOL coordinated;

/// Exécute une action (une transaction, un groupe d'annulation nommé `label`).
- (nullable MGChangeSet *)performAction:(NSString *)label
                                  error:(NSError **)error
                                  block:(BOOL (^)(MGWriteTransaction *transaction, NSError **error))block;

/// Dernière erreur d'une annulation ou d'un rétablissement (l'historique est alors vidé).
@property (nonatomic, readonly, nullable) NSError *lastUndoError;

/// Répertoire de sauvegarde lu dans la configuration (database.backup-path, défaut : dossier personnel).
+ (NSURL *)backupDirectoryForConfig:(MGGrampsConfig *)config;

@end

NS_ASSUME_NONNULL_END
