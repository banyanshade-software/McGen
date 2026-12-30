//
//  MGGrampsSchema.h
//  McGenCore
//
//  Ce que Gramps dérive de chaque objet primaire quand il l'enregistre (specs détaillées §4.1) :
//  - les colonnes secondaires de sa table (champs simples du JSON, plus given_name / surname
//    pour une personne et enclosed_by pour un lieu — DBAPI._update_secondary_values) ;
//  - les références vers d'autres objets primaires, pour la table `reference`
//    (get_referenced_handles_recursively), y compris les liens « gramps:// » des notes.
//  Vérifié contre les bases produites par Gramps lui-même.
//

#import <Foundation/Foundation.h>
#import "MGModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGGrampsSchema : NSObject

/// Nom de table d'un type d'objet (« person », « family »…) et nom de classe Gramps (« Person »…).
+ (NSString *)tableForKind:(MGObjectKind)kind;
+ (NSString *)classNameForKind:(MGObjectKind)kind;
+ (MGObjectKind)kindForClassName:(NSString *)className;

/// Colonnes secondaires (hors handle et json_data), dans l'ordre de la table.
+ (NSArray<NSString *> *)secondaryColumnsForKind:(MGObjectKind)kind;

/// Valeurs des colonnes secondaires pour ce JSON (booléens en entiers, NSNull pour null).
+ (NSDictionary<NSString *, id> *)secondaryValuesForKind:(MGObjectKind)kind json:(NSDictionary *)json;

/// Références de l'objet : ensemble de paires @[classe Gramps, handle], sans doublon.
+ (NSSet<NSArray<NSString *> *> *)referencesOfJSON:(NSDictionary *)json;

@end

NS_ASSUME_NONNULL_END
