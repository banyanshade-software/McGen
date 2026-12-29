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
        _placeLocator = [[MGPlaceLocator alloc] initWithDatabase:database];

        NSArray<MGPersonSummary *> *summaries = [database personSummaries];
        NSMutableDictionary *byHandle = [NSMutableDictionary dictionaryWithCapacity:summaries.count];
        for (MGPersonSummary *s in summaries) byHandle[s.handle] = s;
        _summariesByHandle = byHandle;
        _personIndex = [[MGPersonIndex alloc] initWithSummaries:summaries];
        _familyGraph = [[MGFamilyGraph alloc] initWithSummaries:summaries families:[database familyLinks]];
        _sortedSummaries = _personIndex.orderedPersons;
    }
    return self;
}

@synthesize mapRegions = _mapRegions;

- (MGMapRegions *)mapRegions
{
    if (!_mapRegions) _mapRegions = [[MGMapRegions alloc] initWithDatabase:self.database locator:self.placeLocator];
    return _mapRegions;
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
