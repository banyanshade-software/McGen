//
//  MGDisplayFormatter.m
//  McGenCore
//
//  Portage fidèle du code d'affichage de Gramps 6.0 (voir l'en-tête). Les chaînes françaises
//  viennent du catalogue de Gramps (gramps.mo), telles que Gramps les utilise : elles sont
//  vérifiées par MGDisplayFormatterTests contre Fixtures/expected/*.json.
//

#import "MGDisplayFormatter.h"
#import "MGGrampsDatabase.h"
#import "MGGrampsConfig.h"
#import "MGCalendar.h"

#pragma mark - Chaînes de Gramps (fr)

static NSArray<NSString *> *LongMonths(void)
{
    return @[@"", @"janvier", @"février", @"mars", @"avril", @"mai", @"juin", @"juillet",
             @"août", @"septembre", @"octobre", @"novembre", @"décembre"];
}

static NSArray<NSString *> *ShortMonths(void)
{
    return @[@"", @"janv", @"févr", @"mars", @"avril", @"mai", @"juin", @"juil",
             @"août", @"sept", @"oct", @"nov", @"déc"];
}

static NSArray<NSString *> *FrenchMonths(void)
{
    return @[@"", @"Vendémiaire", @"Brumaire", @"Frimaire", @"Nivôse", @"Pluviôse", @"Ventôse",
             @"Germinal", @"Floréal", @"Prairial", @"Messidor", @"Thermidor", @"Fructidor", @"Sansculottides"];
}

static NSArray<NSString *> *HebrewMonths(void)
{
    return @[@"", @"Tishri", @"Heshvan", @"Kislev", @"Tevet", @"Shevat", @"Adar I", @"Adar II",
             @"Nissan", @"Iyar", @"Sivan", @"Tammouz", @"Av", @"Eloul"];
}

static NSArray<NSString *> *PersianMonths(void)
{
    return @[@"", @"Farvardin", @"Ordibehešt", @"Khordâd", @"Tir", @"Mordâd", @"Šahrivar",
             @"Mehr", @"Âbân", @"Âzar", @"Dey", @"Bahman", @"Esfand"];
}

static NSArray<NSString *> *IslamicMonths(void)
{
    return @[@"", @"Mouharram", @"Safar", @"Rabî`al-awwal", @"Rabi`a ath-thani", @"joumada al oula",
             @"Joumada ath-thania", @"Rajab", @"Chaabane", @"Ramadan", @"Chawwal", @"Dhou al qi`da",
             @"Dhou al hijja"];
}

static NSString *const BCEFormat = @"%@ avant le calendrier";
static NSString *const DHFormat = @"%d/%m/%Y";   // format numérique de la locale fr

static NSString *ModifierString(MGDateModifier m)
{
    switch (m) {
        case MGDateModifierBefore: return @"avant ";
        case MGDateModifierAfter: return @"après ";
        case MGDateModifierAbout: return @"vers ";
        case MGDateModifierFrom: return @"de ";
        case MGDateModifierTo: return @"à ";
        default: return @"";
    }
}

static NSString *QualifierString(MGDateQuality q)
{
    switch (q) {
        case MGDateQualityEstimated: return @"estimée ";
        case MGDateQualityCalculated: return @"calculée ";
        default: return @"";
    }
}

static NSString *CalendarName(MGCalendarType c)
{
    NSArray *names = @[@"", @"Julien", @"Hébraïque", @"Républicain", @"Persan", @"Hégirien", @"Suédois"];
    return (c >= 0 && (NSUInteger)c < names.count) ? names[c] : @"";
}

#pragma mark - Dates

typedef struct { NSInteger day, month, year; BOOL slash; } MGDateVal;

static NSString *Int(NSInteger v) { return [NSString stringWithFormat:@"%ld", (long)v]; }

static NSString *MonthName(NSArray<NSString *> *months, NSInteger m)
{
    return (m >= 0 && (NSUInteger)m < months.count) ? months[m] : @"";
}

/// DateDisplay._slash_year
static NSString *SlashYear(NSInteger val, BOOL slash)
{
    if (val < 0) val = -val;
    if (!slash) return Int(val);
    NSInteger prev = val - 1;
    // Python : (val - 1) % 100 == 99 ; val ≥ 1 ici.
    if (prev % 100 == 99) return [NSString stringWithFormat:@"%ld/%ld", (long)prev, (long)(val % 1000)];
    if (prev % 10 == 9) return [NSString stringWithFormat:@"%ld/%ld", (long)prev, (long)(val % 100)];
    return [NSString stringWithFormat:@"%ld/%ld", (long)prev, (long)(val % 10)];
}

static NSString *BCE(NSString *value) { return [NSString stringWithFormat:BCEFormat, value]; }

/// DateDisplay.display_iso
static NSString *DisplayISO(MGDateVal dv)
{
    NSString *year = SlashYear(dv.year, dv.slash);
    NSString *value;
    if (dv.day == 0 && dv.month == 0) value = year;
    else if (dv.day == 0) value = [NSString stringWithFormat:@"%@-%02ld", year, (long)dv.month];
    else value = [NSString stringWithFormat:@"%@-%02ld-%02ld", year, (long)dv.month, (long)dv.day];
    return dv.year < 0 ? BCE(value) : value;
}

static NSString *Pad2(NSInteger v) { return [NSString stringWithFormat:@"%02ld", (long)v]; }

/// DateDisplayFR._display_gregorian
static NSString *DisplayGregorianFR(MGDateVal dv, NSInteger format)
{
    NSString *year = SlashYear(dv.year, dv.slash);
    NSArray *lm = LongMonths(), *sm = ShortMonths();
    NSString *value;
    switch (format) {
        case 0:
            return DisplayISO(dv);
        case 1:
            if (dv.year < 0 || dv.slash) return DisplayISO(dv);
            if (dv.day == 0 && dv.month == 0) {
                value = Int(dv.year);
            } else {
                value = [DHFormat stringByReplacingOccurrencesOfString:@"%m" withString:Int(dv.month)];
                value = [value stringByReplacingOccurrencesOfString:@"%d" withString:Int(dv.day)];
                value = [value stringByReplacingOccurrencesOfString:@"%Y" withString:Int(dv.year)];
            }
            break;
        case 2: case 3: case 4: case 5: {
            NSArray *months = (format == 2 || format == 4) ? lm : sm;
            if (dv.day == 0) {
                value = dv.month == 0 ? year : [NSString stringWithFormat:@"%@ %@", MonthName(months, dv.month), year];
            } else {
                NSString *fmt = format <= 3 ? @"%ld %@ %@" : @"%ld. %@ %@";
                value = [NSString stringWithFormat:fmt, (long)dv.day, MonthName(months, dv.month), year];
            }
            break;
        }
        case 6: case 7: {
            NSArray *months = format == 6 ? lm : sm;
            if (dv.day == 0) {
                value = dv.month == 0 ? year : [NSString stringWithFormat:@"%@ %@", MonthName(months, dv.month), year];
            } else {
                value = [NSString stringWithFormat:@"%@ %ld, %@", MonthName(months, dv.month), (long)dv.day, year];
            }
            break;
        }
        case 8:
            if (dv.year < 0 || dv.slash) return DisplayISO(dv);
            if (dv.day == 0 && dv.month == 0) {
                value = Int(dv.year);
            } else {
                value = [DHFormat stringByReplacingOccurrencesOfString:@"%m" withString:Pad2(dv.month)];
                value = [value stringByReplacingOccurrencesOfString:@"%d" withString:Pad2(dv.day)];
                value = [value stringByReplacingOccurrencesOfString:@"%Y" withString:Int(dv.year)];
            }
            break;
        default:
            return DisplayISO(dv);
    }
    return dv.year < 0 ? BCE(value) : value;
}

/// DateDisplay.dd_dformat01
static NSString *DFormat01(MGDateVal dv)
{
    if (dv.slash) return DisplayISO(dv);
    if (dv.day == 0 && dv.month == 0) return Int(dv.year);
    NSString *value = [DHFormat stringByReplacingOccurrencesOfString:@"%m" withString:Int(dv.month)];
    if (dv.day == 0) {
        NSRange r = [value rangeOfString:@"%d"];
        if (r.location != NSNotFound) {
            if (value.length == r.location + 2) {   // séparateur à gauche du jour
                if (r.location > 0) value = [value stringByReplacingOccurrencesOfString:[value substringWithRange:NSMakeRange(r.location - 1, 3)] withString:@""];
            } else {                                // séparateur à droite du jour
                value = [value stringByReplacingOccurrencesOfString:[value substringWithRange:NSMakeRange(r.location, 3)] withString:@""];
            }
        }
    }
    value = [value stringByReplacingOccurrencesOfString:@"%d" withString:Int(dv.day)];
    value = [value stringByReplacingOccurrencesOfString:@"%Y" withString:Int(labs(dv.year))];
    return [value stringByReplacingOccurrencesOfString:@"-" withString:@"/"];
}

/// DateDisplay._display_calendar (julien, suédois, républicain, hébreu, persan, musulman).
static NSString *DisplayCalendar(MGDateVal dv, NSInteger format, NSArray *longMonths, NSArray *shortMonths)
{
    if (!shortMonths) shortMonths = longMonths;
    if (format == 0) return DisplayISO(dv);
    NSString *year = SlashYear(dv.year, dv.slash);
    NSString *value;
    if (format == 1) {
        value = DFormat01(dv);
    } else {
        BOOL dayFirst = format >= 4;
        NSArray *months = (format == 2 || format == 4) ? longMonths : shortMonths;
        if (dv.day == 0) {
            value = dv.month == 0 ? year : [NSString stringWithFormat:@"%@ %@", MonthName(months, dv.month), year];
        } else if (dv.month == 0) {
            value = DisplayISO(dv);
        } else if (dayFirst) {
            value = [NSString stringWithFormat:@"%ld %@ %@", (long)dv.day, MonthName(months, dv.month), year];
        } else {
            value = [NSString stringWithFormat:@"%@ %ld, %@", MonthName(months, dv.month), (long)dv.day, year];
        }
    }
    return dv.year < 0 ? BCE(value) : value;
}

static NSString *DisplayDateVal(MGDateVal dv, MGCalendarType calendar, NSInteger format)
{
    switch (calendar) {
        case MGCalendarGregorian: return DisplayGregorianFR(dv, format);
        case MGCalendarJulian:
        case MGCalendarSwedish: return DisplayCalendar(dv, format, LongMonths(), ShortMonths());
        case MGCalendarHebrew: return DisplayCalendar(dv, format, HebrewMonths(), nil);
        case MGCalendarFrench: return DisplayCalendar(dv, format, FrenchMonths(), nil);
        case MGCalendarPersian: return DisplayCalendar(dv, format, PersianMonths(), nil);
        case MGCalendarIslamic: return DisplayCalendar(dv, format, IslamicMonths(), nil);
    }
    return DisplayISO(dv);
}

/// DateDisplay.format_extras
static NSString *FormatExtras(MGCalendarType calendar, id newYear)
{
    NSString *scal = CalendarName(calendar);
    NSString *snewyear;
    if ([newYear isKindOfClass:[NSArray class]]) {
        NSArray *a = newYear;
        snewyear = [NSString stringWithFormat:@"%@-%@", a.count > 0 ? a[0] : @"", a.count > 1 ? a[1] : @""];
    } else {
        NSInteger ny = [newYear respondsToSelector:@selector(integerValue)] ? [newYear integerValue] : 0;
        NSArray *names = @[@"", @"Mar1", @"Mar25", @"Sep1"];
        snewyear = (ny >= 0 && (NSUInteger)ny < names.count) ? names[ny] : @"Err";
    }
    NSMutableArray *items = [NSMutableArray array];
    if (scal.length) [items addObject:scal];
    if (snewyear.length) [items addObject:snewyear];
    return items.count ? [NSString stringWithFormat:@" (%@)", [items componentsJoinedByString:@", "]] : @"";
}

#pragma mark - Noms

static NSString *const NameCodes[] = {
    @"t", @"f", @"l", @"s", @"c", @"x", @"i", @"m", @"0m", @"1m", @"2m",
    @"y", @"0y", @"1y", @"2y", @"o", @"r", @"p", @"q", @"n", @"g",
};
static const NSUInteger NameCodeCount = sizeof(NameCodes) / sizeof(NameCodes[0]);

/// Mots-clés anglais des codes (NameDisplay._gen_cooked_func).
static NSDictionary<NSString *, NSString *> *EnglishNameKeywords(void)
{
    return @{@"t": @"title", @"f": @"given", @"l": @"surname", @"s": @"suffix", @"c": @"call",
             @"x": @"common", @"i": @"initials", @"m": @"primary", @"0m": @"primary[pre]",
             @"1m": @"primary[sur]", @"2m": @"primary[con]", @"y": @"patronymic",
             @"0y": @"patronymic[pre]", @"1y": @"patronymic[sur]", @"2y": @"patronymic[con]",
             @"o": @"notpatronymic", @"r": @"rest", @"p": @"prefix", @"q": @"rawsurnames",
             @"n": @"nickname", @"g": @"familynick"};
}

/// Mêmes mots-clés traduits par Gramps (fr).
static NSDictionary<NSString *, NSString *> *FrenchNameKeywords(void)
{
    return @{@"t": @"titre", @"f": @"prénom", @"l": @"nom de famille", @"s": @"suffixe", @"c": @"usuel",
             @"x": @"courant", @"i": @"Initiales", @"m": @"principal", @"0m": @"principal[pre]",
             @"1m": @"principal[nom]", @"2m": @"principal[con]", @"y": @"patronyme",
             @"0y": @"patronyme[pre]", @"1y": @"patronyme[nom]", @"2y": @"patronyme[con]",
             @"o": @"paspatronyme", @"r": @"reste", @"p": @"préfixe", @"q": @"nomsdefamillebrut",
             @"n": @"surnom", @"g": @"nomdit"};
}

/// str.title() de Python : majuscule à chaque lettre qui suit un caractère sans casse.
static NSString *PythonTitle(NSString *s)
{
    NSMutableString *out = [NSMutableString stringWithCapacity:s.length];
    __block BOOL previousCased = NO;
    [s enumerateSubstringsInRange:NSMakeRange(0, s.length) options:NSStringEnumerationByComposedCharacterSequences
                       usingBlock:^(NSString *ch, NSRange r, NSRange er, BOOL *stop) {
        BOOL cased = ![ch.lowercaseString isEqualToString:ch.uppercaseString];
        [out appendString:cased ? (previousCased ? ch.lowercaseString : ch.uppercaseString) : ch];
        previousCased = cased;
    }];
    return out;
}

static NSArray<NSString *> *PythonSplit(NSString *s)
{
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *p in [s componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if (p.length) [parts addObject:p];
    }
    return parts;
}

static NSString *PythonStrip(NSString *s)
{
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *CollapseWhitespace(NSString *s) { return [PythonSplit(s) componentsJoinedByString:@" "]; }

/// display/name.py cleanup_name
static NSString *CleanupName(NSString *s)
{
    NSArray *parts = PythonSplit(s);
    if (!parts.count) return @"";
    NSMutableString *result = [parts[0] mutableCopy];
    for (NSUInteger i = 1; i < parts.count; i++) {
        NSString *v = parts[i];
        if ([v isEqualToString:@","] || [v isEqualToString:@";"] || [v isEqualToString:@":"]
            || [v isEqualToString:@"،"] || [v isEqualToString:@"؛"]) {
            [result appendString:v];
        } else {
            [result appendFormat:@" %@", v];
        }
    }
    return result;
}

static NSString *Str(NSDictionary *d, NSString *key)
{
    id v = d[key];
    return [v isKindOfClass:[NSString class]] ? v : @"";
}

static NSInteger OriginValue(NSDictionary *surname)
{
    id o = surname[@"origintype"];
    if ([o isKindOfClass:[NSDictionary class]]) {
        id v = o[@"value"];
        return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 1;
    }
    return 1;
}

static BOOL IsPatroMatro(NSDictionary *surname)
{
    NSInteger v = OriginValue(surname);
    return v == 5 || v == 6;   // NameOriginType.PATRONYMIC, MATRONYMIC
}

static BOOL IsPrimary(NSDictionary *surname)
{
    id v = surname[@"primary"];
    return [v respondsToSelector:@selector(boolValue)] && [v boolValue];
}

/// display/name.py __format_raw_surname
static NSString *FormatRawSurname(NSDictionary *s)
{
    NSMutableString *result = [Str(s, @"prefix") mutableCopy];
    if (result.length) [result appendString:@" "];
    [result appendString:Str(s, @"surname")];
    NSString *connector = Str(s, @"connector");
    if (result.length && ![connector isEqualToString:@"-"]) [result appendFormat:@" %@ ", connector];
    else [result appendString:connector];
    return result;
}

@interface MGNameFormatEntry : NSObject
@property (nonatomic) NSInteger number;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *formatString;
@property (nonatomic) BOOL active;
@end
@implementation MGNameFormatEntry
@end

#pragma mark - Lieux

@implementation MGPlaceFormat

+ (instancetype)fullFormat
{
    MGPlaceFormat *f = [[MGPlaceFormat alloc] init];
    f.name = @"Complet";
    f.levels = @":";
    f.language = @"";
    return f;
}

@end

/// Date minimale pour les comparaisons de lieux : la seule valeur utile est le sortval.
static BOOL DateJSONIsEmpty(NSDictionary *date)
{
    if (![date isKindOfClass:[NSDictionary class]]) return YES;
    MGDate *d = [[MGDate alloc] initWithJSON:date];
    if (d.modifier == MGDateModifierTextOnly) return d.text.length == 0;
    return d.day == 0 && d.month == 0 && d.year == 0 && !d.slash
        && d.stopDay == 0 && d.stopMonth == 0 && d.stopYear == 0;
}

/// Valeur de tri de la fin d'une date composée (Date.get_start_stop_range) : mois et jour
/// inconnus remplacés par la fin de l'année ou du mois.
static int64_t StopSortValue(MGDate *d)
{
    NSInteger y = d.stopYear, m = d.stopMonth, day = d.stopDay;
    if (y == 0 && m == 0 && day == 0) return d.sortValue;
    if (m == 0) m = 12;
    if (day == 0) return MGCalendarSDN(d.calendar, m == 12 ? y + 1 : y, m == 12 ? 1 : m + 1, 1) - 1;
    return MGCalendarSDN(d.calendar, y, m, day);
}

/// Date.match_exact : `sortValue` (la date de l'événement) correspond-elle à `other` ?
static BOOL MatchExact(int64_t sortValue, NSDictionary *otherJSON)
{
    MGDate *other = [[MGDate alloc] initWithJSON:otherJSON];
    switch (other.modifier) {
        case MGDateModifierNone: return other.sortValue == sortValue;
        case MGDateModifierBefore:
        case MGDateModifierTo: return other.sortValue > sortValue;
        case MGDateModifierAfter:
        case MGDateModifierFrom: return other.sortValue < sortValue;
        case MGDateModifierRange:
        case MGDateModifierSpan: return other.sortValue <= sortValue && sortValue <= StopSortValue(other);
        default: return NO;
    }
}

static NSArray<NSDictionary *> *AllPlaceNames(NSDictionary *place)
{
    NSMutableArray *names = [NSMutableArray array];
    if ([place[@"name"] isKindOfClass:[NSDictionary class]]) [names addObject:place[@"name"]];
    for (id n in ([place[@"alt_names"] isKindOfClass:[NSArray class]] ? place[@"alt_names"] : @[])) {
        if ([n isKindOfClass:[NSDictionary class]]) [names addObject:n];
    }
    return names;
}

static int64_t TodaySortValue(void)
{
    NSDateComponents *c = [[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian]
                           components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:[NSDate date]];
    return MGGregorianSDN(c.year, c.month, c.day);
}

/// location.py __get_latest_date (valeur de tri seulement).
static int64_t LatestDateSortValue(NSDictionary *place)
{
    BOOL found = NO;
    int64_t latest = 0;
    for (NSDictionary *pn in AllPlaceNames(place)) {
        NSDictionary *dj = pn[@"date"];
        MGDate *d = [dj isKindOfClass:[NSDictionary class]] ? [[MGDate alloc] initWithJSON:dj] : nil;
        if (!d || DateJSONIsEmpty(dj) || d.modifier == MGDateModifierFrom || d.modifier == MGDateModifierAfter) {
            return TodaySortValue();
        }
        int64_t v = d.isCompound ? StopSortValue(d) : d.sortValue;
        if (d.modifier == MGDateModifierTo || d.modifier == MGDateModifierBefore) {
            int64_t gy, gm, gd;   // date - 1 : un an plus tôt
            MGGregorianYMD(v, &gy, &gm, &gd);
            v = MGGregorianSDN(gy - 1, gm, gd);
        }
        if (!found || v > latest) latest = v;
        found = YES;
    }
    return latest;
}

#pragma mark - MGDisplayFormatter

@implementation MGDisplayFormatter {
    NSMutableDictionary<NSNumber *, MGNameFormatEntry *> *_nameFormats;
    NSRegularExpression *_namePattern;
    NSRegularExpression *_verbatimNamePattern;
    NSCache<NSString *, NSArray *> *_compiledFormats;
}

- (instancetype)init
{
    return [self initWithConfig:nil database:nil];
}

- (instancetype)initWithConfig:(MGGrampsConfig *)config database:(MGGrampsDatabase *)database
{
    self = [super init];
    if (self) {
        _database = database;
        _compiledFormats = [[NSCache alloc] init];
        _nameFormats = [NSMutableDictionary dictionary];
        [self addStandardNameFormats];

        MGGrampsConfig *c = config ?: [[MGGrampsConfig alloc] initWithString:@""];
        _dateFormat = [c integerForConfigKey:@"preferences.date-format"];
        _nameFormat = [c integerForConfigKey:@"preferences.name-format"];
        _patronymicAsSurname = [c boolForConfigKey:@"preferences.patronimic-surname"];
        _placeAuto = [c boolForConfigKey:@"preferences.place-auto"];
        _placeFormat = [c integerForConfigKey:@"preferences.place-format"];

        NSArray *loaded = nil;
        if (config.URL) {
            NSURL *xml = [[config.URL URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"place_formats.xml"];
            loaded = [MGDisplayFormatter placeFormatsFromURL:xml];
        }
        _placeFormats = loaded.count ? loaded : @[[MGPlaceFormat fullFormat]];

        for (id entry in ([[database metadataValueForKey:@"name_formats"] isKindOfClass:[NSArray class]]
                          ? [database metadataValueForKey:@"name_formats"] : @[])) {
            if (![entry isKindOfClass:[NSArray class]] || [entry count] < 4) continue;
            NSArray *e = entry;
            if (![e[0] respondsToSelector:@selector(integerValue)] || ![e[2] isKindOfClass:[NSString class]]) continue;
            [self setCustomNameFormat:[e[0] integerValue]
                                title:[e[1] isKindOfClass:[NSString class]] ? e[1] : @""
                         formatString:e[2]
                               active:[e[3] respondsToSelector:@selector(boolValue)] && [e[3] boolValue]];
        }
    }
    return self;
}

- (void)addStandardNameFormats
{
    NSArray *standard = @[
        @[@(MGNameFormatSurnameGiven), @"Nom, Prénom Suffixe", @"%l, %f %s", @YES],
        @[@(MGNameFormatGiven), @"Prénom", @"%f", @YES],
        @[@(MGNameFormatGivenSurname), @"Prénom Nom Suffixe", @"%f %l %s", @YES],
        @[@(MGNameFormatMainSurnames), @"Noms principaux, Prénom Patronyme Suffixe Préfixe", @"%1m %2m %o, %f %1y %s %0m", @YES],
        @[@(MGNameFormatPatronymic), @"Patronyme, Prénom", @"%y, %s %f", @NO],
    ];
    for (NSArray *s in standard) {
        MGNameFormatEntry *e = [[MGNameFormatEntry alloc] init];
        e.number = [s[0] integerValue];
        e.title = s[1];
        e.formatString = s[2];
        e.active = [s[3] boolValue];
        _nameFormats[s[0]] = e;
    }
}

#pragma mark Dates

+ (NSArray<NSString *> *)dateFormatNames
{
    return @[@"AAAA-MM-JJ (ISO)", @"Défaut système (J/M/A)", @"Jour Mois Année", @"Jour MOI Année",
             @"Jour. Mois Année", @"Jour. MOI Année", @"Mois Jour, Année", @"MOI Jour, Année", @"JJ/MM/AAAA"];
}

- (NSString *)stringFromDate:(MGDate *)date
{
    return [self stringFromDate:date format:self.dateFormat];
}

- (NSString *)stringFromDate:(MGDate *)date format:(NSInteger)format
{
    if (!date) return @"";
    if (date.modifier == MGDateModifierTextOnly) return date.text;
    MGDateVal start = {date.day, date.month, date.year, date.slash};
    if (start.day == 0 && start.month == 0 && start.year == 0 && !start.slash) return @"";

    NSString *quality = QualifierString(date.quality);
    NSString *extras = FormatExtras(date.calendar, date.newYear);
    NSString *d1 = DisplayDateVal(start, date.calendar, format);
    if (date.modifier == MGDateModifierSpan || date.modifier == MGDateModifierRange) {
        MGDateVal stop = {date.stopDay, date.stopMonth, date.stopYear, date.stopSlash};
        NSString *d2 = DisplayDateVal(stop, date.calendar, format);
        NSString *fmt = date.modifier == MGDateModifierSpan ? @"%@de %@ à %@%@" : @"%@entre %@ et %@%@";
        return [NSString stringWithFormat:fmt, quality, d1, d2, extras];
    }
    return [NSString stringWithFormat:@"%@%@%@%@", quality, ModifierString(date.modifier), d1, extras];
}

#pragma mark Noms

- (NSArray<NSNumber *> *)nameFormatNumbers
{
    NSMutableArray *standard = [NSMutableArray array], *custom = [NSMutableArray array];
    for (NSNumber *n in _nameFormats) {
        if (!_nameFormats[n].active) continue;
        [(n.integerValue < 0 ? custom : standard) addObject:n];
    }
    [standard sortUsingSelector:@selector(compare:)];
    [custom sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) { return [b compare:a]; }];
    return [standard arrayByAddingObjectsFromArray:custom];
}

- (NSString *)titleOfNameFormat:(NSInteger)number
{
    return _nameFormats[@(number)].title;
}

- (void)setCustomNameFormat:(NSInteger)number title:(NSString *)title formatString:(NSString *)formatString active:(BOOL)active
{
    if (number >= 0) return;
    MGNameFormatEntry *e = [[MGNameFormatEntry alloc] init];
    e.number = number;
    e.title = title;
    e.formatString = formatString;
    e.active = active;
    _nameFormats[@(number)] = e;
}

/// Numéro de format effectivement utilisé (NameDisplay._is_format_valid + set_default_format).
- (MGNameFormatEntry *)entryForFormat:(NSInteger)number
{
    MGNameFormatEntry *e = _nameFormats[@(number)];
    if (number == MGNameFormatDefault || !e || !e.active) {
        NSInteger def = self.nameFormat;
        e = _nameFormats[@(def)];
        if (def == MGNameFormatDefault || !e) e = _nameFormats[@(MGNameFormatSurnameGiven)];
    }
    return e;
}

- (NSString *)displayName:(MGName *)name
{
    if (!name) return @"";
    return [self displayName:name format:[name integerForKey:@"display_as"]];
}

- (NSString *)displayName:(MGName *)name format:(NSInteger)format
{
    if (!name) return @"";
    return [self formatName:name withFormatString:[self entryForFormat:format].formatString];
}

- (NSString *)sortName:(MGName *)name
{
    if (!name) return @"";
    return [self formatName:name withFormatString:[self entryForFormat:[name integerForKey:@"sort_as"]].formatString];
}

- (NSString *)displayPerson:(MGPerson *)person
{
    return [self displayName:person.primaryName];
}

/// Compile une chaîne de format comme NameDisplay._make_fn : tableau d'éléments
/// NSString (texte) ou NSArray [code, majuscules, préfixe, suffixe].
- (NSArray *)compiledFormat:(NSString *)formatString
{
    NSArray *cached = [_compiledFormats objectForKey:formatString];
    if (cached) return cached;

    NSString *fmt = formatString;
    BOOL quoted = fmt.length > 2 && [fmt hasPrefix:@"\""] && [fmt hasSuffix:@"\""];
    if (!quoted) {
        for (NSDictionary *keywords in @[FrenchNameKeywords(), EnglishNameKeywords()]) {
            NSArray *codes = [keywords.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
                NSString *ka = keywords[a], *kb = keywords[b];
                if (ka.length != kb.length) return ka.length > kb.length ? NSOrderedAscending : NSOrderedDescending;
                return [kb compare:ka options:NSLiteralSearch];
            }];
            for (NSString *code in codes) {
                NSString *kw = keywords[code];
                NSString *pc = [@"%" stringByAppendingString:code];
                fmt = [fmt stringByReplacingOccurrencesOfString:kw withString:pc];
                fmt = [fmt stringByReplacingOccurrencesOfString:PythonTitle(kw) withString:pc];
                fmt = [fmt stringByReplacingOccurrencesOfString:kw.uppercaseString withString:[@"%" stringByAppendingString:code.uppercaseString]];
            }
        }
    }

    NSRegularExpression *pattern;
    if (fmt.length && [fmt hasPrefix:@"!"]) {
        fmt = [fmt substringFromIndex:1];
        pattern = [self verbatimNamePattern];
    } else {
        pattern = [self namePattern];
    }

    NSMutableArray *parts = [NSMutableArray array];
    __block NSUInteger last = 0;
    [pattern enumerateMatchesInString:fmt options:0 range:NSMakeRange(0, fmt.length)
                           usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
        if (m.range.location > last) [parts addObject:[fmt substringWithRange:NSMakeRange(last, m.range.location - last)]];
        NSString *match = [fmt substringWithRange:m.range];
        NSRange pct = [match rangeOfString:@"%"];
        NSString *p = [match substringToIndex:pct.location];
        NSString *rest = [match substringFromIndex:pct.location + 1];
        NSString *code = [rest substringToIndex:1];
        NSString *s = [rest substringFromIndex:1];
        if ([code rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound && s.length) {
            code = [code stringByAppendingString:[s substringToIndex:1]];
            s = [s substringFromIndex:1];
        }
        BOOL upper = ![code isEqualToString:code.lowercaseString];
        [parts addObject:@[code.lowercaseString, @(upper), p, s]];
        last = NSMaxRange(m.range);
    }];
    if (last < fmt.length) [parts addObject:[fmt substringFromIndex:last]];

    if (quoted && parts.count) {
        // Format entre guillemets : Gramps retire le premier et le dernier caractère.
        if ([parts.firstObject isKindOfClass:[NSString class]]) parts[0] = [parts[0] substringFromIndex:MIN((NSUInteger)1, [parts[0] length])];
        if ([parts.lastObject isKindOfClass:[NSString class]]) {
            NSString *l = parts.lastObject;
            parts[parts.count - 1] = [l substringToIndex:l.length ? l.length - 1 : 0];
        }
    }
    [_compiledFormats setObject:parts forKey:formatString];
    return parts;
}

- (NSString *)codeAlternation
{
    NSMutableArray *codes = [NSMutableArray array];
    for (NSUInteger i = 0; i < NameCodeCount; i++) [codes addObject:NameCodes[i]];
    for (NSUInteger i = 0; i < NameCodeCount; i++) [codes addObject:NameCodes[i].uppercaseString];
    return [codes componentsJoinedByString:@"|"];
}

- (NSRegularExpression *)namePattern
{
    if (!_namePattern) {
        NSString *c = [self codeAlternation];
        NSArray *patterns = @[
            [NSString stringWithFormat:@",\\W*\"%%(%@)\"", c],
            [NSString stringWithFormat:@",\\W*\\(%%(%@)\\)", c],
            [NSString stringWithFormat:@",\\W*%%(%@)", c],
            [NSString stringWithFormat:@"\"%%(%@)\"", c],
            [NSString stringWithFormat:@"_%%(%@)_", c],
            [NSString stringWithFormat:@"\\(%%(%@)\\)", c],
            [NSString stringWithFormat:@"%%(%@)", c],
        ];
        _namePattern = [NSRegularExpression regularExpressionWithPattern:[patterns componentsJoinedByString:@"|"] options:0 error:NULL];
    }
    return _namePattern;
}

- (NSRegularExpression *)verbatimNamePattern
{
    if (!_verbatimNamePattern) {
        _verbatimNamePattern = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"%%(%@)", [self codeAlternation]] options:0 error:NULL];
    }
    return _verbatimNamePattern;
}

- (NSString *)formatName:(MGName *)name withFormatString:(NSString *)formatString
{
    if (!name) return @"";
    NSMutableString *out = [NSMutableString string];
    for (id part in [self compiledFormat:formatString]) {
        if ([part isKindOfClass:[NSString class]]) {
            [out appendString:part];
            continue;
        }
        NSString *value = [self valueOfNameCode:part[0] name:name.json];
        if ([part[1] boolValue]) value = value.uppercaseString;
        NSString *p = part[2], *s = part[3];
        if (p.length || s.length) {
            if (value.length) [out appendFormat:@"%@%@%@", p, value, s];
        } else {
            [out appendString:value];
        }
    }
    return CleanupName(out);
}

- (NSString *)valueOfNameCode:(NSString *)code name:(NSDictionary *)raw
{
    NSArray *list = [raw[@"surname_list"] isKindOfClass:[NSArray class]] ? raw[@"surname_list"] : @[];
    NSMutableArray<NSDictionary *> *surnames = [NSMutableArray array];
    for (id s in list) if ([s isKindOfClass:[NSDictionary class]]) [surnames addObject:s];
    NSString *first = Str(raw, @"first_name");

    unichar c0 = [code characterAtIndex:0];
    if (code.length == 1) {
        switch (c0) {
            case 't': return Str(raw, @"title");
            case 'f': return first;
            case 's': return Str(raw, @"suffix");
            case 'c': return Str(raw, @"call");
            case 'n': return Str(raw, @"nick");
            case 'g': return Str(raw, @"famnick");
            case 'x': {
                if (Str(raw, @"nick").length) return Str(raw, @"nick");
                if (Str(raw, @"call").length) return Str(raw, @"call");
                return [first componentsSeparatedByString:@" "].firstObject ?: @"";
            }
            case 'i': {
                NSMutableString *r = [NSMutableString string];
                for (NSString *word in PythonSplit(first)) {
                    [r appendFormat:@"%@.", [word substringWithRange:[word rangeOfComposedCharacterSequenceAtIndex:0]]];
                }
                return r;
            }
            case 'l': {
                NSMutableString *r = [NSMutableString string];
                for (NSDictionary *s in surnames) [r appendString:FormatRawSurname(s)];
                return PythonStrip(r);
            }
            case 'm': return [self primarySurnamePart:-1 surnames:surnames];
            case 'y':
                for (NSDictionary *s in surnames) if (IsPatroMatro(s)) return PythonStrip(FormatRawSurname(s));
                return @"";
            case 'o': {
                NSMutableString *r = [NSMutableString string];
                for (NSDictionary *s in surnames) if (!IsPrimary(s) && !IsPatroMatro(s)) [r appendString:FormatRawSurname(s)];
                return PythonStrip(r);
            }
            case 'r': {
                NSMutableString *r = [NSMutableString string];
                for (NSDictionary *s in surnames) if (!IsPrimary(s)) [r appendString:FormatRawSurname(s)];
                return PythonStrip(r);
            }
            case 'p': {
                NSMutableString *r = [NSMutableString string];
                for (NSDictionary *s in surnames) [r appendFormat:@"%@ ", Str(s, @"prefix")];
                return CollapseWhitespace(r);
            }
            case 'q': {
                NSMutableString *r = [NSMutableString string];
                for (NSDictionary *s in surnames) [r appendFormat:@"%@ ", Str(s, @"surname")];
                return CollapseWhitespace(r);
            }
        }
        return @"";
    }
    NSInteger index = c0 - '0';   // 0 = préfixe, 1 = nom, 2 = connecteur
    unichar kind = [code characterAtIndex:1];
    if (kind == 'm') return [self primarySurnamePart:index surnames:surnames];
    for (NSDictionary *s in surnames) {
        if (!IsPatroMatro(s)) continue;
        NSString *v = index == 0 ? Str(s, @"prefix") : index == 1 ? Str(s, @"surname") : Str(s, @"connector");
        return CollapseWhitespace(v);
    }
    return @"";
}

/// _raw_primary_surname (-1) et _raw_primary_{prefix,surname,conn}_only (0, 1, 2).
- (NSString *)primarySurnamePart:(NSInteger)index surnames:(NSArray<NSDictionary *> *)surnames
{
    for (NSDictionary *s in surnames) {
        if (!IsPrimary(s)) continue;
        if (!self.patronymicAsSurname && surnames.count == 1 && IsPatroMatro(s)) return @"";
        switch (index) {
            case 0: return Str(s, @"prefix");
            case 1: return Str(s, @"surname");
            case 2: return Str(s, @"connector");
            default: return PythonStrip(FormatRawSurname(s));
        }
    }
    return @"";
}

#pragma mark Lieux

+ (NSArray<MGPlaceFormat *> *)placeFormatsFromURL:(NSURL *)url
{
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data) return nil;
    NSXMLDocument *doc = [[NSXMLDocument alloc] initWithData:data options:0 error:NULL];
    if (!doc) return nil;
    NSMutableArray *formats = [NSMutableArray array];
    for (NSXMLElement *e in [doc nodesForXPath:@"/place_formats/format" error:NULL]) {
        MGPlaceFormat *f = [[MGPlaceFormat alloc] init];
        f.name = [e attributeForName:@"name"].stringValue ?: @"";
        f.levels = [e attributeForName:@"levels"].stringValue ?: @":";
        f.language = [e attributeForName:@"language"].stringValue ?: @"";
        f.street = [e attributeForName:@"street"].stringValue.integerValue;
        f.reverse = [[e attributeForName:@"reverse"].stringValue isEqualToString:@"True"];
        [formats addObject:f];
    }
    return formats.count ? formats : nil;
}

- (NSString *)displayPlaceOfEvent:(MGEvent *)event
{
    if (!event.placeHandle) return @"";
    MGPlace *place = [self.database placeWithHandle:event.placeHandle];
    return [self displayPlace:place date:event.date ?: [[MGDate alloc] initWithJSON:@{}]];
}

/// location.py __get_name
static NSString *PlaceNameAtDate(NSDictionary *place, int64_t sortValue, NSString *lang)
{
    NSString *endonym = nil;
    for (NSDictionary *pn in AllPlaceNames(place)) {
        NSDictionary *d = pn[@"date"];
        if (DateJSONIsEmpty(d) || MatchExact(sortValue, d)) {
            if ([Str(pn, @"lang") isEqualToString:lang]) return Str(pn, @"value");
            if (!endonym) endonym = Str(pn, @"value");
        }
    }
    return endonym ?: @"?";
}

static NSInteger PlaceTypeValue(NSDictionary *place)
{
    id t = place[@"place_type"];
    if ([t isKindOfClass:[NSDictionary class]] && [t[@"value"] respondsToSelector:@selector(integerValue)]) return [t[@"value"] integerValue];
    return -1;
}

static BOOL ParseOffset(NSString *value, NSInteger populated, BOOL hasPopulated, NSInteger *offset)
{
    if (hasPopulated && [value hasPrefix:@"p"]) {
        NSString *rest = [value substringFromIndex:1];
        NSScanner *sc = [NSScanner scannerWithString:rest];
        NSInteger v = 0;
        if (!(rest.length && [sc scanInteger:&v] && sc.isAtEnd)) v = 0;
        *offset = v + populated;
        return YES;
    }
    NSString *trimmed = PythonStrip(value);
    NSScanner *sc = [NSScanner scannerWithString:trimmed];
    NSInteger v;
    if (trimmed.length && [sc scanInteger:&v] && sc.isAtEnd) {
        *offset = v;
        return YES;
    }
    return NO;
}

/// Tranche Python places[start:end] (bornes facultatives, négatives comptées depuis la fin).
static NSArray *PySlice(NSArray *a, BOOL hasStart, NSInteger start, BOOL hasEnd, NSInteger end)
{
    NSInteger n = (NSInteger)a.count;
    NSInteger s = hasStart ? start : 0, e = hasEnd ? end : n;
    if (s < 0) s = MAX(0, s + n);
    if (e < 0) e = MAX(0, e + n);
    s = MIN(s, n);
    e = MIN(e, n);
    return e > s ? [a subarrayWithRange:NSMakeRange(s, e - s)] : @[];
}

- (NSString *)displayPlace:(MGPlace *)place date:(MGDate *)date
{
    if (!place) return @"";
    if (!self.placeAuto) return place.title;
    MGPlaceFormat *pf = (self.placeFormat >= 0 && (NSUInteger)self.placeFormat < self.placeFormats.count)
        ? self.placeFormats[self.placeFormat] : self.placeFormats.firstObject;
    NSString *lang = pf.language ?: @"";

    // location.py get_location_list
    NSDictionary *current = place.json;
    int64_t sortValue = date ? date.sortValue : LatestDateSortValue(current);
    NSMutableArray<NSArray *> *all = [NSMutableArray arrayWithObject:@[PlaceNameAtDate(current, sortValue, lang), @(PlaceTypeValue(current))]];
    NSMutableSet *visited = [NSMutableSet setWithObject:place.handle ?: @""];
    while (YES) {
        NSString *handle = nil;
        for (NSDictionary *ref in ([current[@"placeref_list"] isKindOfClass:[NSArray class]] ? current[@"placeref_list"] : @[])) {
            if (![ref isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *rd = ref[@"date"];
            if (DateJSONIsEmpty(rd) || MatchExact(sortValue, rd)) {
                handle = Str(ref, @"ref");
                break;
            }
        }
        if (!handle.length || [visited containsObject:handle]) break;
        MGPlace *parent = [self.database placeWithHandle:handle];
        if (!parent) break;
        [visited addObject:handle];
        current = parent.json;
        [all addObject:@[PlaceNameAtDate(current, sortValue, lang), @(PlaceTypeValue(current))]];
    }

    // _find_populated_place : dernier hameau, village, bourg ou ville.
    BOOL hasPopulated = NO;
    NSInteger populated = 0;
    for (NSUInteger i = 0; i < all.count; i++) {
        NSInteger t = [all[i][1] integerValue];
        if (t == 17 || t == 16 || t == 15 || t == 4) { populated = i; hasPopulated = YES; }
    }

    NSMutableArray<NSArray *> *places = [NSMutableArray array];
    for (NSString *slice in [pf.levels componentsSeparatedByString:@","]) {
        NSArray *parts = [slice componentsSeparatedByString:@":"];
        if (parts.count == 1) {
            NSInteger off;
            if (ParseOffset(parts[0], populated, hasPopulated, &off)) {
                NSInteger idx = off < 0 ? off + (NSInteger)all.count : off;
                if (idx >= 0 && idx < (NSInteger)all.count) [places addObject:all[idx]];
            }
        } else if (parts.count == 2) {
            NSInteger s = 0, e = 0;
            BOOL hs = ParseOffset(parts[0], populated, hasPopulated, &s);
            BOOL he = ParseOffset(parts[1], populated, hasPopulated, &e);
            [places addObjectsFromArray:PySlice(all, hs, s, he, e)];
        }
    }

    if (pf.street) {
        NSUInteger idx = NSNotFound;
        for (NSUInteger i = 0; i < places.count; i++) if ([places[i][1] integerValue] == 20) { idx = i; break; }
        if (idx != NSNotFound && places.count > idx + 1) {
            NSString *combined = pf.street == 1
                ? [NSString stringWithFormat:@"%@ %@", places[idx][0], places[idx + 1][0]]
                : [NSString stringWithFormat:@"%@ %@", places[idx + 1][0], places[idx][0]];
            NSArray *merged = @[combined, places[idx + 1][1]];
            [places replaceObjectsInRange:NSMakeRange(idx, 2) withObjectsFromArray:@[merged]];
        }
    }

    NSMutableArray *names = [NSMutableArray array];
    for (NSArray *p in places) [names addObject:p[0]];
    if (pf.reverse) names = [[[names reverseObjectEnumerator] allObjects] mutableCopy];
    return [names componentsJoinedByString:@", "];
}

@end
