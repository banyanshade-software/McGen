//
//  MGMainWindowController.m
//  McGen
//

#import "MGMainWindowController.h"
#import "MGTreeViewController.h"
#import "MGFanViewController.h"
#import "MGPersonListViewController.h"
#import "MGPersonSheetViewController.h"

NSNotificationName const MGMainWindowDidCloseNotification = @"MGMainWindowDidCloseNotification";

static NSToolbarItemIdentifier const MGToolbarNavigation = @"navigation";
static NSToolbarItemIdentifier const MGToolbarHome = @"home";
static NSToolbarItemIdentifier const MGToolbarPane = @"pane";
static NSToolbarItemIdentifier const MGToolbarStatus = @"status";
static NSToolbarItemIdentifier const MGToolbarSplit = @"split";
static NSString *const MGLeftPaneDefaultsKey = @"MGLeftPaneTab";
static void *MGHistoryContext = &MGHistoryContext;

#pragma mark - Vue provisoire des onglets non encore réalisés

@interface MGPlaceholderViewController : NSViewController
- (instancetype)initWithText:(NSString *)text;
@end

@implementation MGPlaceholderViewController {
    NSString *_text;
}
- (instancetype)initWithText:(NSString *)text
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) _text = text;
    return self;
}
- (void)loadView
{
    NSView *v = [[NSView alloc] init];
    NSTextField *l = [NSTextField wrappingLabelWithString:_text];
    l.alignment = NSTextAlignmentCenter;
    l.textColor = [NSColor secondaryLabelColor];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    [v addSubview:l];
    [NSLayoutConstraint activateConstraints:@[
        [l.centerXAnchor constraintEqualToAnchor:v.centerXAnchor],
        [l.centerYAnchor constraintEqualToAnchor:v.centerYAnchor],
        [l.widthAnchor constraintLessThanOrEqualToAnchor:v.widthAnchor constant:-40],
    ]];
    self.view = v;
}
@end

#pragma mark - Fenêtre principale

@interface MGMainWindowController () <NSToolbarDelegate, NSWindowDelegate, NSMenuItemValidation>
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) NSSplitViewController *splitController;
@property (nonatomic, strong) NSTabViewController *leftTabs;
@property (nonatomic, strong) MGTreeViewController *treeController;
@property (nonatomic, strong) MGFanViewController *fanController;
@property (nonatomic, strong) MGPersonListViewController *listController;
@property (nonatomic, strong) MGPersonSheetViewController *sheetController;
@property (nonatomic, strong) NSSegmentedControl *navigationControl;
@property (nonatomic, strong) NSSegmentedControl *paneControl;
@property (nonatomic, strong) NSButton *homeButton;
@end

@implementation MGMainWindowController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1100, 720)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered defer:NO];
    window.minSize = NSMakeSize(700, 420);
    window.releasedWhenClosed = NO;
    window.tabbingMode = NSWindowTabbingModeDisallowed;
    self = [super initWithWindow:window];
    if (self) {
        _session = session;
        window.delegate = self;
        window.title = session.database.treeName;
        if (@available(macOS 11.0, *)) {
            NSMutableArray *status = [NSMutableArray arrayWithObject:@"Lecture seule"];
            if (!session.lock) [status addObject:@"sans verrou"];
            if (session.isCloud) [status addObject:@"iCloud"];
            window.subtitle = [status componentsJoinedByString:@" · "];
        }
        [self buildContent];
        [self buildToolbar];
        [window center];
        window.frameAutosaveName = @"MGMainWindow";

        [session.history addObserver:self forKeyPath:@"current" options:0 context:MGHistoryContext];
        [session.history resetTo:[session initialPersonHandle]];
    }
    return self;
}

- (void)dealloc
{
    [_session.history removeObserver:self forKeyPath:@"current" context:MGHistoryContext];
}

- (void)buildContent
{
    __weak typeof(self) weakSelf = self;
    self.treeController = [[MGTreeViewController alloc] initWithSession:self.session];
    self.treeController.personChosen = ^(NSString *handle) { [weakSelf goToPerson:handle]; };
    self.fanController = [[MGFanViewController alloc] initWithSession:self.session];
    self.fanController.personChosen = ^(NSString *handle) { [weakSelf goToPerson:handle]; };
    self.fanController.tooltipProvider = ^NSString *(NSString *handle) { return [weakSelf.treeController tooltipForHandle:handle]; };
    self.listController = [[MGPersonListViewController alloc] initWithSession:self.session];
    self.listController.personChosen = ^(NSString *handle) { [weakSelf goToPerson:handle]; };
    self.sheetController = [[MGPersonSheetViewController alloc] initWithSession:self.session];
    self.sheetController.personChosen = ^(NSString *handle) { [weakSelf goToPerson:handle]; };

    self.leftTabs = [[NSTabViewController alloc] init];
    self.leftTabs.tabStyle = NSTabViewControllerTabStyleUnspecified;
    NSArray *panes = @[
        self.treeController,
        self.fanController,
        self.listController,
        [[MGPlaceholderViewController alloc] initWithText:@"Carte des lieux\nà venir — V1"],
    ];
    for (NSViewController *vc in panes) [self.leftTabs addChildViewController:vc];

    NSSplitViewItem *left = [NSSplitViewItem splitViewItemWithViewController:self.leftTabs];
    left.minimumThickness = 280;
    left.canCollapse = NO;
    left.holdingPriority = NSLayoutPriorityDefaultLow + 10;   // le panneau de droite absorbe le redimensionnement
    NSSplitViewItem *right = [NSSplitViewItem splitViewItemWithViewController:self.sheetController];
    right.minimumThickness = 360;
    right.canCollapse = NO;

    self.splitController = [[NSSplitViewController alloc] init];
    self.splitController.splitView.vertical = YES;
    self.splitController.splitView.dividerStyle = NSSplitViewDividerStyleThin;
    [self.splitController addSplitViewItem:left];
    [self.splitController addSplitViewItem:right];
    self.splitController.splitView.autosaveName = @"MGMainSplit";   // position du séparateur mémorisée
    self.window.contentViewController = self.splitController;

    NSInteger pane = MGLeftPaneList;
    if ([[NSUserDefaults standardUserDefaults] objectForKey:MGLeftPaneDefaultsKey]) {
        pane = [[NSUserDefaults standardUserDefaults] integerForKey:MGLeftPaneDefaultsKey];
    }
    [self showLeftPane:MIN(MAX(pane, 0), 3)];
}

#pragma mark - Barre d'outils

- (void)buildToolbar
{
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"MGMainToolbar"];
    toolbar.delegate = self;
    toolbar.displayMode = NSToolbarDisplayModeIconOnly;
    toolbar.allowsUserCustomization = NO;
    self.window.toolbar = toolbar;
    if (@available(macOS 11.0, *)) self.window.toolbarStyle = NSWindowToolbarStyleUnified;
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
    // Le choix de la vue est au-dessus du panneau de gauche, qu'il commande ; la navigation
    // (personne active) au-dessus de la fiche. Le séparateur suit celui des deux panneaux.
    return @[NSToolbarFlexibleSpaceItemIdentifier, MGToolbarPane, NSToolbarFlexibleSpaceItemIdentifier,
             MGToolbarSplit, MGToolbarNavigation, MGToolbarHome, NSToolbarFlexibleSpaceItemIdentifier];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
    return [self toolbarDefaultItemIdentifiers:toolbar];
}

static NSImage *SymbolImage(NSString *symbol, NSString *fallback, NSString *description)
{
    NSImage *image = nil;
    if (@available(macOS 11.0, *)) image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:description];
    if (!image && fallback) image = [NSImage imageNamed:fallback];
    return image;
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)identifier willBeInsertedIntoToolbar:(BOOL)flag
{
    if ([identifier isEqualToString:MGToolbarSplit]) {
        return [NSTrackingSeparatorToolbarItem trackingSeparatorToolbarItemWithIdentifier:identifier
                                                                                splitView:self.splitController.splitView
                                                                           dividerIndex:0];
    }
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:identifier];
    if ([identifier isEqualToString:MGToolbarNavigation]) {
        NSSegmentedControl *nav = [NSSegmentedControl segmentedControlWithImages:@[
            SymbolImage(@"chevron.left", NSImageNameGoBackTemplate, @"Précédent"),
            SymbolImage(@"chevron.right", NSImageNameGoForwardTemplate, @"Suivant")]
                                                                   trackingMode:NSSegmentSwitchTrackingMomentary
                                                                         target:self action:@selector(navigationClicked:)];
        [nav setToolTip:@"Précédent (⌘[)" forSegment:0];
        [nav setToolTip:@"Suivant (⌘])" forSegment:1];
        self.navigationControl = nav;
        item.view = nav;
        item.label = @"Précédent / Suivant";
    } else if ([identifier isEqualToString:MGToolbarHome]) {
        NSButton *home = [NSButton buttonWithImage:SymbolImage(@"house", NSImageNameHomeTemplate, @"Personne de référence")
                                            target:self action:@selector(goHome:)];
        home.bezelStyle = NSBezelStyleTexturedRounded;
        home.toolTip = @"Personne de référence (⇧⌘H)";
        self.homeButton = home;
        item.view = home;
        item.label = @"Accueil";
    } else if ([identifier isEqualToString:MGToolbarPane]) {
        NSSegmentedControl *pane = [NSSegmentedControl segmentedControlWithLabels:@[@"Arbre", @"Roue", @"Liste", @"Carte"]
                                                                     trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                           target:self action:@selector(selectLeftPane:)];
        pane.selectedSegment = self.leftTabs.selectedTabViewItemIndex;
        self.paneControl = pane;
        item.view = pane;
        item.label = @"Vue";
    }
    [self updateNavigationControls];
    return item;
}

- (void)navigationClicked:(NSSegmentedControl *)sender
{
    if (sender.selectedSegment == 0) [self goBack:sender];
    else [self goForward:sender];
}

- (void)updateNavigationControls
{
    MGNavigationHistory *h = self.session.history;
    [self.navigationControl setEnabled:h.canGoBack forSegment:0];
    [self.navigationControl setEnabled:h.canGoForward forSegment:1];
    self.homeButton.enabled = self.session.database.defaultPersonHandle != nil;
}

#pragma mark - Navigation

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    if (context != MGHistoryContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    NSString *current = self.session.history.current;
    [self.sheetController showPerson:current];
    [self.listController revealPerson:current];
    [self.treeController showPerson:current animated:YES];
    [self.fanController showPerson:current animated:YES];
    [self updateNavigationControls];
}

- (void)goToPerson:(NSString *)handle
{
    [self.session.history goTo:handle];
}

- (IBAction)goBack:(id)sender { [self.session.history goBack]; }
- (IBAction)goForward:(id)sender { [self.session.history goForward]; }

- (IBAction)goHome:(id)sender
{
    NSString *home = self.session.database.defaultPersonHandle;
    if (home) [self goToPerson:home];
}

- (void)showLeftPane:(NSInteger)pane
{
    self.leftTabs.selectedTabViewItemIndex = pane;
    self.paneControl.selectedSegment = pane;
    [[NSUserDefaults standardUserDefaults] setInteger:pane forKey:MGLeftPaneDefaultsKey];
}

- (IBAction)findPerson:(id)sender
{
    // La recherche est dans l'onglet Liste.
    [self showLeftPane:MGLeftPaneList];
    [self.listController focusSearchField];
}

- (IBAction)selectLeftPane:(id)sender
{
    NSInteger pane = [sender isKindOfClass:[NSSegmentedControl class]] ? [sender selectedSegment] : [sender tag];
    [self showLeftPane:pane];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    if (item.action == @selector(goBack:)) return self.session.history.canGoBack;
    if (item.action == @selector(goForward:)) return self.session.history.canGoForward;
    if (item.action == @selector(goHome:)) return self.session.database.defaultPersonHandle != nil;
    if (item.action == @selector(selectLeftPane:)) {
        item.state = (item.tag == self.leftTabs.selectedTabViewItemIndex) ? NSControlStateValueOn : NSControlStateValueOff;
        return YES;
    }
    return YES;
}

#pragma mark - Fermeture

- (void)windowWillClose:(NSNotification *)notification
{
    [self.session close];
    [[NSNotificationCenter defaultCenter] postNotificationName:MGMainWindowDidCloseNotification object:self];
}

@end
