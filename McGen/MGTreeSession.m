//
//  MGTreeSession.m
//  McGen
//

#import "MGTreeSession.h"
#import "MGGrampsConfig.h"
#import "MGFactActions.h"

static NSString *const MGLastActivePersonKeyPrefix = @"MGLastActivePerson.";
NSNotificationName const MGTreeSessionDidReloadNotification = @"MGTreeSessionDidReloadNotification";
NSNotificationName const MGTreeSessionDidBecomeReadOnlyNotification = @"MGTreeSessionDidBecomeReadOnlyNotification";
NSString *const MGReadOnlyReasonKey = @"reason";
NSString *const MGExternalChangeKey = @"external";
NSNotificationName const MGGrampsPreferencesDidChangeNotification = @"MGGrampsPreferencesDidChangeNotification";

@implementation MGTreeSession {
    NSDictionary<NSString *, MGPersonSummary *> *_summariesByHandle;
    BOOL _cloudWriteConfirmed;
    NSTimer *_monitorTimer;
    BOOL _checking;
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
    [_monitorTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Surveillance

- (void)startMonitoring
{
    if (_monitorTimer) return;
    __weak typeof(self) weakSelf = self;
    _monitorTimer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t) { [weakSelf checkExternalChanges]; }];
    _monitorTimer.tolerance = 0.5;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applicationDidBecomeActive:)
                                                 name:NSApplicationDidBecomeActiveNotification object:nil];
}

- (void)applicationDidBecomeActive:(NSNotification *)note { [self checkExternalChanges]; }

- (void)checkExternalChanges
{
    if (_checking || !self.database) return;
    _checking = YES;
    BOOL lockLost = self.editSession && self.lock && !self.lock.isIntact;
    BOOL changed = [self.database hasExternalChanges];
    if (lockLost || (changed && self.editSession)) {
        NSString *reason;
        if (lockLost) {
            NSString *owner = [MGGrampsLock lockOwnerForDirectory:self.database.directoryURL];
            reason = owner ? [NSString stringWithFormat:@"Un autre programme (%@) a forcé le verrou de la base : il l'a sans doute ouverte pour la modifier.", owner]
                           : @"Le verrou de la base a été retiré par un autre programme.";
        } else {
            reason = @"La base a été modifiée par un autre programme (Gramps, ou une version arrivée d'un autre Mac par iCloud).";
        }
        [self becomeReadOnly:reason];
    }
    if (changed) {
        NSError *error = nil;
        if ([self.database reloadAfterExternalChange:&error]) {
            [self.database reloadTreeName];
            [self loadIndexes];
            NSString *current = self.history.current;
            if (current && !_summariesByHandle[current]) [self.history goTo:[self initialPersonHandle]];
            [[NSNotificationCenter defaultCenter] postNotificationName:MGTreeSessionDidReloadNotification object:self
                                                              userInfo:@{MGExternalChangeKey: @YES}];
        } else {
            NSLog(@"McGen : relecture de la base impossible : %@", error);
        }
    }
    _checking = NO;
}

- (BOOL)canResumeEditing
{
    return !self.editSession && self.readOnlyReason && !self.database.readOnly
        && ![MGGrampsLock lockOwnerForDirectory:self.database.directoryURL];
}

- (BOOL)resumeEditing:(NSError **)error
{
    if (!self.canResumeEditing) return NO;
    MGGrampsLock *lock = [[MGGrampsLock alloc] initWithDirectoryURL:self.database.directoryURL];
    if (![lock acquireForcing:NO error:error]) return NO;
    _lock = lock;
    // Relire d'abord ce que l'autre programme a écrit.
    if (self.database.hasExternalChanges) {
        [self.database reloadAfterExternalChange:NULL];
        [self.database reloadTreeName];
        [self loadIndexes];
    }
    _editSession = [[MGEditSession alloc] initWithDatabase:self.database config:[MGGrampsConfig defaultConfig] coordinated:self.isCloud];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(databaseDidChange:)
                                                 name:MGDatabaseDidChangeNotification object:_editSession];
    _readOnlyReason = nil;
    [[NSNotificationCenter defaultCenter] postNotificationName:MGTreeSessionDidReloadNotification object:self userInfo:@{MGExternalChangeKey: @YES}];
    return YES;
}

- (void)becomeReadOnly:(NSString *)reason
{
    if (!self.editSession) return;
    [self.editSession.undoManager removeAllActions];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:MGDatabaseDidChangeNotification object:_editSession];
    _editSession = nil;
    _readOnlyReason = [reason copy];
    [[NSNotificationCenter defaultCenter] postNotificationName:MGTreeSessionDidBecomeReadOnlyNotification object:self
                                                      userInfo:@{MGReadOnlyReasonKey: reason}];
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
    [_monitorTimer invalidate];
    _monitorTimer = nil;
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
