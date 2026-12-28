//
//  MGGrampsConfig.h
//  McGenCore
//
//  Lecture de la configuration utilisateur de Gramps (gramps.ini), partagée avec McGen.
//  Format : sections INI, valeurs au format littéral Python ('texte', 0, True, ['a', 'b']).
//  Une ligne « ;;clé=valeur » est une valeur par défaut commentée (non modifiée par l'utilisateur).
//  V0 : lecture seule.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGGrampsConfig : NSObject

/// Répertoire de données de Gramps : $GRAMPSHOME/gramps si GRAMPSHOME est défini,
/// sinon ~/Library/Application Support/gramps.
+ (NSURL *)grampsUserDataURL;

/// Fichier gramps.ini de Gramps 6 (gramps60, à défaut le plus récent gramps6x).
+ (nullable NSURL *)defaultConfigURL;

/// Configuration lue depuis l'emplacement par défaut (valeurs par défaut si le fichier est absent).
+ (instancetype)defaultConfig;

- (instancetype)initWithContentsOfURL:(nullable NSURL *)url;
- (instancetype)initWithString:(NSString *)iniText;

@property (nonatomic, readonly, nullable) NSURL *URL;

/// Valeur d'une clé « section.nom » (ex. « preferences.iprefix ») : valeur effective,
/// sinon valeur par défaut commentée du fichier, sinon valeur par défaut connue de McGen.
- (nullable id)valueForConfigKey:(NSString *)key;
- (nullable NSString *)stringForConfigKey:(NSString *)key;
- (NSInteger)integerForConfigKey:(NSString *)key;
- (BOOL)boolForConfigKey:(NSString *)key;
/// Vrai si l'utilisateur a modifié la clé (ligne non commentée).
- (BOOL)isUserSetConfigKey:(NSString *)key;

// Raccourcis
/// Répertoire des bases (database.path).
@property (nonatomic, readonly) NSURL *databaseDirectoryURL;
@property (nonatomic, readonly) NSString *personIDPrefix;   ///< preferences.iprefix
@property (nonatomic, readonly) NSInteger nameFormat;       ///< preferences.name-format
@property (nonatomic, readonly) NSInteger dateFormat;       ///< preferences.date-format

/// Analyse d'un littéral Python simple (chaîne, entier, réel, booléen, None, liste, tuple).
+ (nullable id)parsePythonLiteral:(NSString *)literal;

@end

NS_ASSUME_NONNULL_END
