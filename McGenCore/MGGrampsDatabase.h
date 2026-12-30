//
//  MGGrampsDatabase.h
//  McGenCore
//
//  Accès à une base Gramps 6 (répertoire contenant sqlite.db, name.txt, database.txt).
//  V0 : lecture seule. Aucune modification du schéma, jamais.
//

#import <Foundation/Foundation.h>
#import "MGModel.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSErrorDomain const MGGrampsErrorDomain;

typedef NS_ERROR_ENUM(MGGrampsErrorDomain, MGGrampsError) {
    MGGrampsErrorNotADatabase = 1,       ///< répertoire sans base Gramps
    MGGrampsErrorUnsupportedBackend = 2, ///< database.txt ≠ sqlite
    MGGrampsErrorUnsupportedSchema = 3,  ///< metadata.version ≠ 21
    MGGrampsErrorSQLite = 4,             ///< erreur SQLite (code dans userInfo)
    MGGrampsErrorCorruptObject = 5,      ///< json_data illisible
    MGGrampsErrorLocked = 6,             ///< base verrouillée (cf. MGGrampsLock)
    MGGrampsErrorNotDownloaded = 7,      ///< base iCloud pas encore téléchargée
};

/// Clé userInfo : code d'erreur SQLite (NSNumber).
FOUNDATION_EXPORT NSString *const MGSQLiteErrorCodeKey;

/// Résumé d'une personne pour l'index (chargé en une fois à l'ouverture).
@interface MGPersonSummary : NSObject
@property (nonatomic, readonly) NSString *handle;
@property (nonatomic, readonly) NSString *grampsID;
@property (nonatomic, readonly) NSString *givenName;
@property (nonatomic, readonly) NSString *surname;
@property (nonatomic, readonly) MGGender gender;
@property (nonatomic, readonly, nullable) MGDate *birthDate;
@property (nonatomic, readonly, nullable) MGDate *deathDate;
/// Prénom usuel (primary_name.call), vide s'il n'est pas renseigné.
@property (nonatomic, readonly) NSString *callName;
/// Familles où la personne est enfant (la première : parents principaux), et conjoint.
@property (nonatomic, readonly) NSArray<NSString *> *parentFamilyHandles;
@property (nonatomic, readonly) NSArray<NSString *> *familyHandles;
/// Étiquettes (handles de Tag).
@property (nonatomic, readonly) NSArray<NSString *> *tagHandles;
/// La personne a un événement de décès (daté ou non).
@property (nonatomic, readonly) BOOL hasDeath;
- (instancetype)initWithHandle:(NSString *)handle grampsID:(NSString *)grampsID givenName:(NSString *)givenName
                       surname:(NSString *)surname gender:(MGGender)gender
                     birthDate:(nullable MGDate *)birthDate deathDate:(nullable MGDate *)deathDate;
/// Pour les tests du graphe : avec les familles.
- (instancetype)initWithHandle:(NSString *)handle grampsID:(NSString *)grampsID givenName:(NSString *)givenName
                       surname:(NSString *)surname gender:(MGGender)gender
                parentFamilies:(NSArray<NSString *> *)parentFamilies families:(NSArray<NSString *> *)families;
@end

/// Famille réduite au graphe : parents et enfants (dans l'ordre de Gramps).
@interface MGFamilyLink : NSObject
@property (nonatomic, readonly) NSString *handle;
@property (nonatomic, readonly, nullable) NSString *fatherHandle;
@property (nonatomic, readonly, nullable) NSString *motherHandle;
@property (nonatomic, readonly) NSArray<NSString *> *childHandles;
- (instancetype)initWithHandle:(NSString *)handle father:(nullable NSString *)father mother:(nullable NSString *)mother
                      children:(NSArray<NSString *> *)children;
@end

/// Lien inverse : l'objet `handle` (de classe Gramps `grampsClass`) référence l'objet demandé.
@interface MGBacklink : NSObject
@property (nonatomic, readonly) NSString *handle;
@property (nonatomic, readonly) NSString *grampsClass;
@end

@interface MGGrampsDatabase : NSObject

/// Version de schéma Gramps supportée (21 pour Gramps 6.0).
@property (class, nonatomic, readonly) NSInteger supportedSchemaVersion;

/// Vrai si le répertoire ressemble à une base Gramps (database.txt présent).
+ (BOOL)isGrampsDatabaseDirectory:(NSURL *)directoryURL;

/// Ouvre la base, en lecture seule ou en écriture (V1 : écriture quand le verrou est détenu).
- (nullable instancetype)initWithDirectoryURL:(NSURL *)directoryURL
                                     readOnly:(BOOL)readOnly
                                        error:(NSError **)error NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)close;

#pragma mark Modifications extérieures

/// Vrai si un autre programme a modifié la base depuis l'ouverture ou le dernier
/// -reloadAfterExternalChange : écriture par une autre connexion (PRAGMA data_version, qui
/// ignore les écritures de cette connexion), ou fichier sqlite.db remplacé (nouvelle version
/// arrivée d'iCloud, restauration).
- (BOOL)hasExternalChanges;
/// Relit la base (rouvre le fichier s'il a été remplacé) ; caches et métadonnées vidés.
- (BOOL)reloadAfterExternalChange:(NSError **)error;

@property (nonatomic, readonly) NSURL *directoryURL;
@property (nonatomic, readonly) BOOL readOnly;
/// Nom de l'arbre (name.txt).
@property (nonatomic, readonly) NSString *treeName;
/// Relit name.txt (après un renommage).
- (void)reloadTreeName;
@property (nonatomic, readonly) NSInteger schemaVersion;

#pragma mark Métadonnées

/// Valeur décodée d'une métadonnée ("value" de {"type", "value"}), nil si absente.
- (nullable id)metadataValueForKey:(NSString *)key;
/// Personne de référence (default-person-handle).
@property (nonatomic, readonly, nullable) NSString *defaultPersonHandle;
/// Chemin de base des médias tel qu'enregistré (media-path), nil s'il n'est pas défini.
@property (nonatomic, readonly, nullable) NSString *mediaPath;

#pragma mark Objets

- (NSUInteger)countOfKind:(MGObjectKind)kind;
- (NSArray<NSString *> *)handlesOfKind:(MGObjectKind)kind;
/// JSON brut d'un objet (conteneurs mutables), nil s'il n'existe pas.
- (nullable NSMutableDictionary *)JSONForHandle:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error;
/// Objet (mis en cache), nil s'il n'existe pas ou est illisible.
- (nullable __kindof MGGrampsObject *)objectWithHandle:(NSString *)handle kind:(MGObjectKind)kind;
- (nullable __kindof MGGrampsObject *)objectWithGrampsID:(NSString *)grampsID kind:(MGObjectKind)kind;
/// Parcourt tous les objets d'un type (non mis en cache).
- (void)enumerateObjectsOfKind:(MGObjectKind)kind usingBlock:(void (^)(__kindof MGGrampsObject *object, BOOL *stop))block;

- (nullable MGPerson *)personWithHandle:(NSString *)handle;
- (nullable MGFamily *)familyWithHandle:(NSString *)handle;
- (nullable MGEvent *)eventWithHandle:(NSString *)handle;
- (nullable MGPlace *)placeWithHandle:(NSString *)handle;
- (nullable MGCitation *)citationWithHandle:(NSString *)handle;
- (nullable MGSource *)sourceWithHandle:(NSString *)handle;
- (nullable MGMedia *)mediaWithHandle:(NSString *)handle;
- (nullable MGNote *)noteWithHandle:(NSString *)handle;
- (nullable MGRepository *)repositoryWithHandle:(NSString *)handle;
- (nullable MGTag *)tagWithHandle:(NSString *)handle;

/// Objets qui référencent `handle` (table reference), éventuellement filtrés par classe Gramps.
- (NSArray<MGBacklink *> *)backlinksToHandle:(NSString *)handle grampsClass:(nullable NSString *)grampsClass;

/// Index de toutes les personnes (handle, identifiant, noms, sexe, naissance, décès).
- (NSArray<MGPersonSummary *> *)personSummaries;
/// Toutes les familles, réduites au graphe familial (une requête).
- (NSArray<MGFamilyLink *> *)familyLinks;

#pragma mark Médias

/// Chemin de base des médias résolu comme Gramps (media_path() de gen/utils/file.py).
@property (nonatomic, readonly) NSURL *resolvedMediaBaseURL;
/// Emplacement d'un média (fichier local ou URL distante), comme media_path_full() de Gramps.
- (NSURL *)resolvedURLForMediaPath:(NSString *)path;

@end

NS_ASSUME_NONNULL_END
