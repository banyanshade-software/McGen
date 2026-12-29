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
@property (nonatomic, readonly) BOOL isSupportedBackend;

@end

NS_ASSUME_NONNULL_END
