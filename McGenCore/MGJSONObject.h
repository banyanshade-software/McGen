//
//  MGJSONObject.h
//  McGenCore
//
//  Enveloppe d'un dictionnaire JSON Gramps. Les accesseurs typés lisent (et, en V1,
//  écriront) directement dans ce dictionnaire : toutes les clés que McGen ne connaît pas
//  sont donc conservées telles quelles lors d'une réécriture.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGJSONObject : NSObject

/// Le dictionnaire JSON complet d'origine (conteneurs mutables).
@property (nonatomic, readonly) NSMutableDictionary<NSString *, id> *json;

/// Le dictionnaire est utilisé tel quel s'il est mutable, sinon copié en profondeur en mutable.
- (instancetype)initWithJSON:(NSDictionary<NSString *, id> *)json NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Valeur de "_class" (ex. "Person", "EventRef").
@property (nonatomic, readonly, nullable) NSString *grampsClass;

// Accès typés tolérants : une valeur absente ou d'un autre type donne la valeur par défaut.
- (nullable NSString *)stringForKey:(NSString *)key;
- (NSInteger)integerForKey:(NSString *)key;
- (BOOL)boolForKey:(NSString *)key;
- (nullable NSDictionary *)dictionaryForKey:(NSString *)key;
- (NSArray *)arrayForKey:(NSString *)key;
/// Tableau de chaînes (listes de handles).
- (NSArray<NSString *> *)stringArrayForKey:(NSString *)key;
/// Tableau d'objets enveloppés dans la classe indiquée (sous-classe de MGJSONObject).
- (NSArray *)objectsOfClass:(Class)cls forKey:(NSString *)key;
/// Objet enveloppé dans la classe indiquée, ou nil si la clé est absente.
- (nullable id)objectOfClass:(Class)cls forKey:(NSString *)key;

/// Sérialisation JSON (UTF-8, sans échappement des caractères non ASCII).
- (nullable NSData *)JSONDataWithError:(NSError **)error;

/// Copie profonde mutable d'un objet JSON (dictionnaire, tableau ou scalaire).
+ (id)mutableDeepCopyOfJSON:(id)json;

@end

NS_ASSUME_NONNULL_END
