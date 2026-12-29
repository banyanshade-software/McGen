//
//  MGDate.m
//  McGenCore
//

#import "MGDate.h"

@implementation MGDate

- (MGCalendarType)calendar { return (MGCalendarType)[self integerForKey:@"calendar"]; }
- (MGDateModifier)modifier { return (MGDateModifier)[self integerForKey:@"modifier"]; }
- (MGDateQuality)quality { return (MGDateQuality)[self integerForKey:@"quality"]; }
- (NSString *)text { return [self stringForKey:@"text"] ?: @""; }

- (int64_t)sortValue
{
    id v = self.json[@"sortval"];
    return [v isKindOfClass:[NSNumber class]] ? [v longLongValue] : 0;
}

- (NSInteger)datevalAtIndex:(NSUInteger)index
{
    NSArray *dv = [self arrayForKey:@"dateval"];
    if (index >= dv.count) return 0;
    id v = dv[index];
    return [v isKindOfClass:[NSNumber class]] ? [v integerValue] : 0;
}

- (NSInteger)day { return [self datevalAtIndex:0]; }
- (NSInteger)month { return [self datevalAtIndex:1]; }
- (NSInteger)year { return [self datevalAtIndex:2]; }
- (NSInteger)stopDay { return [self datevalAtIndex:4]; }
- (NSInteger)stopMonth { return [self datevalAtIndex:5]; }
- (NSInteger)stopYear { return [self datevalAtIndex:6]; }

- (BOOL)slash { return [self datevalAtIndex:3] != 0; }
- (BOOL)stopSlash { return [self datevalAtIndex:7] != 0; }

- (id)newYear
{
    id v = self.json[@"newyear"];
    return ([v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSArray class]]) ? v : @0;
}

- (BOOL)isCompound
{
    return self.modifier == MGDateModifierRange || self.modifier == MGDateModifierSpan;
}

- (BOOL)isEmpty
{
    return self.day == 0 && self.month == 0 && self.year == 0 && self.text.length == 0;
}

+ (int64_t)sortValueForCalendar:(MGCalendarType)calendar year:(NSInteger)year month:(NSInteger)month day:(NSInteger)day
{
    if (year == 0 && month == 0 && day == 0) return 0;
    // Date._zero_adjust_ymd
    if (year == 0) year = 1;
    if (month < 1) month = 1;
    if (day < 1) day = 1;
    return MGCalendarSDN(calendar, year, month, day);
}

- (int64_t)computedSortValue
{
    return [MGDate sortValueForCalendar:self.calendar year:self.year month:self.month day:self.day];
}

- (NSInteger)gregorianYear
{
    if (self.year == 0) return 0;
    if (self.calendar == MGCalendarGregorian) return self.year;
    int64_t sdn = self.sortValue ?: self.computedSortValue;
    if (sdn == 0) return 0;
    int64_t y, m, d;
    MGGregorianYMD(sdn, &y, &m, &d);
    return (NSInteger)y;
}

#pragma mark - Affichage

static NSString *RomanNumeral(NSInteger n)
{
    if (n <= 0 || n > 3999) return [NSString stringWithFormat:@"%ld", (long)n];
    static const int values[] = {1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1};
    static NSString *const symbols[] = {@"M", @"CM", @"D", @"CD", @"C", @"XC", @"L", @"XL", @"X", @"IX", @"V", @"IV", @"I"};
    NSMutableString *s = [NSMutableString string];
    for (int i = 0; i < 13; i++) {
        while (n >= values[i]) {
            [s appendString:symbols[i]];
            n -= values[i];
        }
    }
    return s;
}

- (NSString *)monthName:(NSInteger)month
{
    static NSArray *gregorian, *french, *hebrew, *islamic, *persian;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gregorian = @[@"janvier", @"février", @"mars", @"avril", @"mai", @"juin", @"juillet",
                      @"août", @"septembre", @"octobre", @"novembre", @"décembre"];
        french = @[@"vendémiaire", @"brumaire", @"frimaire", @"nivôse", @"pluviôse", @"ventôse",
                   @"germinal", @"floréal", @"prairial", @"messidor", @"thermidor", @"fructidor",
                   @"jours complémentaires"];
        hebrew = @[@"Tishri", @"Heshvan", @"Kislev", @"Tevet", @"Shevat", @"AdarI", @"AdarII",
                   @"Nisan", @"Iyyar", @"Sivan", @"Tammuz", @"Av", @"Elul"];
        islamic = @[@"Muharram", @"Safar", @"Rabi`al-Awwal", @"Rabi`ath-Thani", @"Jumada l-Ula",
                    @"Jumada t-Tania", @"Rajab", @"Sha`ban", @"Ramadan", @"Shawwal", @"Dhu l-Qa`da",
                    @"Dhu l-Hijja"];
        persian = @[@"Farvardin", @"Ordibehesht", @"Khordad", @"Tir", @"Mordad", @"Shahrivar",
                    @"Mehr", @"Aban", @"Azar", @"Dey", @"Bahman", @"Esfand"];
    });
    NSArray *names;
    switch (self.calendar) {
        case MGCalendarFrench: names = french; break;
        case MGCalendarHebrew: names = hebrew; break;
        case MGCalendarIslamic: names = islamic; break;
        case MGCalendarPersian: names = persian; break;
        default: names = gregorian; break;
    }
    if (month < 1 || month > (NSInteger)names.count) return [NSString stringWithFormat:@"%ld", (long)month];
    return names[month - 1];
}

- (NSString *)formatDay:(NSInteger)day month:(NSInteger)month year:(NSInteger)year
{
    NSMutableArray *parts = [NSMutableArray array];
    if (day > 0) [parts addObject:(day == 1 ? @"1er" : [NSString stringWithFormat:@"%ld", (long)day])];
    if (month > 0) [parts addObject:[self monthName:month]];
    if (year != 0) {
        if (self.calendar == MGCalendarFrench) {
            [parts addObject:[@"an " stringByAppendingString:RomanNumeral(year)]];
        } else if (year < 0) {
            [parts addObject:[NSString stringWithFormat:@"%ld av. J.-C.", (long)-year]];
        } else {
            [parts addObject:[NSString stringWithFormat:@"%ld", (long)year]];
        }
    }
    return [parts componentsJoinedByString:@" "];
}

- (NSString *)localizedString
{
    if (self.modifier == MGDateModifierTextOnly) return self.text;
    if (self.isEmpty) return @"";

    NSString *first = [self formatDay:self.day month:self.month year:self.year];
    NSString *result;
    BOOL hasDay = self.day > 0;
    switch (self.modifier) {
        case MGDateModifierBefore: result = [NSString stringWithFormat:@"avant %@%@", hasDay ? @"le " : @"", first]; break;
        case MGDateModifierAfter: result = [NSString stringWithFormat:@"après %@%@", hasDay ? @"le " : @"", first]; break;
        case MGDateModifierAbout: result = [@"vers " stringByAppendingString:first]; break;
        case MGDateModifierFrom: result = [NSString stringWithFormat:@"depuis %@%@", hasDay ? @"le " : @"", first]; break;
        case MGDateModifierTo: result = [NSString stringWithFormat:@"jusqu'%@%@", hasDay ? @"au " : @"à ", first]; break;
        case MGDateModifierRange: {
            NSString *second = [self formatDay:self.stopDay month:self.stopMonth year:self.stopYear];
            result = [NSString stringWithFormat:@"entre %@ et %@", first, second];
            break;
        }
        case MGDateModifierSpan: {
            NSString *second = [self formatDay:self.stopDay month:self.stopMonth year:self.stopYear];
            result = [NSString stringWithFormat:@"de %@ à %@", first, second];
            break;
        }
        default: result = first; break;
    }

    if (self.quality & MGDateQualityEstimated) result = [result stringByAppendingString:@" (estimée)"];
    else if (self.quality & MGDateQualityCalculated) result = [result stringByAppendingString:@" (calculée)"];

    static NSString *const calendarNames[] = {nil, @"julien", @"hébreu", @"républicain", @"persan", @"islamique", @"suédois"};
    NSInteger cal = self.calendar;
    if (cal > 0 && cal <= 6) result = [result stringByAppendingFormat:@" (%@)", calendarNames[cal]];
    return result;
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<MGDate %@ sortval=%lld>", self.localizedString, self.sortValue];
}

@end
