//
//  MGAppDelegate.m
//  McGen
//
//  L0.1 : application minimale (menus, À propos, ouverture d'une base en lecture seule
//  avec un résumé de son contenu). L'interface cible arrive avec L0.2.
//

#import "MGAppDelegate.h"
#import "MGAboutWindowController.h"
#import "MGGrampsDatabase.h"
#import "MGGrampsConfig.h"

@interface MGAppDelegate ()
@property (nonatomic, strong) MGAboutWindowController *aboutWindowController;
@property (nonatomic, strong) NSMutableArray<NSWindow *> *databaseWindows;
@property (nonatomic, strong) NSMutableArray<MGGrampsDatabase *> *databases;
@end

@implementation MGAppDelegate

- (instancetype)init
{
    self = [super init];
    if (self) {
        _databaseWindows = [NSMutableArray array];
        _databases = [NSMutableArray array];
    }
    return self;
}

- (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    [NSApp setMainMenu:[self buildMainMenu]];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    [self openDatabase:nil];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    return NO;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    for (MGGrampsDatabase *db in self.databases) [db close];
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
    [fileMenu addItemWithTitle:@"Ouvrir une base…" action:@selector(openDatabase:) keyEquivalent:@"o"].target = self;
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItemWithTitle:@"Fermer" action:@selector(performClose:) keyEquivalent:@"w"];
    [mainMenu addItemWithTitle:@"Fichier" action:nil keyEquivalent:@""].submenu = fileMenu;

    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Édition"];
    [editMenu addItemWithTitle:@"Copier" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Tout sélectionner" action:@selector(selectAll:) keyEquivalent:@"a"];
    [mainMenu addItemWithTitle:@"Édition" action:nil keyEquivalent:@""].submenu = editMenu;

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

- (IBAction)showAboutWindow:(id)sender
{
    [self.aboutWindowController showWindow:sender];
    [self.aboutWindowController.window makeKeyAndOrderFront:sender];
}

#pragma mark - Ouverture d'une base (provisoire, L0.1)

- (IBAction)openDatabase:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.message = @"Choisissez le dossier d'un arbre Gramps (il contient sqlite.db).";
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.allowsMultipleSelection = NO;
    panel.directoryURL = [MGGrampsConfig defaultConfig].databaseDirectoryURL;
    if ([panel runModal] != NSModalResponseOK) return;

    NSError *error = nil;
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:panel.URL readOnly:YES error:&error];
    if (!db) {
        [[NSAlert alertWithError:error] runModal];
        return;
    }
    [self.databases addObject:db];
    [self showSummaryWindowForDatabase:db];
}

- (void)showSummaryWindowForDatabase:(MGGrampsDatabase *)db
{
    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"Arbre : %@\nDossier : %@\nSchéma Gramps : %ld\n\n", db.treeName, db.directoryURL.path, (long)db.schemaVersion];
    NSDictionary *labels = @{@(MGObjectKindPerson): @"Personnes", @(MGObjectKindFamily): @"Familles",
                             @(MGObjectKindEvent): @"Événements", @(MGObjectKindPlace): @"Lieux",
                             @(MGObjectKindSource): @"Sources", @(MGObjectKindCitation): @"Citations",
                             @(MGObjectKindMedia): @"Médias", @(MGObjectKindNote): @"Notes",
                             @(MGObjectKindRepository): @"Dépôts", @(MGObjectKindTag): @"Étiquettes"};
    for (NSNumber *kind in MGAllObjectKinds()) {
        [text appendFormat:@"%@ : %lu\n", labels[kind], (unsigned long)[db countOfKind:kind.integerValue]];
    }
    MGPerson *home = db.defaultPersonHandle ? [db personWithHandle:db.defaultPersonHandle] : nil;
    if (home) {
        [text appendFormat:@"\nPersonne de référence : %@ %@ (%@)\n",
         home.primaryName.firstName, home.primaryName.primarySurname, home.grampsID];
    }
    [text appendFormat:@"Chemin des médias : %@\n", db.resolvedMediaBaseURL.path];

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 560, 360)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = db.treeName;
    window.releasedWhenClosed = NO;
    NSScrollView *scroll = [NSTextView scrollableTextView];
    NSTextView *textView = scroll.documentView;
    textView.editable = NO;
    textView.font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
    textView.string = text;
    window.contentView = scroll;
    [window center];
    [window makeKeyAndOrderFront:nil];
    [self.databaseWindows addObject:window];
}

@end
