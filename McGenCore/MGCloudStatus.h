//
//  MGCloudStatus.h
//  McGenCore
//
//  Bases stockées sur iCloud Drive (specs détaillées § 5.3) : détection, état de
//  téléchargement, copies de conflit. Gramps ne prend aucune de ces précautions.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MGCloudDownloadState) {
    MGCloudDownloadStateNotCloud,      ///< fichier local, hors iCloud
    MGCloudDownloadStateCurrent,       ///< sur iCloud, version locale à jour
    MGCloudDownloadStateOutdated,      ///< sur iCloud, une version plus récente existe
    MGCloudDownloadStateNotDownloaded, ///< sur iCloud, contenu absent localement
};

@interface MGCloudStatus : NSObject

/// Fichiers dont dépend l'ouverture d'une base.
@property (class, nonatomic, readonly) NSArray<NSString *> *databaseFileNames;

/// Vrai si le répertoire de la base est sur iCloud Drive.
+ (BOOL)isCloudDirectory:(NSURL *)directoryURL;

/// État de téléchargement d'un fichier (valeurs non mises en cache).
+ (MGCloudDownloadState)downloadStateOfFile:(NSURL *)fileURL;

/// État global de la base : le moins favorable de ses fichiers.
+ (MGCloudDownloadState)downloadStateOfDirectory:(NSURL *)directoryURL;

/// Demande le téléchargement des fichiers de la base.
+ (BOOL)startDownloadingDirectory:(NSURL *)directoryURL error:(NSError **)error;

/// Copies de conflit présentes dans le répertoire (« sqlite 2.db », « lock 3 »…), triées.
+ (NSArray<NSString *> *)conflictFilesInDirectory:(NSURL *)directoryURL;

/// Vrai si iCloud signale des conflits non résolus sur sqlite.db.
+ (BOOL)hasUnresolvedConflictsInDirectory:(NSURL *)directoryURL;

/// Versions de sqlite.db en conflit non résolu (NSFileVersion), les plus récentes d'abord.
+ (NSArray<NSFileVersion *> *)conflictVersionsInDirectory:(NSURL *)directoryURL;

/// Garde la version actuelle de sqlite.db : chaque version en conflit est d'abord copiée dans le
/// dossier de la base (« sqlite.db.conflit-icloud-<date> », rien n'est perdu), puis marquée résolue
/// et retirée d'iCloud. Renvoie les noms des copies.
+ (nullable NSArray<NSString *> *)keepCurrentVersionInDirectory:(NSURL *)directoryURL error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
