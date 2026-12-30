//
//  MGPersonIndex.m
//  McGenCore
//

#import "MGPersonIndex.h"

@interface MGPersonGroup ()
@property (nonatomic, readwrite) NSString *title;
@property (nonatomic, readwrite) NSArray<MGPersonSummary *> *persons;
@property (nonatomic, readwrite) NSUInteger totalCount;
@end

@implementation MGPersonFilter
- (instancetype)init
{
    self = [super init];
    if (self) {
        _gender = -1;
        _currentYear = [[NSCalendar currentCalendar] component:NSCalendarUnitYear fromDate:[NSDate date]];
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone
{
    MGPersonFilter *f = [[MGPersonFilter alloc] init];
    f.gender = self.gender; f.tagHandle = self.tagHandle; f.living = self.living; f.currentYear = self.currentYear;
    return f;
}
- (BOOL)isEmpty { return self.gender < 0 && !self.tagHandle.length && self.living == MGLivingAny; }
- (BOOL)isDeceased:(MGPersonSummary *)p
{
    if (p.hasDeath || p.deathDate.year) return YES;
    NSInteger birth = p.birthDate.year;
    return birth > 0 && self.currentYear - birth > 110;
}
- (BOOL)matches:(MGPersonSummary *)p
{
    if (self.gender >= 0 && p.gender != self.gender) return NO;
    if (self.tagHandle.length && ![p.tagHandles containsObject:self.tagHandle]) return NO;
    if (self.living == MGLivingAlive && [self isDeceased:p]) return NO;
    if (self.living == MGLivingDeceased && ![self isDeceased:p]) return NO;
    return YES;
}
@end

@implementation MGPersonGroup
- (NSString *)description { return [NSString stringWithFormat:@"<MGPersonGroup %@ %lu>", self.title, (unsigned long)self.persons.count]; }
@end

/// Clé de recherche d'une personne, dans l'ordre de l'index.
typedef struct {
    NSUInteger group;
    NSInteger birthYear, deathYear;
} MGIndexEntryInfo;

@implementation MGPersonIndex {
    NSArray<NSString *> *_keys;        // « ␣mot␣mot␣…␣id␣ », replié
    MGIndexEntryInfo *_info;
}

static NSString *const MGNoSurnameTitle = @"(sans nom)";

+ (NSString *)foldedString:(NSString *)string
{
    if (!string.length) return @"";
    NSMutableString *s = [string mutableCopy];
    NSDictionary *ligatures = @{@"œ": @"oe", @"Œ": @"oe", @"æ": @"ae", @"Æ": @"ae", @"ß": @"ss"};
    for (NSString *k in ligatures) [s replaceOccurrencesOfString:k withString:ligatures[k] options:0 range:NSMakeRange(0, s.length)];
    return [s stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                  locale:[NSLocale localeWithLocaleIdentifier:@"fr_FR"]];
}

/// Mots d'un nom replié : séparés par espaces, traits d'union, apostrophes, points, virgules.
static NSArray<NSString *> *Words(NSString *folded)
{
    static NSCharacterSet *separators;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
        [set addCharactersInString:@"-'’.,;:()/\"«»"];
        separators = set;
    });
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *w in [folded componentsSeparatedByCharactersInSet:separators]) if (w.length) [words addObject:w];
    return words;
}

- (instancetype)initWithSummaries:(NSArray<MGPersonSummary *> *)summaries
{
    self = [super init];
    if (!self) return nil;

    // Groupes par patronyme (sans distinction de casse ; accents conservés à l'affichage).
    NSMutableDictionary<NSString *, NSMutableArray<MGPersonSummary *> *> *byKey = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *titles = [NSMutableDictionary dictionary];
    for (MGPersonSummary *s in summaries) {
        NSString *surname = [s.surname stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *title = surname.length ? surname.localizedUppercaseString : MGNoSurnameTitle;
        NSMutableArray *list = byKey[title];
        if (!list) { list = [NSMutableArray array]; byKey[title] = list; titles[title] = title; }
        [list addObject:s];
    }
    NSArray *keys = [byKey.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        BOOL na = [a isEqualToString:MGNoSurnameTitle], nb = [b isEqualToString:MGNoSurnameTitle];
        if (na != nb) return na ? NSOrderedDescending : NSOrderedAscending;   // sans nom à la fin
        return [a localizedStandardCompare:b];
    }];
    NSComparator byPerson = ^NSComparisonResult(MGPersonSummary *a, MGPersonSummary *b) {
        NSComparisonResult r = [a.givenName localizedStandardCompare:b.givenName];
        if (r != NSOrderedSame) return r;
        int64_t sa = a.birthDate.sortValue, sb = b.birthDate.sortValue;
        if (sa != sb) {
            if (!sa) return NSOrderedDescending;
            if (!sb) return NSOrderedAscending;
            return sa < sb ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a.grampsID localizedStandardCompare:b.grampsID];
    };

    NSMutableArray *groups = [NSMutableArray arrayWithCapacity:keys.count];
    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:summaries.count];
    NSMutableArray *searchKeys = [NSMutableArray arrayWithCapacity:summaries.count];
    _info = calloc(MAX(summaries.count, 1), sizeof(MGIndexEntryInfo));
    for (NSString *key in keys) {
        MGPersonGroup *g = [[MGPersonGroup alloc] init];
        g.title = titles[key];
        g.persons = [byKey[key] sortedArrayUsingComparator:byPerson];
        g.totalCount = g.persons.count;
        for (MGPersonSummary *s in g.persons) {
            NSMutableString *k = [NSMutableString stringWithString:@" "];
            NSString *names = [NSString stringWithFormat:@"%@ %@", s.surname ?: @"", s.givenName ?: @""];
            for (NSString *w in Words([MGPersonIndex foldedString:names])) [k appendFormat:@"%@ ", w];
            // Patronyme composé aussi en un seul mot (« labrosse »), et identifiant.
            NSString *joined = [[Words([MGPersonIndex foldedString:s.surname ?: @""]) componentsJoinedByString:@""] copy];
            if (joined.length && ![k containsString:[NSString stringWithFormat:@" %@ ", joined]]) [k appendFormat:@"%@ ", joined];
            if (s.grampsID.length) [k appendFormat:@"%@ ", [MGPersonIndex foldedString:s.grampsID]];
            _info[ordered.count] = (MGIndexEntryInfo){groups.count, s.birthDate.gregorianYear, s.deathDate.gregorianYear};
            [searchKeys addObject:k];
            [ordered addObject:s];
        }
        [groups addObject:g];
    }
    _groups = groups;
    _orderedPersons = ordered;
    _keys = searchKeys;
    return self;
}

- (void)dealloc { free(_info); }

- (NSUInteger)count { return _orderedPersons.count; }

- (NSArray<MGPersonGroup *> *)groupsMatchingQuery:(NSString *)query
{
    NSArray<NSString *> *tokens = Words([MGPersonIndex foldedString:query ?: @""]);
    if (!tokens.count) return _groups;

    // Mots de la requête : année (3–4 chiffres) ou début de mot (précédé d'une espace).
    NSUInteger n = tokens.count;
    NSString *__strong *prefixes = (NSString *__strong *)calloc(n, sizeof(NSString *));
    NSInteger *years = calloc(n, sizeof(NSInteger));
    NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    for (NSUInteger t = 0; t < n; t++) {
        NSString *tok = tokens[t];
        BOOL numeric = [tok rangeOfCharacterFromSet:nonDigits].location == NSNotFound;
        years[t] = (numeric && tok.length >= 3 && tok.length <= 4) ? tok.integerValue : 0;
        prefixes[t] = [@" " stringByAppendingString:tok];
    }

    NSMutableArray<MGPersonGroup *> *result = [NSMutableArray array];
    NSMutableArray *current = nil;
    NSUInteger currentGroup = NSNotFound;
    NSUInteger count = _keys.count;
    for (NSUInteger i = 0; i < count; i++) {
        NSString *key = _keys[i];
        MGIndexEntryInfo info = _info[i];
        BOOL match = YES;
        for (NSUInteger t = 0; t < n && match; t++) {
            if (years[t]) {
                // Année : naissance ou décès ; à défaut, un identifiant qui contient ces chiffres.
                match = info.birthYear == years[t] || info.deathYear == years[t]
                     || [key rangeOfString:tokens[t]].location != NSNotFound;
            } else {
                match = [key rangeOfString:prefixes[t]].location != NSNotFound;
            }
        }
        if (!match) continue;
        if (info.group != currentGroup) {
            if (current.count) {
                MGPersonGroup *g = [[MGPersonGroup alloc] init];
                MGPersonGroup *src = _groups[currentGroup];
                g.title = src.title; g.persons = current; g.totalCount = src.totalCount;
                [result addObject:g];
            }
            current = [NSMutableArray array];
            currentGroup = info.group;
        }
        [current addObject:_orderedPersons[i]];
    }
    if (current.count) {
        MGPersonGroup *g = [[MGPersonGroup alloc] init];
        MGPersonGroup *src = _groups[currentGroup];
        g.title = src.title; g.persons = current; g.totalCount = src.totalCount;
        [result addObject:g];
    }
    for (NSUInteger t = 0; t < n; t++) prefixes[t] = nil;
    free(prefixes);
    free(years);
    return result;
}

- (NSArray<MGPersonGroup *> *)groupsMatchingQuery:(NSString *)query filter:(MGPersonFilter *)filter
{
    NSArray<MGPersonGroup *> *groups = [self groupsMatchingQuery:query];
    if (!filter || filter.isEmpty) return groups;
    NSMutableArray *result = [NSMutableArray array];
    for (MGPersonGroup *src in groups) {
        NSMutableArray *persons = [NSMutableArray array];
        for (MGPersonSummary *p in src.persons) if ([filter matches:p]) [persons addObject:p];
        if (!persons.count) continue;
        MGPersonGroup *g = [[MGPersonGroup alloc] init];
        g.title = src.title; g.persons = persons; g.totalCount = src.totalCount;
        [result addObject:g];
    }
    return result;
}

@end
