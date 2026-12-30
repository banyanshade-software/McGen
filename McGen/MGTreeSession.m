//
//  MGTreeSession.m
//  McGen
//

#import "MGTreeSession.h"
#import "MGGrampsConfig.h"
#import "MGFactActions.h"

static NSString *const MGLastActivePersonKeyPrefix = @"MGLastActivePerson.";
NSNotificationName const MGTreeSessionDidReloadNotification = @"MGTreeSessionDidReloadNotification";
NSNotificationName const MGGrampsPreferencesDidChangeNotification = @"MGGrampsPreferencesDidChangeNotification";

@implementation MGTreeSession {
    NSDictionary<NSString *, MGPersonSummary *> *_summariesByHandle;
    BOOL _cloudWriteConfirmed;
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

        [self loadIndexes];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(grampsPreferencesDidChange:)
                                                     name:MGGrampsPreferencesDidChangeNotification object:nil];
        if (!database.readOnly) {
            _editSession = [[MGEditSession alloc] initWithDatabase:database config:[MGGrampsConfig defaultConfig] coordinated:isCloud];
            [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(databaseDidChange:)
                                                         name:MGDatabaseDidChangeNotification object:_editSession];
        }
    }
    return self;
}

/// Index, graphe et caches calculés à partir de la base.
- (void)loadIndexes
{
    MGGrampsDatabase *database = self.database;
    _factService = [[MGFactService alloc] initWithDatabase:database];
    _placeLocator = [[MGPlaceLocator alloc] initWithDatabase:database];
    _mapRegions = nil;
    _mapIndex = nil;
    NSArray<MGPersonSummary *> *summaries = [database personSummaries];
    NSMutableDictionary *byHandle = [NSMutableDictionary dictionaryWithCapacity:summaries.count];
    for (MGPersonSummary *s in summaries) byHandle[s.handle] = s;
    _summariesByHandle = byHandle;
    _personIndex = [[MGPersonIndex alloc] initWithSummaries:summaries];
    _familyGraph = [[MGFamilyGraph alloc] initWithSummaries:summaries families:[database familyLinks]];
    _sortedSummaries = _personIndex.orderedPersons;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)isEditable { return self.editSession != nil; }

- (void)grampsPreferencesDidChange:(NSNotification *)note
{
    MGGrampsConfig *config = [MGGrampsConfig defaultConfig];
    self.formatter.dateFormat = config.dateFormat;
    self.formatter.nameFormat = config.nameFormat;
    [self loadIndexes];   // noms d'affichage et tri
    [[NSNotificationCenter defaultCenter] postNotificationName:MGTreeSessionDidReloadNotification object:self userInfo:nil];
}

- (void)noteBaseInfoChanged
{
    [self.database reloadTreeName];
    [[NSNotificationCenter defaultCenter] postNotificationName:MGTreeSessionDidReloadNotification object:self userInfo:nil];
}

- (NSString *)storedPathForMediaFile:(NSURL *)fileURL
{
    if (![[MGGrampsConfig defaultConfig] boolForConfigKey:@"behavior.addmedia-relative-path"]) return fileURL.path;
    return [MGWriteTransaction relativePathForFile:fileURL base:self.database.resolvedMediaBaseURL];
}

- (void)databaseDidChange:(NSNotification *)note
{
    [self loadIndexes];
    // La personne active a pu disparaître (suppression, annulation d'une création).
    NSString *current = self.history.current;
    if (current && !_summariesByHandle[current]) [self.history goTo:[self initialPersonHandle]];
    [[NSNotificationCenter defaultCenter] postNotificationName:MGTreeSessionDidReloadNotification object:self userInfo:note.userInfo];
}

- (MGChangeSet *)performAction:(NSString *)label window:(NSWindow *)window block:(BOOL (^)(MGWriteTransaction *, NSError **))block
{
    if (!self.editSession) return nil;
    if (self.isCloud && !_cloudWriteConfirmed) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"Cette base est sur iCloud Drive.";
        alert.informativeText = @"McGen va la modifier. N'ouvrez pas la même base en même temps sur un autre Mac (avec McGen ou Gramps) : "
                                @"iCloud ne sait pas fusionner deux versions d'une base. Une sauvegarde est faite avant la première modification.";
        [alert addButtonWithTitle:@"Modifier"];
        [alert addButtonWithTitle:@"Annuler"];
        if ([alert runModal] != NSAlertFirstButtonReturn) return nil;
        _cloudWriteConfirmed = YES;
    }
    NSError *error = nil;
    MGChangeSet *set = [self.editSession performAction:label error:&error block:block];
    if (!set && error) {
        NSAlert *alert = [NSAlert alertWithError:error];
        if (window) [alert beginSheetModalForWindow:window completionHandler:nil];
        else [alert runModal];
    }
    return set;
}

@synthesize mapRegions = _mapRegions;
@synthesize mapIndex = _mapIndex;

- (MGMapIndex *)mapIndex
{
    if (!_mapIndex) _mapIndex = [[MGMapIndex alloc] initWithDatabase:self.database locator:self.placeLocator];
    return _mapIndex;
}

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
