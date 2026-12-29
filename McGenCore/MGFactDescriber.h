//
//  MGFactDescriber.h
//  McGenCore
//
//  Libellés français de la fiche personne : titre d'un fait (« Mariage », « Mariage (témoin) »,
//  « Décès de son fils »), âge à un événement, liens de parenté (« demi-sœur », « adoptée »).
//

#import <Foundation/Foundation.h>
#import "MGFactService.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGFactDescriber : NSObject

/// Titre du fait vu depuis la personne. `relativeGender` : sexe du proche (faits de contexte).
+ (NSString *)titleForFact:(MGFact *)fact relativeGender:(MGGender)relativeGender;

/// « son fils », « sa fille », « son enfant », « son père », « sa mère », « son époux »,
/// « son épouse », « son conjoint ».
+ (NSString *)possessiveForRelative:(MGRelative)relative gender:(MGGender)gender;

/// Âge entre deux dates : « 67 ans », « 1 an », « 8 mois », « environ 67 ans » si l'une des
/// dates est imprécise ; nil si incalculable ou négatif.
+ (nullable NSString *)ageFromDate:(nullable MGDate *)birth toDate:(nullable MGDate *)date;

/// « frère », « sœur », « demi-frère », « demi-sœur » (« frère ou sœur » si sexe inconnu).
+ (NSString *)siblingLabelForGender:(MGGender)gender half:(BOOL)half;

/// Filiation à afficher entre parenthèses (« adopté », « adoptée »…), nil pour une naissance.
+ (nullable NSString *)filiationLabel:(nullable MGGrampsType *)relation gender:(MGGender)gender;

/// « Homme », « Femme », « Autre », « Sexe inconnu ».
+ (NSString *)genderLabel:(MGGender)gender;

/// « Époux », « Épouse », « Conjoint ».
+ (NSString *)spouseLabelForGender:(MGGender)gender;

/// Confiance d'une citation (0–4) : « très faible » … « très élevée ».
+ (NSString *)confidenceLabel:(NSInteger)confidence;

@end

NS_ASSUME_NONNULL_END
