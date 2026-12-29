//
//  MGDisplayFormatter.h
//  McGenCore
//
//  Affichage des dates, noms et lieux exactement comme Gramps 6 en français, selon les
//  préférences partagées (gramps.ini) et les formats de noms de la base :
//   - dates : DateDisplayFR (gramps/gen/datehandler/_date_fr.py et _datedisplay.py),
//     formats 0 à 8 de « preferences.date-format » ;
//   - noms : NameDisplay (gramps/gen/display/name.py), formats standard et personnalisés
//     (metadata « name_formats »), « display_as » de chaque nom ;
//   - lieux : PlaceDisplay (gramps/gen/display/place.py), « place-auto », « place-format »
//     et place_formats.xml.
//  La concordance est vérifiée par les tests contre les textes produits par Gramps lui-même
//  (Fixtures/expected, générés par Fixtures/make-expected.sh).
//

#import <Foundation/Foundation.h>
#import "MGModel.h"

NS_ASSUME_NONNULL_BEGIN

@class MGGrampsDatabase, MGGrampsConfig;

/// Formats de noms standard de Gramps (gramps.gen.lib.Name).
typedef NS_ENUM(NSInteger, MGNameFormat) {
    MGNameFormatDefault = 0,          ///< format choisi dans les préférences
    MGNameFormatSurnameGiven = 1,     ///< « Nom, Prénom Suffixe »
    MGNameFormatGivenSurname = 2,     ///< « Prénom Nom Suffixe »
    MGNameFormatPatronymic = 3,       ///< obsolète (inactif)
    MGNameFormatGiven = 4,            ///< « Prénom »
    MGNameFormatMainSurnames = 5,     ///< « Noms principaux, Prénom Patronyme Suffixe Préfixe »
};

/// Format d'affichage de lieux (place_formats.xml de Gramps).
@interface MGPlaceFormat : NSObject
@property (nonatomic, copy) NSString *name;
/// Niveaux, ex. « : » (tous), « 0:2 », « p », « p:-1 »…
@property (nonatomic, copy) NSString *levels;
@property (nonatomic, copy) NSString *language;
/// 0 = aucun, 1 = « numéro rue », 2 = « rue numéro ».
@property (nonatomic) NSInteger street;
@property (nonatomic) BOOL reverse;
+ (instancetype)fullFormat;
@end

@interface MGDisplayFormatter : NSObject

/// Formateur réglé comme Gramps : préférences de `config` (nil = valeurs par défaut de Gramps),
/// formats de noms personnalisés de `database`, et place_formats.xml à côté de gramps.ini.
- (instancetype)initWithConfig:(nullable MGGrampsConfig *)config database:(nullable MGGrampsDatabase *)database;

@property (nonatomic, weak, nullable) MGGrampsDatabase *database;

#pragma mark Dates

/// « preferences.date-format » : 0 = AAAA-MM-JJ (ISO, défaut de Gramps), 1 = JJ/MM/AAAA,
/// 2 = Jour Mois Année, 3 = Jour MOI Année, 4 = Jour. Mois Année, 5 = Jour. MOI Année,
/// 6 = Mois Jour, Année, 7 = MOI Jour, Année, 8 = JJ/MM/AAAA avec zéros.
@property (nonatomic) NSInteger dateFormat;
/// Libellés des formats, dans la langue de Gramps (fr).
@property (class, nonatomic, readonly) NSArray<NSString *> *dateFormatNames;

- (NSString *)stringFromDate:(nullable MGDate *)date;
- (NSString *)stringFromDate:(nullable MGDate *)date format:(NSInteger)format;

#pragma mark Noms

/// « preferences.name-format » (0 vaut 1, comme dans Gramps).
@property (nonatomic) NSInteger nameFormat;
/// « preferences.patronimic-surname ».
@property (nonatomic) BOOL patronymicAsSurname;
/// Numéros des formats actifs : standard (1, 2, 4, 5), puis personnalisés (négatifs).
@property (nonatomic, readonly) NSArray<NSNumber *> *nameFormatNumbers;
- (nullable NSString *)titleOfNameFormat:(NSInteger)number;
/// Ajoute ou remplace un format personnalisé (numéro négatif).
- (void)setCustomNameFormat:(NSInteger)number title:(NSString *)title formatString:(NSString *)formatString active:(BOOL)active;

/// Nom affiché (format propre au nom, sinon format par défaut) : NameDisplay.display_name.
- (NSString *)displayName:(nullable MGName *)name;
/// Nom dans un format donné : NameDisplay.display_format.
- (NSString *)displayName:(nullable MGName *)name format:(NSInteger)format;
/// Nom de tri : NameDisplay.sorted_name.
- (NSString *)sortName:(nullable MGName *)name;
/// Nom principal de la personne.
- (NSString *)displayPerson:(nullable MGPerson *)person;
/// Nom construit d'après une chaîne de format Gramps (« Given SURNAME », « %l, %f »…).
- (NSString *)formatName:(nullable MGName *)name withFormatString:(NSString *)formatString;

#pragma mark Lieux

/// « preferences.place-auto » : titre construit d'après la hiérarchie (sinon titre saisi).
@property (nonatomic) BOOL placeAuto;
/// « preferences.place-format » : index dans placeFormats.
@property (nonatomic) NSInteger placeFormat;
@property (nonatomic, copy) NSArray<MGPlaceFormat *> *placeFormats;

/// Lieu tel que l'affiche Gramps pour une date (nil = date la plus récente des noms du lieu).
- (NSString *)displayPlace:(nullable MGPlace *)place date:(nullable MGDate *)date;
/// Lieu d'un événement (à la date de l'événement).
- (NSString *)displayPlaceOfEvent:(nullable MGEvent *)event;

/// Lit place_formats.xml ; nil si le fichier est absent ou illisible.
+ (nullable NSArray<MGPlaceFormat *> *)placeFormatsFromURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
