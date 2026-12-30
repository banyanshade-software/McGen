//
//  MGTreeSession.h
//  McGen
//
//  Une base ouverte : base SQLite, verrou Gramps, index des personnes, personne active.
//

#import <Cocoa/Cocoa.h>
#import "MGGrampsDatabase.h"
#import "MGGrampsLock.h"
#import "MGNavigationHistory.h"
#import "MGDisplayFormatter.h"
#import "MGFactService.h"
#import "MGActImageLoader.h"
#import "MGPersonIndex.h"
#import "MGFamilyGraph.h"
#import "MGPlaceLocator.h"
#import "MGMapRegions.h"
#import "MGMapIndex.h"
#import "MGEditSession.h"
#import "MGEditActions.h"

NS_ASSUME_NONNULL_BEGIN

/// Postée après chaque changement de la base (action, annulation, rétablissement), une fois
/// l'index, le graphe et les caches rechargés. userInfo[MGChangeSetKey] : le changement.
extern NSNotificationName const MGTreeSessionDidReloadNotification;

/// Postée après une modification des préférences partagées (gramps.ini) par McGen : chaque
/// session met à jour ses formats d'affichage puis poste MGTreeSessionDidReloadNotification.
extern NSNotificationName const MGGrampsPreferencesDidChangeNotification;

@interface MGTreeSession : NSObject

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database
                            lock:(nullable MGGrampsLock *)lock
                         isCloud:(BOOL)isCloud NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) MGGrampsDatabase *database;
/// Verrou posé par McGen (nil si la base a été ouverte sans verrou : « lecture seule » choisie).
@property (nonatomic, readonly, nullable) MGGrampsLock *lock;
@property (nonatomic, readonly) BOOL isCloud;
/// Édition (base ouverte en écriture : verrou détenu) ; nil en lecture seule.
@property (nonatomic, readonly, nullable) MGEditSession *editSession;
@property (nonatomic, readonly) BOOL isEditable;

/// Exécute une action d'édition (une transaction, un groupe d'annulation). Avant la première
/// écriture d'une base iCloud, demande confirmation. En cas d'échec, affiche l'erreur sur `window`.
- (nullable MGChangeSet *)performAction:(NSString *)label window:(nullable NSWindow *)window
                                  block:(BOOL (^)(MGWriteTransaction *transaction, NSError **error))block;
@property (nonatomic, readonly) MGNavigationHistory *history;
/// Affichage des dates, noms et lieux selon les préférences de Gramps (gramps.ini, lu seulement).
@property (nonatomic, readonly) MGDisplayFormatter *formatter;
@property (nonatomic, readonly) MGFactService *factService;
/// Images des actes (localisation, cache, recadrage).
@property (nonatomic, readonly) MGActImageLoader *actImages;

/// Index des personnes, trié par nom puis prénoms.
/// Coordonnées des lieux (carte).
@property (nonatomic, readonly) MGPlaceLocator *placeLocator;
/// Régions de la base pour la zone de la petite carte (calculées à la première demande).
@property (nonatomic, readonly) MGMapRegions *mapRegions;
/// Événements placés (vue Carte ; lus à la première demande, relus après une modification).
@property (nonatomic, readonly) MGMapIndex *mapIndex;
/// Graphe familial (arbre, roue).
@property (nonatomic, readonly) MGFamilyGraph *familyGraph;
/// Index des personnes (groupes par patronyme, recherche).
@property (nonatomic, readonly) MGPersonIndex *personIndex;
/// Toutes les personnes, dans l'ordre de l'index.
@property (nonatomic, readonly) NSArray<MGPersonSummary *> *sortedSummaries;
- (nullable MGPersonSummary *)summaryForHandle:(NSString *)handle;

/// Personne initiale : personne de référence, sinon dernière personne active, sinon la première de l'index.
- (nullable NSString *)initialPersonHandle;
/// Mémorise la personne active pour la prochaine ouverture de cette base.
- (void)rememberActivePerson;

/// Préférences métadonnées de la base modifiées hors action (nom de la base) : vues rechargées.
- (void)noteBaseInfoChanged;
/// Chemin à enregistrer pour un fichier de média, selon behavior.addmedia-relative-path de
/// Gramps : relatif au répertoire des médias si l'option est cochée et le fichier dessous, sinon absolu.
- (NSString *)storedPathForMediaFile:(NSURL *)fileURL;

/// Retire le verrou et ferme la base.
- (void)close;

/// « Prénom NOM » / « NOM, Prénom » à partir d'un résumé.
+ (NSString *)displayNameForSummary:(nullable MGPersonSummary *)summary;
+ (NSString *)sortNameForSummary:(nullable MGPersonSummary *)summary;
/// « 1882–1956 », « 1882– », « –1956 » ou chaîne vide.
+ (NSString *)lifeSpanForSummary:(nullable MGPersonSummary *)summary;

@end

NS_ASSUME_NONNULL_END
