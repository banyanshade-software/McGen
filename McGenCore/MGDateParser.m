//
//  MGDateParser.m
//  McGenCore
//

#import "MGDateParser.h"
#import "MGGrampsJSON.h"

typedef struct { NSInteger day, month, year; } MGYMD;

static NSRegularExpression *Regex(NSString *pattern)
{
    return [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
}

static NSString *Group(NSTextCheckingResult *m, NSUInteger i, NSString *s)
{
    NSRange r = [m rangeAtIndex:i];
    return r.location == NSNotFound ? nil : [s substringWithRange:r];
}

static NSTextCheckingResult *Match(NSRegularExpression *re, NSString *s)
{
    return [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
}

@implementation MGDateParser

#pragma mark Tables

/// Mois grégoriens et juliens : noms français, abréviations et formes anciennes acceptées par Gramps.
+ (NSDictionary<NSString *, NSNumber *> *)months
{
    static NSDictionary *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *t = [NSMutableDictionary dictionary];
        NSArray *names = @[@[@"janvier", @"janv"], @[@"février", @"févr", @"fév", @"fevrier", @"fevr", @"fev"], @[@"mars"],
                           @[@"avril", @"avr"], @[@"mai"], @[@"juin"], @[@"juillet", @"juil"], @[@"août", @"aout"],
                           @[@"septembre", @"sept", @"7bre", @"7bris", @"septembris", @"september"],
                           @[@"octobre", @"oct", @"8bre", @"8bris", @"octobris", @"october"],
                           @[@"novembre", @"nov", @"9bre", @"9bris", @"novembris", @"november"],
                           @[@"décembre", @"déc", @"decembre", @"dec", @"10bre", @"10bris", @"xbre", @"xbris", @"decembris", @"december"]];
        for (NSUInteger i = 0; i < names.count; i++) for (NSString *n in names[i]) t[n] = @(i + 1);
        NSDictionary *latin = @{@"januaris": @1, @"januarii": @1, @"januarius": @1, @"februaris": @2, @"februarii": @2, @"februarius": @2,
                                @"martii": @3, @"martius": @3, @"aprilis": @4, @"maius": @5, @"maii": @5, @"junius": @6, @"junii": @6,
                                @"julius": @7, @"julii": @7, @"augustus": @8, @"augusti": @8};
        [t addEntriesFromDictionary:latin];
        table = t;
    });
    return table;
}

/// Mois du calendrier républicain (13 = jours complémentaires).
+ (NSDictionary<NSString *, NSNumber *> *)republicanMonths
{
    static NSDictionary *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *names = @[@[@"vendémiaire", @"vendemiaire"], @[@"brumaire"], @[@"frimaire"], @[@"nivôse", @"nivose"],
                           @[@"pluviôse", @"pluviose"], @[@"ventôse", @"ventose"], @[@"germinal"], @[@"floréal", @"floreal"],
                           @[@"prairial"], @[@"messidor"], @[@"thermidor"], @[@"fructidor"],
                           @[@"jours complémentaires", @"jours complementaires", @"complémentaire", @"sansculottides", @"extra"]];
        NSMutableDictionary *t = [NSMutableDictionary dictionary];
        for (NSUInteger i = 0; i < names.count; i++) for (NSString *n in names[i]) t[n] = @(i + 1);
        table = t;
    });
    return table;
}

static NSInteger RomanValue(NSString *s)
{
    NSDictionary *v = @{@"I": @1, @"V": @5, @"X": @10, @"L": @50, @"C": @100};
    NSString *u = s.uppercaseString;
    NSInteger total = 0;
    for (NSUInteger i = 0; i < u.length; i++) {
        NSInteger cur = [v[[u substringWithRange:NSMakeRange(i, 1)]] integerValue];
        if (!cur) return 0;
        NSInteger next = i + 1 < u.length ? [v[[u substringWithRange:NSMakeRange(i + 1, 1)]] integerValue] : 0;
        total += cur < next ? -cur : cur;
    }
    return total;
}

#pragma mark Validité

+ (BOOL)isValidDay:(NSInteger)day month:(NSInteger)month year:(NSInteger)year calendar:(MGCalendarType)calendar
{
    if (year < 0 || month < 0 || day < 0) return NO;
    if (day > 0 && month == 0) return NO;
    if (calendar == MGCalendarFrench) {
        if (month > 13) return NO;
        if (day == 0 || month == 0) return YES;
        return day <= (month == 13 ? 6 : 30);
    }
    if (month > 12) return NO;
    if (day == 0) return YES;
    static const NSInteger lengths[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    NSInteger max = lengths[month - 1];
    if (month == 2) {
        BOOL leap = calendar == MGCalendarJulian ? (year % 4 == 0)
                                                 : ((year % 4 == 0 && year % 100 != 0) || year % 400 == 0);
        if (leap) max = 29;
    }
    return day <= max;
}

#pragma mark Construction

+ (NSMutableDictionary *)dateJSONWithCalendar:(MGCalendarType)calendar modifier:(MGDateModifier)modifier
                                      quality:(MGDateQuality)quality day:(NSInteger)day month:(NSInteger)month year:(NSInteger)year
                                      stopDay:(NSInteger)stopDay stopMonth:(NSInteger)stopMonth stopYear:(NSInteger)stopYear
                                         text:(NSString *)text
{
    NSMutableDictionary *d = [MGGrampsJSON templateForClass:@"Date"];
    d[@"calendar"] = @(calendar);
    d[@"modifier"] = @(modifier);
    d[@"quality"] = @(quality);
    d[@"text"] = text ?: @"";
    d[@"newyear"] = @0;
    if (modifier == MGDateModifierTextOnly) {
        d[@"calendar"] = @0;
        d[@"quality"] = @0;
        d[@"dateval"] = [NSMutableArray arrayWithArray:@[@0, @0, @0, @NO]];
        d[@"sortval"] = @0;
        return d;
    }
    NSMutableArray *val = [NSMutableArray arrayWithArray:@[@(day), @(month), @(year), @NO]];
    if (modifier == MGDateModifierRange || modifier == MGDateModifierSpan) [val addObjectsFromArray:@[@(stopDay), @(stopMonth), @(stopYear), @NO]];
    d[@"dateval"] = val;
    d[@"sortval"] = @([MGDate sortValueForCalendar:calendar year:year month:month day:day]);
    return d;
}

static NSMutableDictionary *TextOnly(NSString *text)
{
    return [MGDateParser dateJSONWithCalendar:MGCalendarGregorian modifier:MGDateModifierTextOnly quality:MGDateQualityNone
                                          day:0 month:0 year:0 stopDay:0 stopMonth:0 stopYear:0 text:text];
}

#pragma mark Analyse

/// Une date simple (« 14 mai 1907 », « 1907-05-14 », « 14/05/1907 », « 12 thermidor an IV »).
/// `calendar` : imposé (`explicit`) ou déduit des noms de mois républicains.
+ (BOOL)parseSubdate:(NSString *)s calendar:(MGCalendarType *)calendar explicit:(BOOL)explicit into:(MGYMD *)out
{
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!s.length) return NO;
    static NSRegularExpression *iso, *numeric, *text;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        iso = Regex(@"^(\\d+)-(\\d+)(?:-(\\d+))?$");
        numeric = Regex(@"^(?:(\\d+)[/.])?\\s*(?:(\\d+)[/.])?\\s*(\\d+)$");
        text = Regex(@"^(?:(\\d+)(?:er)?\\.?\\s+)?(jours compl[ée]mentaires|[\\p{L}0-9]+)\\.?\\s*(?:an\\s+([IVXLC]+|\\d+)|(\\d+))?$");
    });
    MGYMD r = {0, 0, 0};
    NSTextCheckingResult *m;
    if ((m = Match(iso, s))) {
        r.year = Group(m, 1, s).integerValue;
        r.month = Group(m, 2, s).integerValue;
        r.day = Group(m, 3, s).integerValue;
    } else if ((m = Match(numeric, s))) {
        NSString *a = Group(m, 1, s), *b = Group(m, 2, s);
        r.year = Group(m, 3, s).integerValue;
        if (a && b) { r.day = a.integerValue; r.month = b.integerValue; }
        else if (a || b) r.month = (a ?: b).integerValue;
    } else if ((m = Match(text, s))) {
        NSString *name = Group(m, 2, s).lowercaseString;
        if ([name hasSuffix:@"."]) name = [name substringToIndex:name.length - 1];
        NSNumber *month = [self months][name];
        NSNumber *republican = [self republicanMonths][name];
        NSString *an = Group(m, 3, s), *year = Group(m, 4, s);
        if (republican && (!explicit || *calendar == MGCalendarFrench)) {
            *calendar = MGCalendarFrench;
            r.month = republican.integerValue;
        } else if (month && !(explicit && *calendar == MGCalendarFrench)) {
            if (an) return NO;
            r.month = month.integerValue;
        } else {
            return NO;
        }
        if (an) r.year = [an rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound ? an.integerValue : RomanValue(an);
        else if (year) r.year = year.integerValue;
        else return NO;   // « 14 mai » : sans année, texte seul (comme Gramps)
        r.day = Group(m, 1, s).integerValue;
    } else {
        return NO;
    }
    if (r.year <= 0 || ![self isValidDay:r.day month:r.month year:r.year calendar:*calendar]) return NO;
    *out = r;
    return YES;
}

+ (NSMutableDictionary *)dateJSONFromString:(NSString *)input
{
    NSString *text = [input ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!text.length) return [MGGrampsJSON templateForClass:@"Date"];
    static NSRegularExpression *calRe, *qualRe, *spanRe, *rangeRe, *modRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        calRe = Regex(@"^(.*?)\\s*\\(([^)]+)\\)\\s*$");
        qualRe = Regex(@"^(estimée|estimé|est\\.|est|calculée|calculé|calc\\.|calc|comptée|compté|compt\\.|compt)\\s+(.+)$");
        spanRe = Regex(@"^de\\s+(.+)\\s+à\\s+(.+)$");
        rangeRe = Regex(@"^(?:entre|ent\\.|ent)\\s+(.+)\\s+et\\s+(.+)$");
        modRe = Regex(@"^(?:(avant|av\\.|après|ap\\.|ap|environ|env\\.|env|circa|ca\\.|ca|c\\.|vers|de|à|depuis|jusqu'à|jusqu’à|jusqu'au|jusqu’au)\\s+|(~)\\s*)(.+)$");
    });
    MGCalendarType calendar = MGCalendarGregorian;
    BOOL explicit = NO;
    MGDateQuality quality = MGDateQualityNone;
    NSString *s = text;
    NSTextCheckingResult *m;
    if ((m = Match(calRe, s))) {
        NSDictionary *calendars = @{@"julien": @(MGCalendarJulian), @"grégorien": @(MGCalendarGregorian), @"gregorien": @(MGCalendarGregorian),
                                    @"révolutionnaire": @(MGCalendarFrench), @"revolutionnaire": @(MGCalendarFrench),
                                    @"républicain": @(MGCalendarFrench), @"republicain": @(MGCalendarFrench), @"r": @(MGCalendarFrench)};
        NSNumber *c = calendars[Group(m, 2, s).lowercaseString];
        if (!c) return TextOnly(text);
        calendar = c.integerValue;
        explicit = YES;
        s = Group(m, 1, s);
    }
    if ((m = Match(qualRe, s))) {
        NSString *q = Group(m, 1, s).lowercaseString;
        quality = [q hasPrefix:@"est"] ? MGDateQualityEstimated : MGDateQualityCalculated;
        s = Group(m, 2, s);
    }
    MGYMD a, b;
    for (NSRegularExpression *re in @[spanRe, rangeRe]) {
        if (!(m = Match(re, s))) continue;
        MGCalendarType c1 = calendar, c2 = calendar;
        if ([self parseSubdate:Group(m, 1, s) calendar:&c1 explicit:explicit into:&a]
            && [self parseSubdate:Group(m, 2, s) calendar:&c2 explicit:explicit into:&b] && c1 == c2) {
            return [self dateJSONWithCalendar:c1 modifier:(re == spanRe ? MGDateModifierSpan : MGDateModifierRange) quality:quality
                                          day:a.day month:a.month year:a.year stopDay:b.day stopMonth:b.month stopYear:b.year text:text];
        }
        if (re == rangeRe) return TextOnly(text);
    }
    MGDateModifier modifier = MGDateModifierNone;
    if ((m = Match(modRe, s))) {
        NSString *word = (Group(m, 1, s) ?: Group(m, 2, s)).lowercaseString;
        NSDictionary *mods = @{@"avant": @(MGDateModifierBefore), @"av.": @(MGDateModifierBefore),
                               @"après": @(MGDateModifierAfter), @"ap.": @(MGDateModifierAfter), @"ap": @(MGDateModifierAfter),
                               @"de": @(MGDateModifierFrom), @"depuis": @(MGDateModifierFrom),
                               @"à": @(MGDateModifierTo), @"jusqu'à": @(MGDateModifierTo), @"jusqu’à": @(MGDateModifierTo),
                               @"jusqu'au": @(MGDateModifierTo), @"jusqu’au": @(MGDateModifierTo)};
        modifier = mods[word] ? [mods[word] integerValue] : MGDateModifierAbout;
        s = Group(m, 3, s);
    }
    if (![self parseSubdate:s calendar:&calendar explicit:explicit into:&a]) return TextOnly(text);
    return [self dateJSONWithCalendar:calendar modifier:modifier quality:quality day:a.day month:a.month year:a.year
                              stopDay:0 stopMonth:0 stopYear:0 text:text];
}

@end
