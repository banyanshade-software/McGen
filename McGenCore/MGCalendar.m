//
//  MGCalendar.m
//  McGenCore
//
//  Portage de gramps/gen/lib/gcalendar.py. La division entière de Python (//) arrondit
//  vers -∞ : on utilise donc fdiv()/fmod_() et non les opérateurs C.
//

#import "MGCalendar.h"
#include <math.h>

static inline int64_t fdiv(int64_t a, int64_t b)
{
    int64_t q = a / b;
    if ((a % b != 0) && ((a < 0) != (b < 0))) q--;
    return q;
}

static inline int64_t fmod_(int64_t a, int64_t b)
{
    return a - fdiv(a, b) * b;
}

#pragma mark - Grégorien / julien

static const int64_t GRG_SDN_OFFSET = 32045;
static const int64_t GRG_DAYS_PER_5_MONTHS = 153;
static const int64_t GRG_DAYS_PER_4_YEARS = 1461;
static const int64_t GRG_DAYS_PER_400_YEARS = 146097;
static const int64_t JLN_SDN_OFFSET = 32083;
static const int64_t JLN_DAYS_PER_5_MONTHS = 153;
static const int64_t JLN_DAYS_PER_4_YEARS = 1461;

int64_t MGGregorianSDN(int64_t year, int64_t month, int64_t day)
{
    year += (year < 0) ? 4801 : 4800;
    if (month > 2) {
        month -= 3;
    } else {
        month += 9;
        year -= 1;
    }
    return fdiv(fdiv(year, 100) * GRG_DAYS_PER_400_YEARS, 4)
         + fdiv(fmod_(year, 100) * GRG_DAYS_PER_4_YEARS, 4)
         + fdiv(month * GRG_DAYS_PER_5_MONTHS + 2, 5)
         + day
         - GRG_SDN_OFFSET;
}

int64_t MGJulianSDN(int64_t year, int64_t month, int64_t day)
{
    year += (year < 0) ? 4801 : 4800;
    if (month > 2) {
        month -= 3;
    } else {
        month += 9;
        year -= 1;
    }
    return fdiv(year * JLN_DAYS_PER_4_YEARS, 4)
         + fdiv(month * JLN_DAYS_PER_5_MONTHS + 2, 5)
         + day
         - JLN_SDN_OFFSET;
}

void MGGregorianYMD(int64_t sdn, int64_t *outYear, int64_t *outMonth, int64_t *outDay)
{
    // gregorian_ymd() de Gramps
    int64_t temp = (sdn + GRG_SDN_OFFSET) * 4 - 1;
    int64_t century = fdiv(temp, GRG_DAYS_PER_400_YEARS);
    temp = fdiv(fmod_(temp, GRG_DAYS_PER_400_YEARS), 4) * 4 + 3;
    int64_t year = century * 100 + fdiv(temp, GRG_DAYS_PER_4_YEARS);
    int64_t dayOfYear = fdiv(fmod_(temp, GRG_DAYS_PER_4_YEARS), 4) + 1;
    temp = dayOfYear * 5 - 3;
    int64_t month = fdiv(temp, GRG_DAYS_PER_5_MONTHS);
    int64_t day = fdiv(fmod_(temp, GRG_DAYS_PER_5_MONTHS), 5) + 1;
    if (month < 10) {
        month += 3;
    } else {
        year += 1;
        month -= 9;
    }
    year -= 4800;
    if (year <= 0) year -= 1;
    if (outYear) *outYear = year;
    if (outMonth) *outMonth = month;
    if (outDay) *outDay = day;
}

#pragma mark - Hébreu

static const int64_t HBR_HALAKIM_PER_HOUR = 1080;
static const int64_t HBR_HALAKIM_PER_DAY = 25920;
static const int64_t HBR_HALAKIM_PER_LUNAR_CYCLE = 29 * 25920 + 13753;
static const int64_t HBR_HALAKIM_PER_METONIC_CYCLE = (29 * 25920 + 13753) * (12 * 19 + 7);
static const int64_t HBR_SDN_OFFSET = 347997;
static const int64_t HBR_NEW_MOON_OF_CREATION = 31524;
static const int64_t HBR_NOON = 18 * 1080;
static const int64_t HBR_AM3_11_20 = (9 * 1080) + 204;
static const int64_t HBR_AM9_32_43 = (15 * 1080) + 589;
static const int64_t HBR_SUNDAY = 0, HBR_MONDAY = 1, HBR_TUESDAY = 2, HBR_WEDNESDAY = 3, HBR_FRIDAY = 5;

static const int HBR_MONTHS_PER_YEAR[19] = {12, 12, 13, 12, 12, 13, 12, 13, 12, 12, 13, 12, 12, 13, 12, 12, 13, 12, 13};
static const int HBR_YEAR_OFFSET[19] = {0, 12, 24, 37, 49, 61, 74, 86, 99, 111, 123, 136, 148, 160, 173, 185, 197, 210, 222};

static int64_t tishri1(int64_t metonicYear, int64_t moladDay, int64_t moladHalakim)
{
    int64_t t1 = moladDay;
    int64_t dow = fmod_(t1, 7);
    BOOL leapYear = (metonicYear == 2 || metonicYear == 5 || metonicYear == 7 || metonicYear == 10 ||
                     metonicYear == 13 || metonicYear == 16 || metonicYear == 18);
    BOOL lastWasLeapYear = (metonicYear == 3 || metonicYear == 6 || metonicYear == 8 || metonicYear == 11 ||
                            metonicYear == 14 || metonicYear == 17 || metonicYear == 0);
    if ((moladHalakim >= HBR_NOON)
        || (!leapYear && dow == HBR_TUESDAY && moladHalakim >= HBR_AM3_11_20)
        || (lastWasLeapYear && dow == HBR_MONDAY && moladHalakim >= HBR_AM9_32_43)) {
        t1 += 1;
        dow += 1;
        if (dow == 7) dow = 0;
    }
    if (dow == HBR_WEDNESDAY || dow == HBR_FRIDAY || dow == HBR_SUNDAY) {
        t1 += 1;
    }
    return t1;
}

static void moladOfMetonicCycle(int64_t metonicCycle, int64_t *moladDay, int64_t *moladHalakim)
{
    int64_t r1 = HBR_NEW_MOON_OF_CREATION;
    r1 = r1 + (metonicCycle * (HBR_HALAKIM_PER_METONIC_CYCLE & 0xFFFF));
    int64_t r2 = r1 >> 16;
    r2 = r2 + (metonicCycle * ((HBR_HALAKIM_PER_METONIC_CYCLE >> 16) & 0xFFFF));
    int64_t d2 = fdiv(r2, HBR_HALAKIM_PER_DAY);
    r2 -= d2 * HBR_HALAKIM_PER_DAY;
    r1 = (r2 << 16) | (r1 & 0xFFFF);
    int64_t d1 = fdiv(r1, HBR_HALAKIM_PER_DAY);
    r1 -= d1 * HBR_HALAKIM_PER_DAY;
    *moladDay = (d2 << 16) | d1;
    *moladHalakim = r1;
}

/// _start_of_year() : retourne tishri1, et en sortie metonicYear, moladDay, moladHalakim.
static int64_t startOfYear(int64_t year, int64_t *outMetonicYear, int64_t *outMoladDay, int64_t *outMoladHalakim)
{
    int64_t metonicCycle = fdiv(year - 1, 19);
    int64_t metonicYear = fmod_(year - 1, 19);
    int64_t moladDay, moladHalakim;
    moladOfMetonicCycle(metonicCycle, &moladDay, &moladHalakim);
    moladHalakim = moladHalakim + (HBR_HALAKIM_PER_LUNAR_CYCLE * HBR_YEAR_OFFSET[metonicYear]);
    moladDay = moladDay + fdiv(moladHalakim, HBR_HALAKIM_PER_DAY);
    moladHalakim = fmod_(moladHalakim, HBR_HALAKIM_PER_DAY);
    int64_t t1 = tishri1(metonicYear, moladDay, moladHalakim);
    if (outMetonicYear) *outMetonicYear = metonicYear;
    if (outMoladDay) *outMoladDay = moladDay;
    if (outMoladHalakim) *outMoladHalakim = moladHalakim;
    return t1;
}

int64_t MGHebrewSDN(int64_t year, int64_t month, int64_t day)
{
    int64_t sdn;
    if (month == 1 || month == 2) {
        int64_t t1 = startOfYear(year, NULL, NULL, NULL);
        sdn = (month == 1) ? t1 + day - 1 : t1 + day + 29;
    } else if (month == 3) {
        int64_t metonicYear, moladDay, moladHalakim;
        int64_t t1 = startOfYear(year, &metonicYear, &moladDay, &moladHalakim);
        moladHalakim = moladHalakim + (HBR_HALAKIM_PER_LUNAR_CYCLE * HBR_MONTHS_PER_YEAR[metonicYear]);
        moladDay = moladDay + fdiv(moladHalakim, HBR_HALAKIM_PER_DAY);
        moladHalakim = fmod_(moladHalakim, HBR_HALAKIM_PER_DAY);
        int64_t t1After = tishri1(fmod_(metonicYear + 1, 19), moladDay, moladHalakim);
        int64_t yearLength = t1After - t1;
        sdn = (yearLength == 355 || yearLength == 385) ? t1 + day + 59 : t1 + day + 58;
    } else if (month == 4 || month == 5 || month == 6) {
        int64_t t1After = startOfYear(year + 1, NULL, NULL, NULL);
        int64_t lengthOfAdar1and2 = (HBR_MONTHS_PER_YEAR[fmod_(year - 1, 19)] == 12) ? 29 : 59;
        if (month == 4) {
            sdn = t1After + day - lengthOfAdar1and2 - 237;
        } else if (month == 5) {
            sdn = t1After + day - lengthOfAdar1and2 - 208;
        } else {
            sdn = t1After + day - lengthOfAdar1and2 - 178;
        }
    } else {
        int64_t t1After = startOfYear(year + 1, NULL, NULL, NULL);
        switch (month) {
            case 7: sdn = t1After + day - 207; break;
            case 8: sdn = t1After + day - 178; break;
            case 9: sdn = t1After + day - 148; break;
            case 10: sdn = t1After + day - 119; break;
            case 11: sdn = t1After + day - 89; break;
            case 12: sdn = t1After + day - 60; break;
            case 13: sdn = t1After + day - 30; break;
            default: return 0;
        }
    }
    (void)HBR_HALAKIM_PER_HOUR;
    return sdn + HBR_SDN_OFFSET;
}

#pragma mark - Républicain, persan, islamique, suédois

static const int64_t FR_SDN_OFFSET = 2375474;
static const int64_t FR_DAYS_PER_4_YEARS = 1461;
static const int64_t FR_DAYS_PER_MONTH = 30;
static const double PRS_EPOCH = 1948320.5;
static const double ISM_EPOCH = 1948439.5;

int64_t MGFrenchSDN(int64_t year, int64_t month, int64_t day)
{
    return fdiv(year * FR_DAYS_PER_4_YEARS, 4) + (month - 1) * FR_DAYS_PER_MONTH + day + FR_SDN_OFFSET;
}

int64_t MGPersianSDN(int64_t year, int64_t month, int64_t day)
{
    int64_t epbase = (year >= 0) ? year - 474 : year - 473;
    int64_t epyear = 474 + fmod_(epbase, 2820);
    int64_t v1 = (month <= 7) ? (month - 1) * 31 : ((month - 1) * 30) + 6;
    int64_t v2 = fdiv((epyear * 682) - 110, 2816);
    int64_t v3 = (epyear - 1) * 365 + day;
    int64_t v4 = fdiv(epbase, 2820) * 1029983;
    return (int64_t)ceil((double)(v1 + v2 + v3 + v4) + PRS_EPOCH - 1);
}

int64_t MGIslamicSDN(int64_t year, int64_t month, int64_t day)
{
    double v1 = ceil(29.5 * (double)(month - 1));
    int64_t v2 = (year - 1) * 354;
    int64_t v3 = fdiv(3 + (11 * year), 30);
    return (int64_t)ceil(((double)day + v1 + (double)v2 + (double)v3 + ISM_EPOCH) - 1);
}

static BOOL ymdLE(int64_t y1, int64_t m1, int64_t d1, int64_t y2, int64_t m2, int64_t d2)
{
    if (y1 != y2) return y1 < y2;
    if (m1 != m2) return m1 < m2;
    return d1 <= d2;
}

int64_t MGSwedishSDN(int64_t year, int64_t month, int64_t day)
{
    if (ymdLE(1700, 3, 1, year, month, day) && ymdLE(year, month, day, 1712, 2, 30)) {
        return MGJulianSDN(year, month, day) - 1;
    }
    if (ymdLE(1753, 3, 1, year, month, day)) {
        return MGGregorianSDN(year, month, day);
    }
    return MGJulianSDN(year, month, day);
}

int64_t MGCalendarSDN(MGCalendarType calendar, int64_t year, int64_t month, int64_t day)
{
    switch (calendar) {
        case MGCalendarGregorian: return MGGregorianSDN(year, month, day);
        case MGCalendarJulian: return MGJulianSDN(year, month, day);
        case MGCalendarHebrew: return MGHebrewSDN(year, month, day);
        case MGCalendarFrench: return MGFrenchSDN(year, month, day);
        case MGCalendarPersian: return MGPersianSDN(year, month, day);
        case MGCalendarIslamic: return MGIslamicSDN(year, month, day);
        case MGCalendarSwedish: return MGSwedishSDN(year, month, day);
    }
    return 0;
}
