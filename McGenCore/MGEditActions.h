//
//  MGEditActions.h
//  McGenCore
//
//  Actions d'édition des personnes et des familles (L1.2), dans une transaction, avec les mêmes
//  objets que Gramps (EditFamily.__do_save, RelationshipView.callback_add_child,
//  DbGeneric.__remove_child_from_family / __remove_parent_from_family, specs détaillées §4.4).
//

#import <Foundation/Foundation.h>
#import "MGDatabaseWriter.h"

NS_ASSUME_NONNULL_BEGIN

/// Filiation d'un enfant envers un parent (ChildRefType de Gramps).
typedef NS_ENUM(NSInteger, MGChildRelation) {
    MGChildRelationNone = 0,
    MGChildRelationBirth = 1,
    MGChildRelationAdopted = 2,
    MGChildRelationStepchild = 3,
    MGChildRelationSponsored = 4,
    MGChildRelationFoster = 5,
    MGChildRelationUnknown = 6,
};

@interface MGWriteTransaction (Editing)

/// Nouvelle personne (nom principal : prénoms, un patronyme principal) ; renvoie son handle.
- (nullable NSString *)createPersonWithGiven:(NSString *)given surname:(NSString *)surname
                                      gender:(MGGender)gender error:(NSError **)error;

/// Nouvelle famille : parents (facultatifs) et enfants ; met à jour family_list et
/// parent_family_list comme l'éditeur de famille de Gramps. Renvoie son handle.
- (nullable NSString *)createFamilyWithFather:(nullable NSString *)father mother:(nullable NSString *)mother
                                     children:(NSArray<NSString *> *)children error:(NSError **)error;

/// Ajoute un enfant à une famille (filiation « naissance »).
- (BOOL)addChild:(NSString *)child toFamily:(NSString *)family error:(NSError **)error;

/// Place `person` comme père (ou mère) d'une famille dont la place est libre.
- (BOOL)setParent:(NSString *)person asFather:(BOOL)father ofFamily:(NSString *)family error:(NSError **)error;

/// Retire un enfant d'une famille ; la famille est supprimée si elle devient vide.
- (BOOL)removeChild:(NSString *)child fromFamily:(NSString *)family error:(NSError **)error;
/// Retire un parent d'une famille ; la famille est supprimée si elle devient vide.
- (BOOL)removeParent:(NSString *)parent fromFamily:(NSString *)family error:(NSError **)error;

/// Filiation d'un enfant envers le père et la mère de la famille.
- (BOOL)setRelationOfChild:(NSString *)child inFamily:(NSString *)family
                  toFather:(MGChildRelation)toFather toMother:(MGChildRelation)toMother error:(NSError **)error;

#pragma mark Actions rapides (fiche, arbre)

/// Donne un père (ou une mère) à `child` : dans sa famille parentale principale si la place est
/// libre, dans une nouvelle famille s'il n'en a pas ; refusé si la place est déjà prise.
- (BOOL)addParent:(NSString *)parent asFather:(BOOL)father toChild:(NSString *)child error:(NSError **)error;
/// Nouvelle union entre deux personnes (le père et la mère selon leur sexe).
- (nullable NSString *)addSpouse:(NSString *)spouse toPerson:(NSString *)person error:(NSError **)error;
/// Ajoute un enfant à une union de la personne (`family`), ou à sa seule union, ou à une
/// nouvelle famille dont elle est parent.
- (BOOL)addChild:(NSString *)child toPerson:(NSString *)person family:(nullable NSString *)family error:(NSError **)error;
/// Ajoute un frère ou une sœur : enfant de la famille parentale principale de la personne
/// (créée sans parents si elle n'en a pas).
- (BOOL)addSibling:(NSString *)sibling toPerson:(NSString *)person error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
