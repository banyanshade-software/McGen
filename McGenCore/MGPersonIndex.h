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

typedef NS_ENUM(NSInteger, MGLivingFilter) {
    MGLivingAny = 0,
    MGLivingAlive,
    MGLivingDeceased,
};

/// Filtres simples de la liste (étiquette, sexe, vivant ou décédé).
@interface MGPersonFilter : NSObject <NSCopying>
/// Sexe (MGGender), -1 : tous.
@property (nonatomic) NSInteger gender;
/// Étiquette (handle de Tag), nil : toutes.
@property (nonatomic, copy, nullable) NSString *tagHandle;
@property (nonatomic) MGLivingFilter living;
/// Année de référence pour « vivant » (année en cours par défaut).
@property (nonatomic) NSInteger currentYear;
@property (nonatomic, readonly) BOOL isEmpty;
/// Décédée : un événement de décès, ou née il y a plus de 110 ans (âge maximal par défaut de
/// Gramps, MAX_AGE_PROB_ALIVE) ; sans aucune date, la personne est comptée comme vivante.
- (BOOL)isDeceased:(MGPersonSummary *)person;
- (BOOL)matches:(MGPersonSummary *)person;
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

/// Comme groupsMatchingQuery:, réduit aux personnes qui passent le filtre (nil : aucun).
- (NSArray<MGPersonGroup *> *)groupsMatchingQuery:(nullable NSString *)query filter:(nullable MGPersonFilter *)filter;

@end

NS_ASSUME_NONNULL_END
