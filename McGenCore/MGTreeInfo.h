//
//  MGTreeInfo.h
//  McGenCore
//
//  Description d'un arbre Gramps pour la fenêtre de choix des bases
//  (équivalent du gestionnaire de bases de Gramps).
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGTreeInfo : NSObject

/// Arbres présents dans un répertoire de bases (sous-répertoires contenant database.txt), triés par nom.
+ (NSArray<MGTreeInfo *> *)treesInDirectory:(NSURL *)databasesDirectoryURL;

/// Description d'un arbre, ou nil si le répertoire n'est pas une base Gramps.
+ (nullable instancetype)treeInfoForDirectory:(NSURL *)directoryURL;

@property (nonatomic, readonly) NSURL *directoryURL;
/// Nom de l'arbre (name.txt), ou nom du répertoire à défaut.
@property (nonatomic, readonly) NSString *name;
/// Moteur (database.txt), ex. « sqlite ».
@property (nonatomic, readonly) NSString *backend;
/// Date de dernière modification de sqlite.db (nil si absent, par ex. non téléchargé).
@property (nonatomic, readonly, nullable) NSDate *lastModified;
/// Propriétaire du verrou, nil si l'arbre n'est pas verrouillé.
@property (nonatomic, readonly, nullable) NSString *lockOwner;
@property (nonatomic, readonly, getter=isCloud) BOOL cloud;
/// iCloud garde une version en conflit de la base, ou des copies de conflit (« sqlite 2.db »…).
@property (nonatomic, readonly) BOOL hasCloudConflict;
@property (nonatomic, readonly) BOOL isSupportedBackend;

#pragma mark Copie

/// Nom proposé pour une copie : « Copie de X », puis « Copie de X (2) »… absent de `existingNames`.
+ (NSString *)suggestedCopyNameFor:(NSString *)name existingNames:(NSArray<NSString *> *)existingNames;

/// Copie l'arbre dans un nouveau répertoire du même répertoire de bases (nommé comme Gramps :
/// l'heure en hexadécimal) : sqlite.db par l'API de sauvegarde de SQLite (copie cohérente même si
/// la base est ouverte), les autres fichiers sauf le verrou, et name.txt avec le nouveau nom.
/// Renvoie le répertoire créé.
+ (nullable NSURL *)copyTreeAtURL:(NSURL *)directoryURL name:(NSString *)name error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
