//
//  MGAppDelegate.m
//  McGen
//
//  Menus, ouverture des bases (fenêtre de choix, dossier quelconque, bases récentes),
//  réouverture de la dernière base au lancement, fenêtre À propos.
//

#import "MGAppDelegate.h"
#import "MGAboutWindowController.h"
#import "MGBaseChooserWindowController.h"
#import "MGMainWindowController.h"
#import "MGTreeOpener.h"
#import "MGTreeInfo.h"
#import "MGGrampsConfig.h"
#import "MGPreferencesWindowController.h"

static NSString *const MGLastDatabasePathKey = @"MGLastDatabasePath";
static NSString *const MGRecentDatabasesKey = @"MGRecentDatabases";
static const NSUInteger MGMaxRecentDatabases = 10;

@interface MGAppDelegate () <MGBaseChooserDelegate, NSMenuDelegate>
@property (nonatomic, strong) MGAboutWindowController *aboutWindowController;
@property (nonatomic, strong, nullable) MGPreferencesWindowController *preferences;
@property (nonatomic, strong) MGBaseChooserWindowController *chooser;
@property (nonatomic, strong) NSMutableArray<MGMainWindowController *> *mainWindows;
@property (nonatomic, strong) NSMenu *recentMenu;
@property (nonatomic) BOOL terminating;
@end

@implementation MGAppDelegate

- (instancetype)init
{
    self = [super init];
    if (self) _mainWindows = [NSMutableArray array];
    return self;
}

#pragma mark - Cycle de vie

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    [NSApp setMainMenu:[self buildMainMenu]];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(mainWindowDidClose:)
                                                 name:MGMainWindowDidCloseNotification object:nil];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    // Réouverture de la dernière base ; à défaut, fenêtre de choix.
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{MGReopenLastDatabaseKey: @YES}];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(mainWindowChanged:)
                                                 name:NSWindowDidBecomeMainNotification object:nil];
    NSString *last = [[NSUserDefaults standardUserDefaults] stringForKey:MGLastDatabasePathKey];
    if (last && [[NSUserDefaults standardUserDefaults] boolForKey:MGReopenLastDatabaseKey] && [MGGrampsDatabase isGrampsDatabaseDirectory:[NSURL fileURLWithPath:last isDirectory:YES]]) {
        if ([self openTreeAtURL:[NSURL fileURLWithPath:last isDirectory:YES] quiet:YES]) return;
    }
    [self showBaseChooser:nil];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return NO;
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag
{
    if (!flag) [self showBaseChooser:nil];
    return YES;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    self.terminating = YES;
    // Fermer les fenêtres retire les verrous Gramps.
    for (MGMainWindowController *wc in [self.mainWindows copy]) [wc close];
}

- (void)mainWindowDidClose:(NSNotification *)notification
{
    [self.mainWindows removeObject:notification.object];
    if (self.preferences) self.preferences.session = [self activeSession];
    if (!self.terminating && !self.mainWindows.count) [self showBaseChooser:nil];
    [self.chooser reload];
}

#pragma mark - Ouverture des bases

- (MGMainWindowController *)windowForTreeAtURL:(NSURL *)url
{
    NSString *path = url.path.stringByStandardizingPath;
    for (MGMainWindowController *wc in self.mainWindows) {
        if ([wc.session.database.directoryURL.path.stringByStandardizingPath isEqualToString:path]) return wc;
    }
    return nil;
}

- (BOOL)openTreeAtURL:(NSURL *)url quiet:(BOOL)quiet
{
    MGMainWindowController *existing = [self windowForTreeAtURL:url];
    if (existing) {
        [existing showWindow:nil];
        return YES;
    }
    MGTreeSession *session = [MGTreeOpener openTreeAtURL:url quiet:quiet];
    if (!session) return NO;
    MGMainWindowController *wc = [[MGMainWindowController alloc] initWithSession:session];
    [self.mainWindows addObject:wc];
    [wc showWindow:nil];
    [self noteRecentTree:url];
    [self.chooser close];
    return YES;
}

- (IBAction)showBaseChooser:(id)sender
{
    NSURL *dir = [MGGrampsConfig defaultConfig].databaseDirectoryURL;
    if (!self.chooser || ![self.chooser.databasesDirectoryURL isEqual:dir]) {
        self.chooser = [[MGBaseChooserWindowController alloc] initWithDatabasesDirectory:dir];
        self.chooser.delegate = self;
    }
    [self.chooser reload];
    [self.chooser showWindow:nil];
}

- (IBAction)openDatabase:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.message = @"Choisissez le dossier d'un arbre Gramps (il contient sqlite.db).";
    panel.prompt = @"Ouvrir";
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.allowsMultipleSelection = NO;
    panel.directoryURL = [MGGrampsConfig defaultConfig].databaseDirectoryURL;
    if ([panel runModal] != NSModalResponseOK) return;
    [self openTreeAtURL:panel.URL quiet:NO];
}

- (void)baseChooser:(MGBaseChooserWindowController *)chooser didChooseTreeAtURL:(NSURL *)directoryURL
{
    [self openTreeAtURL:directoryURL quiet:NO];
}

- (void)baseChooserWantsOtherFolder:(MGBaseChooserWindowController *)chooser
{
    [self openDatabase:chooser];
}

#pragma mark - Bases récentes

- (void)noteRecentTree:(NSURL *)url
{
    NSString *path = url.path.stringByStandardizingPath;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableArray *recent = [[defaults stringArrayForKey:MGRecentDatabasesKey] mutableCopy] ?: [NSMutableArray array];
    [recent removeObject:path];
    [recent insertObject:path atIndex:0];
    while (recent.count > MGMaxRecentDatabases) [recent removeLastObject];
    [defaults setObject:recent forKey:MGRecentDatabasesKey];
    [defaults setObject:path forKey:MGLastDatabasePathKey];
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    if (menu != self.recentMenu) return;
    [menu removeAllItems];
    NSArray<NSString *> *recent = [[NSUserDefaults standardUserDefaults] stringArrayForKey:MGRecentDatabasesKey];
    for (NSString *path in recent) {
        MGTreeInfo *info = [MGTreeInfo treeInfoForDirectory:[NSURL fileURLWithPath:path isDirectory:YES]];
        if (!info) continue;
        NSMenuItem *item = [menu addItemWithTitle:info.name action:@selector(openRecent:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = path;
        item.toolTip = path;
    }
    if (!menu.numberOfItems) [menu addItemWithTitle:@"Aucune base récente" action:nil keyEquivalent:@""].enabled = NO;
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:@"Effacer le menu" action:@selector(clearRecent:) keyEquivalent:@""].target = self;
}

- (void)openRecent:(NSMenuItem *)sender
{
    [self openTreeAtURL:[NSURL fileURLWithPath:sender.representedObject isDirectory:YES] quiet:NO];
}

- (void)clearRecent:(id)sender
{
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:MGRecentDatabasesKey];
}

#pragma mark - Menus

- (NSMenu *)buildMainMenu
{
    NSString *appName = [NSBundle mainBundle].infoDictionary[@"CFBundleName"] ?: @"McGen";
    NSMenu *mainMenu = [[NSMenu alloc] init];

    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:appName];
    [appMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"À propos de %@", @"menu"), appName]
                       action:@selector(showAboutWindow:) keyEquivalent:@""].target = self;
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:NSLocalizedString(@"Réglages…", @"menu") action:@selector(showPreferences:) keyEquivalent:@","].target = self;
    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *services = [appMenu addItemWithTitle:NSLocalizedString(@"Services", @"menu") action:nil keyEquivalent:@""];
    services.submenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Services", @"menu")];
    NSApp.servicesMenu = services.submenu;
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Masquer %@", @"menu"), appName] action:@selector(hide:) keyEquivalent:@"h"];
    NSMenuItem *hideOthers = [appMenu addItemWithTitle:NSLocalizedString(@"Masquer les autres", @"menu") action:@selector(hideOtherApplications:) keyEquivalent:@"h"];
    hideOthers.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    [appMenu addItemWithTitle:NSLocalizedString(@"Tout afficher", @"menu") action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Quitter %@", @"menu"), appName] action:@selector(terminate:) keyEquivalent:@"q"];
    [mainMenu addItemWithTitle:appName action:nil keyEquivalent:@""].submenu = appMenu;

    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Fichier", @"menu")];
    [fileMenu addItemWithTitle:NSLocalizedString(@"Bases Gramps…", @"menu") action:@selector(showBaseChooser:) keyEquivalent:@"o"].target = self;
    NSMenuItem *other = [fileMenu addItemWithTitle:NSLocalizedString(@"Ouvrir un autre dossier…", @"menu") action:@selector(openDatabase:) keyEquivalent:@"o"];
    other.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    other.target = self;
    NSMenuItem *recentItem = [fileMenu addItemWithTitle:NSLocalizedString(@"Bases récentes", @"menu") action:nil keyEquivalent:@""];
    self.recentMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Bases récentes", @"menu")];
    self.recentMenu.delegate = self;
    recentItem.submenu = self.recentMenu;
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItemWithTitle:NSLocalizedString(@"Afficher la base dans le Finder", @"menu") action:NSSelectorFromString(@"revealDatabase:") keyEquivalent:@""];
    [fileMenu addItemWithTitle:NSLocalizedString(@"Reprendre la modification", @"menu") action:NSSelectorFromString(@"resumeEditing:") keyEquivalent:@""];
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItemWithTitle:NSLocalizedString(@"Fermer", @"menu") action:@selector(performClose:) keyEquivalent:@"w"];
    [mainMenu addItemWithTitle:NSLocalizedString(@"Fichier", @"menu") action:nil keyEquivalent:@""].submenu = fileMenu;

    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Édition", @"menu")];
    [editMenu addItemWithTitle:NSLocalizedString(@"Annuler", @"menu") action:NSSelectorFromString(@"undo:") keyEquivalent:@"z"];
    NSMenuItem *redo = [editMenu addItemWithTitle:NSLocalizedString(@"Rétablir", @"menu") action:NSSelectorFromString(@"redo:") keyEquivalent:@"z"];
    redo.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:NSLocalizedString(@"Couper", @"menu") action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Copier", @"menu") action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Coller", @"menu") action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:NSLocalizedString(@"Tout sélectionner", @"menu") action:@selector(selectAll:) keyEquivalent:@"a"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:NSLocalizedString(@"Rechercher une personne…", @"menu") action:@selector(findPerson:) keyEquivalent:@"f"];
    [mainMenu addItemWithTitle:NSLocalizedString(@"Édition", @"menu") action:nil keyEquivalent:@""].submenu = editMenu;

    NSMenu *personMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Personne", @"menu")];
    NSMenuItem *newPerson = [personMenu addItemWithTitle:NSLocalizedString(@"Nouvelle personne…", @"menu") action:@selector(newPerson:) keyEquivalent:@"n"];
    newPerson.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [personMenu addItemWithTitle:NSLocalizedString(@"Modifier la personne…", @"menu") action:@selector(editPerson:) keyEquivalent:@"e"];
    [personMenu addItem:[NSMenuItem separatorItem]];
    [personMenu addItemWithTitle:NSLocalizedString(@"Ajouter le père…", @"menu") action:@selector(addFather:) keyEquivalent:@""];
    [personMenu addItemWithTitle:NSLocalizedString(@"Ajouter la mère…", @"menu") action:@selector(addMother:) keyEquivalent:@""];
    [personMenu addItemWithTitle:NSLocalizedString(@"Ajouter un conjoint…", @"menu") action:@selector(addSpouse:) keyEquivalent:@""];
    [personMenu addItemWithTitle:NSLocalizedString(@"Ajouter un enfant…", @"menu") action:@selector(addChild:) keyEquivalent:@""];
    [personMenu addItemWithTitle:NSLocalizedString(@"Ajouter un frère ou une sœur…", @"menu") action:@selector(addSibling:) keyEquivalent:@""];
    [personMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *addFact = [personMenu addItemWithTitle:NSLocalizedString(@"Ajouter un fait…", @"menu") action:NSSelectorFromString(@"addFact:") keyEquivalent:@"f"];
    addFact.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    [personMenu addItem:[NSMenuItem separatorItem]];
    [personMenu addItemWithTitle:NSLocalizedString(@"Définir comme personne de référence", @"menu") action:@selector(setHomePerson:) keyEquivalent:@""];
    [personMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *deletePerson = [personMenu addItemWithTitle:NSLocalizedString(@"Supprimer la personne…", @"menu") action:@selector(deletePerson:) keyEquivalent:@"\b"];
    deletePerson.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    [mainMenu addItemWithTitle:NSLocalizedString(@"Personne", @"menu") action:nil keyEquivalent:@""].submenu = personMenu;

    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Présentation", @"menu")];
    NSArray *panes = @[NSLocalizedString(@"Arbre", @"vue"), NSLocalizedString(@"Roue", @"vue"), NSLocalizedString(@"Liste", @"vue"), NSLocalizedString(@"Carte", @"vue"), NSLocalizedString(@"Sources", @"vue")];
    for (NSUInteger i = 0; i < panes.count; i++) {
        NSMenuItem *item = [viewMenu addItemWithTitle:panes[i] action:@selector(selectLeftPane:)
                                        keyEquivalent:[NSString stringWithFormat:@"%lu", (unsigned long)i + 1]];
        item.tag = (NSInteger)i;
    }
    [viewMenu addItem:[NSMenuItem separatorItem]];
    [viewMenu addItemWithTitle:NSLocalizedString(@"Agrandir", @"menu") action:NSSelectorFromString(@"zoomIn:") keyEquivalent:@"+"];
    [viewMenu addItemWithTitle:NSLocalizedString(@"Réduire", @"menu") action:NSSelectorFromString(@"zoomOut:") keyEquivalent:@"-"];
    [viewMenu addItemWithTitle:NSLocalizedString(@"Taille ajustée", @"menu") action:NSSelectorFromString(@"resetZoom:") keyEquivalent:@"0"];
    [viewMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *toolbar = [viewMenu addItemWithTitle:NSLocalizedString(@"Masquer la barre d'outils", @"menu") action:@selector(toggleToolbarShown:) keyEquivalent:@"t"];
    toolbar.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    NSMenuItem *fullScreen = [viewMenu addItemWithTitle:NSLocalizedString(@"Plein écran", @"menu") action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
    fullScreen.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagControl;
    [mainMenu addItemWithTitle:NSLocalizedString(@"Présentation", @"menu") action:nil keyEquivalent:@""].submenu = viewMenu;

    NSMenu *goMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Aller", @"menu")];
    [goMenu addItemWithTitle:NSLocalizedString(@"Précédent", @"menu") action:@selector(goBack:) keyEquivalent:@"["];
    [goMenu addItemWithTitle:NSLocalizedString(@"Suivant", @"menu") action:@selector(goForward:) keyEquivalent:@"]"];
    [goMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *home = [goMenu addItemWithTitle:NSLocalizedString(@"Personne de référence", @"menu") action:@selector(goHome:) keyEquivalent:@"h"];
    home.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [mainMenu addItemWithTitle:NSLocalizedString(@"Aller", @"menu") action:nil keyEquivalent:@""].submenu = goMenu;

    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Fenêtre", @"menu")];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Placer dans le Dock", @"menu") action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Réduire/agrandir", @"menu") action:@selector(performZoom:) keyEquivalent:@""];
    [windowMenu addItem:[NSMenuItem separatorItem]];
    [windowMenu addItemWithTitle:NSLocalizedString(@"Tout ramener au premier plan", @"menu") action:@selector(arrangeInFront:) keyEquivalent:@""];
    [mainMenu addItemWithTitle:NSLocalizedString(@"Fenêtre", @"menu") action:nil keyEquivalent:@""].submenu = windowMenu;
    NSApp.windowsMenu = windowMenu;

    NSMenu *helpMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Aide", @"menu")];
    [helpMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Aide %@", @"menu"), appName] action:@selector(showHelp:) keyEquivalent:@"?"].target = self;
    [helpMenu addItemWithTitle:NSLocalizedString(@"Site de Gramps", @"menu") action:@selector(showGrampsSite:) keyEquivalent:@""].target = self;
    [mainMenu addItemWithTitle:NSLocalizedString(@"Aide", @"menu") action:nil keyEquivalent:@""].submenu = helpMenu;
    NSApp.helpMenu = helpMenu;

    return mainMenu;
}

#pragma mark - Aide

- (IBAction)showHelp:(id)sender
{
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"https://github.com/banyanshade-software/McGen#readme"]];
}

- (IBAction)showGrampsSite:(id)sender
{
    [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"https://gramps-project.org"]];
}

#pragma mark - À propos

+ (NSString *)versionStringWithInfo:(NSDictionary *)info
{
    NSString *s = [NSString stringWithFormat:NSLocalizedString(@"Version %@ (build %@)", @"À propos"),
                   info[@"CFBundleShortVersionString"] ?: @"?", info[@"CFBundleVersion"] ?: @"?"];
    // Date de compilation (tools/stamp-version.sh), au format long de la langue de l'utilisateur.
    NSString *day = info[@"MGBuildDate"];
    if (day.length) {
        NSDateFormatter *iso = [[NSDateFormatter alloc] init];
        iso.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        iso.dateFormat = @"yyyy-MM-dd";
        NSDate *date = [iso dateFromString:day];
        if (date) s = [s stringByAppendingFormat:@" — %@", [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterLongStyle timeStyle:NSDateFormatterNoStyle]];
    }
    return s;
}

- (MGAboutWindowController *)aboutWindowController
{
    if (!_aboutWindowController) {
        _aboutWindowController = [[MGAboutWindowController alloc] init];
        _aboutWindowController.appVersion = [MGAppDelegate versionStringWithInfo:[NSBundle mainBundle].infoDictionary];
        _aboutWindowController.appWebsiteURL = [NSURL URLWithString:@"https://github.com/banyanshade-software/McGen"];
    }
    return _aboutWindowController;
}

#pragma mark - Préférences

- (MGTreeSession *)activeSession
{
    for (MGMainWindowController *wc in self.mainWindows) if (wc.window.isMainWindow) return wc.session;
    return self.mainWindows.lastObject.session;
}

- (IBAction)showPreferences:(id)sender
{
    if (!self.preferences) self.preferences = [[MGPreferencesWindowController alloc] init];
    self.preferences.session = [self activeSession];
    [self.preferences showWindow:sender];
    [self.preferences.window makeKeyAndOrderFront:sender];
}

- (void)mainWindowChanged:(NSNotification *)note
{
    if (self.preferences) self.preferences.session = [self activeSession];
}

- (IBAction)showAboutWindow:(id)sender
{
    [self.aboutWindowController showWindow:sender];
    [self.aboutWindowController.window makeKeyAndOrderFront:sender];
}

@end
