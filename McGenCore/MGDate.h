//
//  MGDate.h
//  McGenCore
//
//  Date Gramps : {"_class": "Date", "calendar", "modifier", "quality",
//  "dateval": [j, m, a, approx] ou [j1, m1, a1, approx1, j2, m2, a2, approx2],
//  "text", "sortval", "newyear", "format"}.
//

#import "MGJSONObject.h"
#import "MGCalendar.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MGDateModifier) {
    MGDateModifierNone = 0,
    MGDateModifierBefore = 1,
    MGDateModifierAfter = 2,
    MGDateModifierAbout = 3,
    MGDateModifierRange = 4,     ///< entre … et …
    MGDateModifierSpan = 5,      ///< de … à …
    MGDateModifierTextOnly = 6,
    MGDateModifierFrom = 7,
    MGDateModifierTo = 8,
};

typedef NS_OPTIONS(NSInteger, MGDateQuality) {
    MGDateQualityNone = 0,
    MGDateQualityEstimated = 1,
    MGDateQualityCalculated = 2,
};

@interface MGDate : MGJSONObject

@property (nonatomic, readonly) MGCalendarType calendar;
@property (nonatomic, readonly) MGDateModifier modifier;
@property (nonatomic, readonly) MGDateQuality quality;
@property (nonatomic, readonly) NSString *text;
/// Valeur de tri enregistrée par Gramps (jour julien, 0 si date vide).
@property (nonatomic, readonly) int64_t sortValue;

// Première date (0 = composante inconnue).
@property (nonatomic, readonly) NSInteger day;
@property (nonatomic, readonly) NSInteger month;
@property (nonatomic, readonly) NSInteger year;
// Seconde date (intervalles : modifier Range ou Span).
@property (nonatomic, readonly) NSInteger stopDay;
@property (nonatomic, readonly) NSInteger stopMonth;
@property (nonatomic, readonly) NSInteger stopYear;
@property (nonatomic, readonly) BOOL isCompound;
/// Année « double » (1700/01) : 4ᵉ et 8ᵉ éléments de dateval.
@property (nonatomic, readonly) BOOL slash;
@property (nonatomic, readonly) BOOL stopSlash;
/// Début d'année : 0 (1er janvier), 1 (1er mars), 2 (25 mars), 3 (1er sept.), ou
/// tableau [mois, jour] ; tel qu'enregistré par Gramps.
@property (nonatomic, readonly) id newYear;

/// Vrai si la date ne porte aucune information (ni date, ni texte).
@property (nonatomic, readonly) BOOL isEmpty;

/// Valeur de tri recalculée comme Gramps (Date._calc_sort_value).
@property (nonatomic, readonly) int64_t computedSortValue;
+ (int64_t)sortValueForCalendar:(MGCalendarType)calendar year:(NSInteger)year month:(NSInteger)month day:(NSInteger)day;

/// Année grégorienne de la date (pour les affichages courts : « 1882–1956 »), 0 si inconnue.
@property (nonatomic, readonly) NSInteger gregorianYear;

/// Affichage en français : « 14 mai 1907 », « vers 1975 », « entre 1910 et 1912 »,
/// « 12 thermidor an IV (républicain) »…
@property (nonatomic, readonly) NSString *localizedString;

@end

NS_ASSUME_NONNULL_END
