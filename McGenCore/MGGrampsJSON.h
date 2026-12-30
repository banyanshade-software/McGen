//
//  MGGrampsJSON.h
//  McGenCore
//
//  JSON exactement comme Gramps l'écrit (orjson) : compact, UTF-8 sans échappement des
//  caractères non ASCII, clés de chaque objet dans l'ordre de sa classe Gramps (modèles
//  exportés par Gramps : Fixtures/make-templates.sh), réels au plus court. Modèles d'objets
//  vides pour créer des objets identiques à ceux de Gramps.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGGrampsJSON : NSObject

/// Chaîne JSON d'un objet (dictionnaires, tableaux, chaînes, nombres, booléens, NSNull).
+ (NSString *)stringWithObject:(id)object;

/// Analyse d'une chaîne JSON (conteneurs mutables).
+ (nullable id)objectWithString:(NSString *)string;

/// Objet vide d'une classe Gramps (« Person », « EventRef », « Date »…), mutable en profondeur.
+ (NSMutableDictionary *)templateForClass:(NSString *)className;

/// Ordre des clés d'une classe Gramps.
+ (nullable NSArray<NSString *> *)keysForClass:(NSString *)className;

/// Valeur par défaut d'un type Gramps (« EventType » → 0…) ; −1 si inconnu.
+ (NSInteger)defaultValueForType:(NSString *)typeClass;

@end

NS_ASSUME_NONNULL_END
