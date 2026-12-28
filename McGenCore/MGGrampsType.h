//
//  MGGrampsType.h
//  McGenCore
//
//  Type énuméré Gramps : {"_class": "EventType", "value": 12, "string": ""}.
//  La valeur 0 (personnalisé) porte son libellé dans "string".
//

#import "MGJSONObject.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGGrampsType : MGJSONObject

@property (nonatomic, readonly) NSInteger value;
/// Libellé personnalisé (valeur 0), sinon chaîne vide.
@property (nonatomic, readonly) NSString *customString;
@property (nonatomic, readonly) BOOL isCustom;

/// Libellé français : libellé personnalisé, ou traduction Gramps de la valeur.
@property (nonatomic, readonly) NSString *localizedName;
/// Libellé anglais de Gramps (celui de l'export XML), ou libellé personnalisé.
@property (nonatomic, readonly) NSString *englishName;

/// Libellés d'une valeur pour une classe Gramps donnée (nil si inconnue).
+ (nullable NSString *)localizedNameForValue:(NSInteger)value grampsClass:(NSString *)grampsClass;
+ (nullable NSString *)englishNameForValue:(NSInteger)value grampsClass:(NSString *)grampsClass;

@end

NS_ASSUME_NONNULL_END
