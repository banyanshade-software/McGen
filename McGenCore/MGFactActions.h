//
//  MGFactActions.h
//  McGenCore
//
//  Saisie orientée fait (L1.3, specs détaillées §4.4) : événements, rôles des participants,
//  acte (source, cote, transcription, image), avec les mêmes objets que les éditeurs de Gramps
//  (EditEvent, EditEventRef, EditCitation, EditNote, AddMedia).
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "MGDatabaseWriter.h"
#import "MGGrampsEnums.h"

NS_ASSUME_NONNULL_BEGIN


@interface MGWriteTransaction (Facts)

#pragma mark Événements

/// Nouvel événement. `type` : EventType de Gramps (0 avec `custom` pour un type personnalisé) ;
/// `date` : objet Date (MGDateParser), nil pour aucune ; `place` : handle de lieu ou nil.
- (nullable NSString *)createEventOfType:(NSInteger)type custom:(nullable NSString *)custom date:(nullable NSDictionary *)date
                                   place:(nullable NSString *)place description:(nullable NSString *)description error:(NSError **)error;

/// Modifie un événement existant (mêmes paramètres).
- (BOOL)updateEvent:(NSString *)event type:(NSInteger)type custom:(nullable NSString *)custom date:(nullable NSDictionary *)date
              place:(nullable NSString *)place description:(nullable NSString *)description error:(NSError **)error;

/// Rattache un événement à une personne avec un rôle (EventRef). Rôle principal d'une
/// naissance ou d'un décès : devient l'événement de naissance (de décès) s'il n'y en a pas.
/// Un participant (témoin, parrain…) reçoit de même une référence avec son rôle.
- (BOOL)addEvent:(NSString *)event toPerson:(NSString *)person role:(NSInteger)role customRole:(nullable NSString *)customRole
           error:(NSError **)error;

/// Rattache un événement à une famille (rôle « famille ») : mariage, divorce…
- (BOOL)addEvent:(NSString *)event toFamily:(NSString *)family error:(NSError **)error;

/// Change le rôle d'une personne dans un événement.
- (BOOL)setRole:(NSInteger)role customRole:(nullable NSString *)customRole ofPerson:(NSString *)person
        inEvent:(NSString *)event error:(NSError **)error;

/// Retire une personne d'un événement (sa référence seulement) ; les index de naissance et de
/// décès sont ajustés comme dans Gramps.
- (BOOL)removePerson:(NSString *)person fromEvent:(NSString *)event error:(NSError **)error;

#pragma mark Acte

/// Nouveau dépôt d'archives (type « archive » par défaut de Gramps).
- (nullable NSString *)createRepositoryWithName:(NSString *)name error:(NSError **)error;

/// Nouvelle source ; `repository` facultatif, avec sa cote (`callNumber`).
- (nullable NSString *)createSourceWithTitle:(NSString *)title author:(nullable NSString *)author
                                  repository:(nullable NSString *)repository callNumber:(nullable NSString *)callNumber
                                       error:(NSError **)error;

/// Citation de la source sur l'événement (`page` = cote ou page de l'acte ; `confidence` de 0
/// à 4, 2 = normale). Renvoie le handle de la citation.
- (nullable NSString *)addCitationToEvent:(NSString *)event source:(NSString *)source page:(nullable NSString *)page
                               confidence:(NSInteger)confidence error:(NSError **)error;

/// Modifie la source (nil : inchangée), la page et la confiance d'une citation.
- (BOOL)updateCitation:(NSString *)citation source:(nullable NSString *)source page:(nullable NSString *)page
            confidence:(NSInteger)confidence error:(NSError **)error;

/// Transcription de l'acte : note de type transcription ajoutée à la citation (ou mise à jour
/// si `note` est donné ; texte vide : la note est supprimée). Renvoie le handle de la note.
- (nullable NSString *)setTranscription:(NSString *)text note:(nullable NSString *)note ofCitation:(NSString *)citation
                                  error:(NSError **)error;

/// Image de l'acte : objet Media (`storedPath` tel qu'enregistré, voir +storedPathForFile:,
/// type MIME, somme MD5 du fichier comme Gramps, description = nom du fichier) et référence dans
/// la citation, avec la zone de recadrage `rect` (en pourcentages, x1 y1 x2 y2) ou nil.
- (nullable NSString *)addMediaFile:(NSURL *)fileURL storedPath:(NSString *)storedPath toCitation:(NSString *)citation
                               rect:(nullable NSArray<NSNumber *> *)rect error:(NSError **)error;
/// relative_path de Gramps : chemin de `fileURL` relatif au répertoire `base` (avec « .. » si le
/// fichier est ailleurs) ; chemin absolu si le répertoire n'existe pas.
+ (NSString *)relativePathForFile:(NSURL *)fileURL base:(NSURL *)base;

/// Change le recadrage d'une image de la citation (nil : image entière).
- (BOOL)setRect:(nullable NSArray<NSNumber *> *)rect ofMedia:(NSString *)media inCitation:(NSString *)citation error:(NSError **)error;

#pragma mark Lieux

/// Nouveau lieu (nom, PlaceType de Gramps, lieu englobant facultatif).
- (nullable NSString *)createPlaceWithName:(NSString *)name type:(NSInteger)type enclosedBy:(nullable NSString *)parent
                                     error:(NSError **)error;

#pragma mark Outils

/// Chemin enregistré d'un fichier : relatif au répertoire des médias s'il est dessous, absolu sinon.
+ (NSString *)storedPathForFile:(NSURL *)fileURL mediaBase:(nullable NSURL *)base;
/// Somme MD5 du fichier (hexadécimal), « » s'il est illisible (comme create_checksum de Gramps).
+ (NSString *)checksumOfFile:(NSURL *)fileURL;
/// Type MIME d'après l'extension (« image/jpeg »…), « » si inconnu.
+ (NSString *)MIMETypeOfFile:(NSURL *)fileURL;
/// Recadrage en pourcentages entiers (x1, y1, x2, y2) d'une zone normalisée (0…1, origine en haut à gauche).
+ (NSArray<NSNumber *> *)rectFromNormalizedRegion:(CGRect)region;

@end

NS_ASSUME_NONNULL_END
