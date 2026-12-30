//
//  MGDatabaseWriter.h
//  McGenCore
//
//  Moteur d'écriture (specs détaillées §4) : chaque action est une transaction SQLite qui, pour
//  chaque objet primaire enregistré, fait exactement ce que fait Gramps (DbGeneric.commit_*,
//  DBAPI._commit_base) : `change`, json_data (au format de Gramps), colonnes secondaires, table
//  `reference`, statistiques des prénoms (gender_stats), types personnalisés et compteurs
//  d'identifiants dans `metadata`. Suppression avec retrait des références vers l'objet
//  (remove_handle_references de Gramps). Chaque transaction produit un MGChangeSet (états avant
//  et après de chaque objet), qui permet l'annulation et le rétablissement. Sauvegarde de la base
//  avant la première écriture.
//

#import <Foundation/Foundation.h>
#import "MGModel.h"

NS_ASSUME_NONNULL_BEGIN

@class MGGrampsDatabase, MGGrampsConfig;

/// État d'un objet avant et après une transaction (JSON au format de Gramps ; nil = inexistant).
@interface MGObjectChange : NSObject
@property (nonatomic, readonly) MGObjectKind kind;
@property (nonatomic, readonly) NSString *handle;
@property (nonatomic, readonly, nullable) NSString *before;
@property (nonatomic, readonly, nullable) NSString *after;
@end

/// Une transaction : ses changements d'objets et de métadonnées (types personnalisés,
/// personne de référence). Les compteurs d'identifiants ne sont pas annulés (comme Gramps).
@interface MGChangeSet : NSObject
@property (nonatomic, readonly) NSString *label;
@property (nonatomic, readonly) NSArray<MGObjectChange *> *changes;
/// Métadonnées modifiées : clé → @[avant (ou NSNull), après].
@property (nonatomic, readonly) NSDictionary<NSString *, NSArray *> *metadataChanges;
@property (nonatomic, readonly) BOOL isEmpty;
@end

/// Opérations possibles pendant une transaction.
@interface MGWriteTransaction : NSObject
/// Nouveau handle au format de Gramps (unique dans la base).
- (NSString *)newHandle;
/// Prochain identifiant (« I0042 ») selon le préfixe de gramps.ini et le compteur de la base.
- (NSString *)nextGrampsIDForKind:(MGObjectKind)kind;
/// État courant d'un objet dans la transaction (copie mutable), nil s'il n'existe pas.
- (nullable NSMutableDictionary *)objectWithHandle:(NSString *)handle kind:(MGObjectKind)kind;
/// Nouvel objet vide de ce type, avec handle et identifiant (non encore enregistré).
- (NSMutableDictionary *)newObjectOfKind:(MGObjectKind)kind;
/// Enregistre un objet (création ou modification), comme commit_<type> de Gramps.
- (BOOL)commitObject:(NSDictionary *)json kind:(MGObjectKind)kind error:(NSError **)error;
/// Supprime un objet après avoir retiré toutes les références vers lui dans les autres objets
/// (qui sont réenregistrés), comme la suppression dans Gramps.
- (BOOL)removeObjectWithHandle:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error;
/// Supprime une personne comme delete_person_from_database de Gramps (familles vidées supprimées).
- (BOOL)deletePersonWithHandle:(NSString *)handle error:(NSError **)error;
/// Nombre d'objets de ce type dans la base (à jour dans la transaction).
- (NSUInteger)countOfKind:(MGObjectKind)kind;
/// Objets qui référencent `handle` (table reference, à jour dans la transaction) : (classe, handle).
- (NSArray<NSArray<NSString *> *> *)backlinksTo:(NSString *)handle;
/// Personne de référence (default-person-handle), nil pour aucune.
- (BOOL)setDefaultPersonHandle:(nullable NSString *)handle error:(NSError **)error;
/// Répertoire de base des médias (metadata « media-path », set_mediapath de Gramps) ; nil ou vide : aucun.
- (BOOL)setMediaPath:(nullable NSString *)path error:(NSError **)error;
/// Chercheur de la base (metadata « researcher ») : clés street, locality, city, county, state,
/// country, postal, phone, name, addr, email (les absentes sont vides).
- (BOOL)setResearcher:(NSDictionary<NSString *, NSString *> *)fields error:(NSError **)error;
@end

@interface MGDatabaseWriter : NSObject

/// `database` doit être ouverte en lecture-écriture.
- (instancetype)initWithDatabase:(MGGrampsDatabase *)database config:(MGGrampsConfig *)config NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) MGGrampsDatabase *database;

/// Répertoire de la sauvegarde faite avant la première écriture (database.backup-path) ;
/// nil : pas de sauvegarde (tests).
@property (nonatomic, copy, nullable) NSURL *backupDirectoryURL;
/// Fichier de sauvegarde créé, s'il y en a eu un.
@property (nonatomic, readonly, nullable) NSURL *backupFileURL;

/// Horloge des `change` et des handles (tests : valeur fixe).
@property (nonatomic, copy, nullable) NSDate *_Nonnull (^clock)(void);

/// Exécute une action en une transaction. Le bloc renvoie NO (avec une erreur) pour tout annuler.
/// Renvoie l'enregistrement des changements, nil en cas d'échec.
- (nullable MGChangeSet *)performTransaction:(NSString *)label
                                       error:(NSError **)error
                                       block:(BOOL (^)(MGWriteTransaction *transaction, NSError **error))block;

/// Annule (`reverse` = YES : applique les états « avant ») ou rétablit une transaction, dans une
/// nouvelle transaction complète.
- (BOOL)applyChangeSet:(MGChangeSet *)changeSet reverse:(BOOL)reverse error:(NSError **)error;

/// Nom du compteur d'identifiants d'un type dans `metadata` (« pmap_index »…), nil pour les étiquettes.
+ (nullable NSString *)mapIndexKeyForKind:(MGObjectKind)kind;
/// Identifiant formaté comme Gramps (« I%04d » % 42 → « I0042 »).
+ (NSString *)formatGrampsID:(NSString *)prefix index:(NSInteger)index;

@end

NS_ASSUME_NONNULL_END
