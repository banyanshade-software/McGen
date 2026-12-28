//
//  MGCalendar.h
//  McGenCore
//
//  Conversions calendrier → numéro de jour (SDN, jour julien), portées à l'identique
//  depuis gramps/gen/lib/gcalendar.py (Gramps 6.0.8). Elles servent au calcul de
//  Date.sortval, qui doit être identique à celui de Gramps.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Calendriers de Gramps (valeur de Date.calendar).
typedef NS_ENUM(NSInteger, MGCalendarType) {
    MGCalendarGregorian = 0,
    MGCalendarJulian = 1,
    MGCalendarHebrew = 2,
    MGCalendarFrench = 3,     ///< républicain
    MGCalendarPersian = 4,
    MGCalendarIslamic = 5,
    MGCalendarSwedish = 6,
};

FOUNDATION_EXPORT int64_t MGGregorianSDN(int64_t year, int64_t month, int64_t day);
FOUNDATION_EXPORT int64_t MGJulianSDN(int64_t year, int64_t month, int64_t day);
FOUNDATION_EXPORT int64_t MGHebrewSDN(int64_t year, int64_t month, int64_t day);
FOUNDATION_EXPORT int64_t MGFrenchSDN(int64_t year, int64_t month, int64_t day);
FOUNDATION_EXPORT int64_t MGPersianSDN(int64_t year, int64_t month, int64_t day);
FOUNDATION_EXPORT int64_t MGIslamicSDN(int64_t year, int64_t month, int64_t day);
FOUNDATION_EXPORT int64_t MGSwedishSDN(int64_t year, int64_t month, int64_t day);

/// Conversion dans le calendrier indiqué (0 si calendrier inconnu).
FOUNDATION_EXPORT int64_t MGCalendarSDN(MGCalendarType calendar, int64_t year, int64_t month, int64_t day);

/// Conversion inverse SDN → date grégorienne.
FOUNDATION_EXPORT void MGGregorianYMD(int64_t sdn, int64_t *year, int64_t *month, int64_t *day);

NS_ASSUME_NONNULL_END
