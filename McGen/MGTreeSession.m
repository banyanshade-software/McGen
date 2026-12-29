//
//  MGTreeSession.m
//  McGen
//

#import "MGTreeSession.h"
#import "MGGrampsConfig.h"

static NSString *const MGLastActivePersonKeyPrefix = @"MGLastActivePerson.";

@implementation MGTreeSession {
    NSDictionary<NSString *, MGPersonSummary *> *_summariesByHandle;
}

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database lock:(MGGrampsLock *)lock isCloud:(BOOL)isCloud
{
    self = [super init];
    if (self) {
        _database = database;
        _lock = lock;
        _isCloud = isCloud;
        _history = [[MGNavigationHistory alloc] init];
        _formatter = [[MGDisplayFormatter alloc] initWithConfig:[MGGrampsConfig defaultConfig] database:database];
        _factService = [[MGFactService alloc] initWithDatabase:database];
        _actImages = [[MGActImageLoader alloc] initWithDatabase:database];

        NSArray<MGPersonSummary *> *summaries = [database personSummaries];
        NSMutableDictionary *byHandle = [NSMutableDictionary dictionaryWithCapacity:summaries.count];
        for (MGPersonSummary *s in summaries) byHandle[s.handle] = s;
        _summariesByHandle = byHandle;
        _sortedSummaries = [summaries sortedArrayUsingComparator:^NSComparisonResult(MGPersonSummary *a, MGPersonSummary *b) {
            NSComparisonResult r = [a.surname localizedStandardCompare:b.surname];
            if (r != NSOrderedSame) return r;
            r = [a.givenName localizedStandardCompare:b.givenName];
            if (r != NSOrderedSame) return r;
            return [a.grampsID localizedStandardCompare:b.grampsID];
        }];
    }
    return self;
}

- (MGPersonSummary *)summaryForHandle:(NSString *)handle
{
    return handle ? _summariesByHandle[handle] : nil;
}

- (NSString *)defaultsKey
{
    return [MGLastActivePersonKeyPrefix stringByAppendingString:self.database.directoryURL.path.stringByStandardizingPath];
}

- (NSString *)initialPersonHandle
{
    NSString *home = self.database.defaultPersonHandle;
    if (home && _summariesByHandle[home]) return home;
    NSString *last = [[NSUserDefaults standardUserDefaults] stringForKey:[self defaultsKey]];
    if (last && _summariesByHandle[last]) return last;
    return self.sortedSummaries.firstObject.handle;
}

- (void)rememberActivePerson
{
    NSString *current = self.history.current;
    if (current) [[NSUserDefaults standardUserDefaults] setObject:current forKey:[self defaultsKey]];
}

- (void)close
{
    [self rememberActivePerson];
    [self.lock releaseLock];
    [self.database close];
}

+ (NSString *)displayNameForSummary:(MGPersonSummary *)s
{
    if (!s) return @"";
    NSString *given = s.givenName.length ? s.givenName : @"…";
    NSString *surname = s.surname.length ? s.surname.localizedUppercaseString : @"…";
    return [NSString stringWithFormat:@"%@ %@", given, surname];
}

+ (NSString *)sortNameForSummary:(MGPersonSummary *)s
{
    if (!s) return @"";
    NSString *surname = s.surname.length ? s.surname.localizedUppercaseString : @"…";
    return s.givenName.length ? [NSString stringWithFormat:@"%@, %@", surname, s.givenName] : surname;
}

+ (NSString *)lifeSpanForSummary:(MGPersonSummary *)s
{
    NSInteger birth = s.birthDate.gregorianYear, death = s.deathDate.gregorianYear;
    if (!birth && !death) return @"";
    return [NSString stringWithFormat:@"%@–%@", birth ? @(birth) : @"", death ? @(death) : @""];
}

@end
