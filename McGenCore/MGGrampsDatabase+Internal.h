//
//  MGGrampsDatabase+Internal.h
//  McGenCore
//
//  Accès internes à la base pour le moteur d'écriture (MGDatabaseWriter).
//

#import <sqlite3.h>
#import "MGGrampsDatabase.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGGrampsDatabase (Internal)
@property (nonatomic, readonly, nullable) sqlite3 *sqliteHandle;
/// Requête préparée ; le bloc est appelé pour chaque ligne.
- (BOOL)query:(NSString *)sql bindings:(NSArray *)bindings error:(NSError **)error row:(nullable void (^)(sqlite3_stmt *stmt, BOOL *stop))rowBlock;
/// Exécute une instruction sans résultat.
- (BOOL)execute:(NSString *)sql bindings:(NSArray *)bindings error:(NSError **)error;
/// Vide le cache d'objets et relit les métadonnées (après une écriture).
- (void)invalidateAfterWrite;
- (NSError *)sqliteError:(int)rc context:(NSString *)context;
@end

NS_ASSUME_NONNULL_END
