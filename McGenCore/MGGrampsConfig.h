//
//  MGGrampsConfig.h
//  McGenCore
//
//  Lecture de la configuration utilisateur de Gramps (gramps.ini), partagée avec McGen.
//  Format : sections INI, valeurs au format littéral Python ('texte', 0, True, ['a', 'b']).
//  Une ligne « ;;clé=valeur » est une valeur par défaut commentée (non modifiée par l'utilisateur).
//  V1 : écriture d'une clé en ne modifiant que sa ligne (comme une édition à la main) ; le
//  reste du fichier est conservé tel quel.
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

#pragma mark Écriture

/// Écrit une clé dans le fichier (relu juste avant, s'il a changé) : seule sa ligne est modifiée
/// (ou ajoutée à sa place alphabétique, section créée au besoin), puis le fichier est remplacé
/// de façon atomique. Comme Gramps, une valeur égale à la valeur par défaut est écrite en
/// commentaire « ;; ». Valeurs : NSString, NSNumber (entier ou booléen), NSArray de chaînes.
- (BOOL)setConfigValue:(id)value forKey:(NSString *)key error:(NSError **)error;

/// Relit le fichier s'il a été modifié depuis la dernière lecture (Gramps ouvert en parallèle).
/// Renvoie YES si les valeurs ont changé.
- (BOOL)reloadIfChanged;

/// Texte INI où la clé vaut `literal` (avec « ;; » si `isDefault`), seule sa ligne changeant.
+ (NSString *)INIText:(NSString *)text bySettingKey:(NSString *)key literal:(NSString *)literal isDefault:(BOOL)isDefault;

/// Littéral Python (repr) d'une valeur : 'texte', 12, True, ['a', 'b'].
+ (nullable NSString *)pythonLiteralForValue:(id)value;

/// Analyse d'un littéral Python simple (chaîne, entier, réel, booléen, None, liste, tuple).
+ (nullable id)parsePythonLiteral:(NSString *)literal;

@end

NS_ASSUME_NONNULL_END
