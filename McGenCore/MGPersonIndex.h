//
//  MGPersonIndex.h
//  McGenCore
//
//  Index des personnes (specs détaillées §6.7) : groupes par patronyme (ordre alphabétique
//  de la langue), personnes triées par prénoms puis date de naissance ; recherche incrémentale
//  en mémoire, insensible à la casse et aux accents, sur patronyme, prénoms, identifiant et
//  année (« Testard Anatole 1907 », « i0001 », « brosse »).
//

#import <Foundation/Foundation.h>
#import "MGGrampsDatabase.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGPersonGroup : NSObject
/// Patronyme tel qu'affiché (en majuscules), « (sans nom) » pour les personnes sans patronyme.
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) NSArray<MGPersonSummary *> *persons;
/// Nombre de personnes de ce patronyme dans toute la base (même si le groupe est filtré).
@property (nonatomic, readonly) NSUInteger totalCount;
@end

@interface MGPersonIndex : NSObject

- (instancetype)initWithSummaries:(NSArray<MGPersonSummary *> *)summaries NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Tous les groupes.
@property (nonatomic, readonly) NSArray<MGPersonGroup *> *groups;
/// Toutes les personnes, dans l'ordre de l'index.
@property (nonatomic, readonly) NSArray<MGPersonSummary *> *orderedPersons;
@property (nonatomic, readonly) NSUInteger count;

/// Groupes réduits aux personnes qui correspondent à la requête (tous si elle est vide).
/// Chaque mot doit correspondre : début d'un mot du nom ou des prénoms, début de l'identifiant,
/// ou année de naissance ou de décès (mot de 3 ou 4 chiffres).
- (NSArray<MGPersonGroup *> *)groupsMatchingQuery:(nullable NSString *)query;

/// Texte replié pour la recherche : minuscules, sans accents, ligatures développées.
+ (NSString *)foldedString:(NSString *)string;

@end

NS_ASSUME_NONNULL_END
