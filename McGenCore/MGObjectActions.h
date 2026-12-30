//
//  MGObjectActions.h
//  McGenCore
//
//  Édition des lieux, sources, dépôts, médias, notes et étiquettes (L1.4), avec les mêmes
//  objets que les éditeurs de Gramps (EditPlace, EditSource, EditRepository, EditMedia,
//  EditNote, EditTag / OrganizeTags).
//

#import <Foundation/Foundation.h>
#import "MGDatabaseWriter.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGWriteTransaction (Objects)

#pragma mark Lieux

/// Modifie un lieu : nom, PlaceType, lieu englobant (remplace le premier, nil pour aucun),
/// latitude et longitude (texte, comme saisi dans Gramps), code.
- (BOOL)updatePlace:(NSString *)place name:(NSString *)name type:(NSInteger)type enclosedBy:(nullable NSString *)parent
           latitude:(nullable NSString *)latitude longitude:(nullable NSString *)longitude code:(nullable NSString *)code
              error:(NSError **)error;

#pragma mark Sources et dépôts

- (BOOL)updateSource:(NSString *)source title:(NSString *)title author:(nullable NSString *)author
             pubInfo:(nullable NSString *)pubInfo abbreviation:(nullable NSString *)abbreviation error:(NSError **)error;

/// Dépôts d'une source : liste de @[handle du dépôt, cote] (remplace la liste existante ;
/// le type de support des références conservées est gardé).
- (BOOL)setRepositoryRefs:(NSArray<NSArray<NSString *> *> *)refs ofSource:(NSString *)source error:(NSError **)error;

/// Modifie un dépôt (RepositoryType de Gramps : 1 bibliothèque, 3 archives…).
- (BOOL)updateRepository:(NSString *)repository name:(NSString *)name type:(NSInteger)type error:(NSError **)error;

#pragma mark Médias

/// Modifie un média : chemin enregistré, description, date (objet Date ou nil). Si `fileURL`
/// désigne le fichier (lisible), le type MIME et la somme MD5 sont recalculés comme EditMedia.
- (BOOL)updateMedia:(NSString *)media path:(NSString *)path description:(nullable NSString *)description
               date:(nullable NSDictionary *)date fileURL:(nullable NSURL *)fileURL error:(NSError **)error;

#pragma mark Notes

/// Nouvelle note (NoteType de Gramps) ajoutée à note_list d'un objet ; renvoie son handle.
- (nullable NSString *)addNoteWithText:(NSString *)text type:(NSInteger)type toObject:(NSString *)handle
                                  kind:(MGObjectKind)kind error:(NSError **)error;
- (BOOL)updateNote:(NSString *)note text:(NSString *)text type:(NSInteger)type error:(NSError **)error;

#pragma mark Étiquettes

/// Nouvelle étiquette (couleur « #rrggbb » comme l'éditeur de Gramps, priorité = nombre
/// d'étiquettes) ; renvoie son handle.
- (nullable NSString *)createTagWithName:(NSString *)name color:(nullable NSString *)color error:(NSError **)error;
- (BOOL)updateTag:(NSString *)tag name:(NSString *)name color:(nullable NSString *)color error:(NSError **)error;
/// Étiquettes d'un objet (remplace tag_list).
- (BOOL)setTags:(NSArray<NSString *> *)tags ofObject:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
