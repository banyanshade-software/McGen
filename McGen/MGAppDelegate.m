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
    [appMenu addItemWithTitle:[NSString stringWithFormat:@"À propos de %@", appName]
                       action:@selector(showAboutWindow:) keyEquivalent:@""].target = self;
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Réglages…" action:@selector(showPreferences:) keyEquivalent:@","].target = self;
    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *services = [appMenu addItemWithTitle:@"Services" action:nil keyEquivalent:@""];
    services.submenu = [[NSMenu alloc] initWithTitle:@"Services"];
    NSApp.servicesMenu = services.submenu;
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:[NSString stringWithFormat:@"Masquer %@", appName] action:@selector(hide:) keyEquivalent:@"h"];
    NSMenuItem *hideOthers = [appMenu addItemWithTitle:@"Masquer les autres" action:@selector(hideOtherApplications:) keyEquivalent:@"h"];
    hideOthers.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    [appMenu addItemWithTitle:@"Tout afficher" action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:[NSString stringWithFormat:@"Quitter %@", appName] action:@selector(terminate:) keyEquivalent:@"q"];
    [mainMenu addItemWithTitle:appName action:nil keyEquivalent:@""].submenu = appMenu;

    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"Fichier"];
    [fileMenu addItemWithTitle:@"Bases Gramps…" action:@selector(showBaseChooser:) keyEquivalent:@"o"].target = self;
    NSMenuItem *other = [fileMenu addItemWithTitle:@"Ouvrir un autre dossier…" action:@selector(openDatabase:) keyEquivalent:@"o"];
    other.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    other.target = self;
    NSMenuItem *recentItem = [fileMenu addItemWithTitle:@"Bases récentes" action:nil keyEquivalent:@""];
    self.recentMenu = [[NSMenu alloc] initWithTitle:@"Bases récentes"];
    self.recentMenu.delegate = self;
    recentItem.submenu = self.recentMenu;
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItemWithTitle:@"Fermer" action:@selector(performClose:) keyEquivalent:@"w"];
    [mainMenu addItemWithTitle:@"Fichier" action:nil keyEquivalent:@""].submenu = fileMenu;

    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Édition"];
    [editMenu addItemWithTitle:@"Annuler" action:NSSelectorFromString(@"undo:") keyEquivalent:@"z"];
    NSMenuItem *redo = [editMenu addItemWithTitle:@"Rétablir" action:NSSelectorFromString(@"redo:") keyEquivalent:@"z"];
    redo.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Couper" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copier" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Coller" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Tout sélectionner" action:@selector(selectAll:) keyEquivalent:@"a"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Rechercher une personne…" action:@selector(findPerson:) keyEquivalent:@"f"];
    [mainMenu addItemWithTitle:@"Édition" action:nil keyEquivalent:@""].submenu = editMenu;

    NSMenu *personMenu = [[NSMenu alloc] initWithTitle:@"Personne"];
    NSMenuItem *newPerson = [personMenu addItemWithTitle:@"Nouvelle personne…" action:@selector(newPerson:) keyEquivalent:@"n"];
    newPerson.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [personMenu addItemWithTitle:@"Modifier la personne…" action:@selector(editPerson:) keyEquivalent:@"e"];
    [personMenu addItem:[NSMenuItem separatorItem]];
    [personMenu addItemWithTitle:@"Ajouter le père…" action:@selector(addFather:) keyEquivalent:@""];
    [personMenu addItemWithTitle:@"Ajouter la mère…" action:@selector(addMother:) keyEquivalent:@""];
    [personMenu addItemWithTitle:@"Ajouter un conjoint…" action:@selector(addSpouse:) keyEquivalent:@""];
    [personMenu addItemWithTitle:@"Ajouter un enfant…" action:@selector(addChild:) keyEquivalent:@""];
    [personMenu addItemWithTitle:@"Ajouter un frère ou une sœur…" action:@selector(addSibling:) keyEquivalent:@""];
    [personMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *addFact = [personMenu addItemWithTitle:@"Ajouter un fait…" action:NSSelectorFromString(@"addFact:") keyEquivalent:@"f"];
    addFact.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    [personMenu addItem:[NSMenuItem separatorItem]];
    [personMenu addItemWithTitle:@"Définir comme personne de référence" action:@selector(setHomePerson:) keyEquivalent:@""];
    [personMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *deletePerson = [personMenu addItemWithTitle:@"Supprimer la personne…" action:@selector(deletePerson:) keyEquivalent:@"\b"];
    deletePerson.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    [mainMenu addItemWithTitle:@"Personne" action:nil keyEquivalent:@""].submenu = personMenu;

    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:@"Présentation"];
    NSArray *panes = @[@"Arbre", @"Roue", @"Liste", @"Carte", @"Sources"];
    for (NSUInteger i = 0; i < panes.count; i++) {
        NSMenuItem *item = [viewMenu addItemWithTitle:panes[i] action:@selector(selectLeftPane:)
                                        keyEquivalent:[NSString stringWithFormat:@"%lu", (unsigned long)i + 1]];
        item.tag = (NSInteger)i;
    }
    [viewMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *fullScreen = [viewMenu addItemWithTitle:@"Plein écran" action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
    fullScreen.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagControl;
    [mainMenu addItemWithTitle:@"Présentation" action:nil keyEquivalent:@""].submenu = viewMenu;

    NSMenu *goMenu = [[NSMenu alloc] initWithTitle:@"Aller"];
    [goMenu addItemWithTitle:@"Précédent" action:@selector(goBack:) keyEquivalent:@"["];
    [goMenu addItemWithTitle:@"Suivant" action:@selector(goForward:) keyEquivalent:@"]"];
    [goMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *home = [goMenu addItemWithTitle:@"Personne de référence" action:@selector(goHome:) keyEquivalent:@"h"];
    home.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [mainMenu addItemWithTitle:@"Aller" action:nil keyEquivalent:@""].submenu = goMenu;

    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:@"Fenêtre"];
    [windowMenu addItemWithTitle:@"Placer dans le Dock" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [windowMenu addItemWithTitle:@"Réduire/agrandir" action:@selector(performZoom:) keyEquivalent:@""];
    [mainMenu addItemWithTitle:@"Fenêtre" action:nil keyEquivalent:@""].submenu = windowMenu;
    NSApp.windowsMenu = windowMenu;

    return mainMenu;
}

#pragma mark - À propos

+ (NSString *)versionStringWithInfo:(NSDictionary *)info
{
    return [NSString stringWithFormat:@"Version %@ (Build %@)",
            info[@"CFBundleShortVersionString"] ?: @"?", info[@"CFBundleVersion"] ?: @"?"];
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
