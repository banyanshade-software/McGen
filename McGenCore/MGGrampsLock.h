//
//  MGGrampsLock.h
//  McGenCore
//
//  Verrou d'une base, identique à celui de Gramps (gramps/gen/db/utils.py) :
//  fichier « lock » dans le répertoire de la base, contenant « utilisateur@machine »
//  (UTF-8, sans fin de ligne). Sa présence suffit à signaler une base ouverte.
//  Pour une application lancée depuis le Finder, getlogin() renvoie « root » : Gramps
//  écrit donc « root@<nom réseau> », et McGen fait de même.
//
//  Limite : le fichier n'exclut un autre programme que s'il le voit. Sur iCloud Drive,
//  il peut arriver en retard sur un autre Mac (cf. MGCloudStatus).
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGGrampsLock : NSObject

/// Nom du fichier de verrou (DBLOCKFN de Gramps).
@property (class, nonatomic, readonly) NSString *lockFileName;

/// Contenu que Gramps écrirait sur cette machine : getlogin() (à défaut $USER) + « @ » + uname().nodename.
+ (NSString *)currentLockOwner;

/// Contenu du verrou d'une base, ou nil si elle n'est pas verrouillée.
+ (nullable NSString *)lockOwnerForDirectory:(NSURL *)directoryURL;

/// Vrai si le verrou indique le nom réseau actuel de cette machine (partie après « @ »).
/// Attention : ce nom (uname) change souvent avec le réseau (« Host-001.lan », « Host-003.lan »…) ;
/// NO ne prouve donc pas que le verrou vient d'un autre Mac.
+ (BOOL)isLockOwnerOnCurrentMachine:(NSString *)owner;

- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) NSURL *directoryURL;
/// Vrai si ce verrou a été posé par cette instance.
@property (nonatomic, readonly, getter=isHeld) BOOL held;

/// Pose le verrou. Sans `force`, échoue si un verrou existe déjà (erreur MGGrampsErrorLocked,
/// propriétaire dans userInfo[MGLockOwnerKey]). Avec `force`, remplace le verrou existant.
- (BOOL)acquireForcing:(BOOL)force error:(NSError **)error;

/// Vrai si le verrou posé par cette instance est toujours là, intact : même contenu et même
/// fichier (inode et date de modification). Gramps qui force le verrou sur le même Mac écrit le
/// même contenu (« root@machine ») mais un nouveau fichier : c'est le fichier qui le révèle.
@property (nonatomic, readonly, getter=isIntact) BOOL intact;

/// Retire le verrou, uniquement s'il a été posé par cette instance et n'a pas été remplacé depuis.
- (void)releaseLock;

@end

/// Clé userInfo : propriétaire du verrou existant (NSString).
FOUNDATION_EXPORT NSString *const MGLockOwnerKey;

NS_ASSUME_NONNULL_END
