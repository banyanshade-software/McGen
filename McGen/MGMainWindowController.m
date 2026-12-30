//
//  MGMainWindowController.m
//  McGen
//

#import "MGMainWindowController.h"
#import "MGTreeViewController.h"
#import "MGPersonEditViewController.h"
#import "MGFactEditorController.h"
#import "MGFactActions.h"
#import "MGRelativePickerController.h"
#import "MGFanViewController.h"
#import "MGMapViewController.h"
#import "MGPersonListViewController.h"
#import "MGPersonSheetViewController.h"
#import "MGObjectListViewController.h"
#import "MGObjectEditorViewController.h"

NSNotificationName const MGMainWindowDidCloseNotification = @"MGMainWindowDidCloseNotification";

static NSToolbarItemIdentifier const MGToolbarNavigation = @"navigation";
static NSToolbarItemIdentifier const MGToolbarHome = @"home";
static NSToolbarItemIdentifier const MGToolbarPane = @"pane";
static NSToolbarItemIdentifier const MGToolbarEdit = @"edit";
static NSToolbarItemIdentifier const MGToolbarStatus = @"status";
static NSToolbarItemIdentifier const MGToolbarSplit = @"split";
static NSString *const MGLeftPaneDefaultsKey = @"MGLeftPaneTab";
static void *MGHistoryContext = &MGHistoryContext;

#pragma mark - Fenêtre principale

@interface MGMainWindowController () <NSToolbarDelegate, NSWindowDelegate, NSMenuItemValidation>
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) NSSplitViewController *splitController;
@property (nonatomic, strong) NSTabViewController *leftTabs;
@property (nonatomic, strong) MGTreeViewController *treeController;
@property (nonatomic, strong) MGFanViewController *fanController;
@property (nonatomic, strong) MGMapViewController *mapController;
/// Feuille d'édition ouverte (gardée en vie pendant son affichage).
@property (nonatomic, strong, nullable) NSWindowController *activeSheet;
/// Panneau de droite : la fiche, ou l'éditeur en mode édition.
@property (nonatomic, strong) NSViewController *rightPane;
@property (nonatomic, strong) MGObjectListViewController *objectList;
@property (nonatomic, strong) MGObjectEditorViewController *objectEditor;
/// Dernière vue de personnes (arbre, roue, liste, carte), pour y revenir depuis « Sources ».
@property (nonatomic) NSInteger lastPersonPane;
@property (nonatomic, strong, nullable) MGPersonEditViewController *editController;
@property (nonatomic, strong) NSButton *editButton;
@property (nonatomic) BOOL reenterEditingAfterPick;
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
        [self updateSubtitle];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(sessionDidReload:)
                                                     name:MGTreeSessionDidReloadNotification object:session];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(sessionDidBecomeReadOnly:)
                                                     name:MGTreeSessionDidBecomeReadOnlyNotification object:session];
        [session startMonitoring];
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
    self.treeController.contextMenuProvider = ^NSMenu *(NSString *handle) { return [weakSelf contextMenuForPerson:handle]; };
    self.fanController = [[MGFanViewController alloc] initWithSession:self.session];
    self.fanController.personChosen = ^(NSString *handle) { [weakSelf goToPerson:handle]; };
    self.fanController.tooltipProvider = ^NSString *(NSString *handle) { return [weakSelf.treeController tooltipForHandle:handle]; };
    self.listController = [[MGPersonListViewController alloc] initWithSession:self.session];
    self.listController.personChosen = ^(NSString *handle) { [weakSelf goToPerson:handle]; };
    self.sheetController = [[MGPersonSheetViewController alloc] initWithSession:self.session];
    self.sheetController.personChosen = ^(NSString *handle) { [weakSelf goToPerson:handle]; };
    self.mapController = [[MGMapViewController alloc] initWithSession:self.session];
    self.mapController.personChosen = ^(NSString *handle) { [weakSelf goToPerson:handle]; };
    self.sheetController.mapRequested = ^(NSString *handle) {
        [weakSelf goToPerson:handle];
        weakSelf.mapController.scope = MGMapScopePerson;
        [weakSelf showLeftPane:MGLeftPaneMap];
    };
    // Panneau de droite : conteneur de la fiche et, en mode édition, de l'éditeur.
    self.rightPane = [[NSViewController alloc] init];
    self.rightPane.view = [[NSView alloc] init];
    [self.rightPane addChildViewController:self.sheetController];
    [self fillPane:self.sheetController.view];
    // Vue « Sources » : liste à gauche, fiche de l'objet à droite.
    self.objectList = [[MGObjectListViewController alloc] initWithSession:self.session];
    self.objectEditor = [[MGObjectEditorViewController alloc] initWithSession:self.session];
    self.objectList.objectChosen = ^(MGObjectListKind kind, NSString *handle) {
        if (![weakSelf.objectEditor save]) {
            [weakSelf.objectList selectHandle:weakSelf.objectEditor.handle kind:weakSelf.objectEditor.kind];
            return;
        }
        [weakSelf.objectEditor showObject:handle kind:kind];
        [weakSelf updateNavigationControls];
    };
    self.objectList.newObjectRequested = ^(MGObjectListKind kind) {
        if (![weakSelf.objectEditor save]) return;
        [weakSelf.objectList selectHandle:nil kind:kind];
        [weakSelf.objectEditor newObjectOfKind:kind];
    };
    self.objectEditor.saved = ^(MGObjectListKind kind, NSString *handle) {
        [weakSelf.objectList reload];
        [weakSelf.objectList selectHandle:handle kind:kind];
    };
    self.objectEditor.editingChanged = ^(BOOL editing) { [weakSelf updateNavigationControls]; };
    self.objectEditor.personChosen = ^(NSString *handle) {
        [weakSelf showLeftPane:weakSelf.lastPersonPane];
        [weakSelf goToPerson:handle];
    };
    [self.rightPane addChildViewController:self.objectEditor];
    [self fillPane:self.objectEditor.view];
    self.objectEditor.view.hidden = YES;
    self.lastPersonPane = MGLeftPaneTree;

    self.leftTabs = [[NSTabViewController alloc] init];
    self.leftTabs.tabStyle = NSTabViewControllerTabStyleUnspecified;
    NSArray *panes = @[
        self.treeController,
        self.fanController,
        self.listController,
        self.mapController,
        self.objectList,
    ];
    for (NSViewController *vc in panes) [self.leftTabs addChildViewController:vc];

    NSSplitViewItem *left = [NSSplitViewItem splitViewItemWithViewController:self.leftTabs];
    left.minimumThickness = 280;
    left.canCollapse = NO;
    left.holdingPriority = NSLayoutPriorityDefaultLow + 10;   // le panneau de droite absorbe le redimensionnement
    NSSplitViewItem *right = [NSSplitViewItem splitViewItemWithViewController:self.rightPane];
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
    [self showLeftPane:MIN(MAX(pane, 0), MGLeftPaneSources)];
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
             MGToolbarSplit, MGToolbarNavigation, MGToolbarHome, NSToolbarFlexibleSpaceItemIdentifier, MGToolbarEdit];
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
    } else if ([identifier isEqualToString:MGToolbarEdit]) {
        NSButton *edit = [NSButton buttonWithImage:SymbolImage(@"square.and.pencil", nil, @"Modifier") target:self action:@selector(toggleEditMode:)];
        edit.bezelStyle = NSBezelStyleTexturedRounded;
        [edit setButtonType:NSButtonTypePushOnPushOff];
        edit.toolTip = self.session.isEditable ? @"Modifier la personne (⌘E)" : @"Base ouverte en lecture seule";
        edit.enabled = self.session.isEditable;
        self.editButton = edit;
        item.view = edit;
        item.label = @"Modifier";
    } else if ([identifier isEqualToString:MGToolbarPane]) {
        NSSegmentedControl *pane = [NSSegmentedControl segmentedControlWithLabels:@[@"Arbre", @"Roue", @"Liste", @"Carte", @"Sources"]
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
    if (self.showingSources) {
        self.editButton.enabled = self.objectEditor.canEdit;
        self.editButton.state = self.objectEditor.editing ? NSControlStateValueOn : NSControlStateValueOff;
        self.editButton.toolTip = self.session.isEditable ? @"Modifier l'élément affiché (⌘E)" : @"Base ouverte en lecture seule";
    } else {
        self.editButton.enabled = self.session.isEditable && self.session.history.current != nil;
        self.editButton.state = self.editController ? NSControlStateValueOn : NSControlStateValueOff;
        self.editButton.toolTip = self.session.isEditable ? @"Modifier la personne (⌘E)" : @"Base ouverte en lecture seule";
    }
}

#pragma mark - Navigation

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
    if (context != MGHistoryContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    NSString *current = self.session.history.current;
    // Changer de personne pendant l'édition : les modifications sont enregistrées.
    if (self.editController && ![self.editController.personHandle isEqualToString:current ?: @""]) {
        if (![self.editController save]) [self exitEditMode];
    }
    [self.sheetController showPerson:current];
    [self.listController revealPerson:current];
    [self.treeController showPerson:current animated:YES];
    [self.fanController showPerson:current animated:YES];
    [self.mapController showPerson:current];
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
    BOOL sources = pane == MGLeftPaneSources;
    if (!sources) {
        // Quitter « Sources » : la fiche en cours est enregistrée.
        if (self.leftTabs.selectedTabViewItemIndex == MGLeftPaneSources && ![self.objectEditor save]) {
            self.paneControl.selectedSegment = MGLeftPaneSources;
            return;
        }
        self.lastPersonPane = pane;
    } else if (self.editController && ![self.editController save]) {
        self.paneControl.selectedSegment = self.leftTabs.selectedTabViewItemIndex;
        return;
    }
    // Panneau de droite : fiche de l'objet pour « Sources », sinon fiche de la personne.
    self.objectEditor.view.hidden = !sources;
    self.sheetController.view.hidden = sources || self.editController != nil;
    self.leftTabs.selectedTabViewItemIndex = pane;
    self.paneControl.selectedSegment = pane;
    [[NSUserDefaults standardUserDefaults] setInteger:pane forKey:MGLeftPaneDefaultsKey];
    [self updateNavigationControls];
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

#pragma mark - Édition

- (NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)window
{
    return self.session.editSession.undoManager;
}

- (void)updateSubtitle
{
    if (@available(macOS 11.0, *)) {
        NSMutableArray *status = [NSMutableArray array];
        if (!self.session.isEditable) [status addObject:@"Lecture seule"];
        if (self.session.isCloud) [status addObject:@"iCloud"];
        self.window.subtitle = [status componentsJoinedByString:@" · "];
    }
}

/// Verrou forcé ou base modifiée ailleurs : l'édition en cours est abandonnée.
- (void)sessionDidBecomeReadOnly:(NSNotification *)note
{
    BOOL wasEditing = self.editController != nil || self.objectEditor.editing;
    if (self.editController) {
        [self.editController cancel];
        [self exitEditMode];
    }
    self.objectEditor.editing = NO;
    [self.objectEditor showObject:self.objectList.selectedHandle kind:self.objectList.listKind];
    [self updateSubtitle];
    [self updateNavigationControls];
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"La base est maintenant en lecture seule.";
    alert.informativeText = [NSString stringWithFormat:@"%@\n\n%@McGen affiche la base telle qu'elle est enregistrée et la relit quand elle change. "
                             @"Pour la modifier à nouveau, fermez-la dans l'autre programme, puis fermez et rouvrez-la dans McGen.",
                             note.userInfo[MGReadOnlyReasonKey] ?: @"",
                             wasEditing ? @"La modification en cours n'a pas été enregistrée. " : @""];
    __weak typeof(self) weakSelf = self;
    [alert addButtonWithTitle:@"OK"];
    // Base rendue (verrou retiré) : McGen peut reprendre la main.
    if (self.session.canResumeEditing) {
        alert.informativeText = [NSString stringWithFormat:@"%@\n\n%@La base n'est plus verrouillée : si l'autre programme l'a bien fermée, McGen peut reprendre la modification.",
                                 note.userInfo[MGReadOnlyReasonKey] ?: @"", wasEditing ? @"La modification en cours n'a pas été enregistrée. " : @""];
        [alert addButtonWithTitle:@"Reprendre la modification"];
    }
    if (!self.window.isVisible) return;
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r == NSAlertSecondButtonReturn) [weakSelf resumeEditing:nil];
    }];
}

- (IBAction)revealDatabase:(id)sender
{
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[self.session.database.directoryURL]];
}

#pragma mark Zoom (arbre et carte)

- (IBAction)zoomIn:(id)sender
{
    if (self.leftTabs.selectedTabViewItemIndex == MGLeftPaneTree) [self.treeController.treeView zoomIn:sender];
    else if (self.leftTabs.selectedTabViewItemIndex == MGLeftPaneMap) [self.mapController zoomBy:0.5];
}

- (IBAction)zoomOut:(id)sender
{
    if (self.leftTabs.selectedTabViewItemIndex == MGLeftPaneTree) [self.treeController.treeView zoomOut:sender];
    else if (self.leftTabs.selectedTabViewItemIndex == MGLeftPaneMap) [self.mapController zoomBy:2];
}

- (IBAction)resetZoom:(id)sender
{
    if (self.leftTabs.selectedTabViewItemIndex == MGLeftPaneTree) [self.treeController.treeView resetZoom:sender];
    else if (self.leftTabs.selectedTabViewItemIndex == MGLeftPaneMap) [self.mapController fitToPlaces];
}

- (IBAction)resumeEditing:(id)sender
{
    NSError *error = nil;
    if (![self.session resumeEditing:&error]) {
        if (error) [[NSAlert alertWithError:error] beginSheetModalForWindow:self.window completionHandler:nil];
        return;
    }
    [self updateSubtitle];
    [self updateNavigationControls];
}

- (void)sessionDidReload:(NSNotification *)note
{
    self.window.title = self.session.database.treeName;
    NSString *current = self.session.history.current;
    [self.listController reloadIndex];
    [self.treeController reloadData];
    [self.fanController reloadData];
    [self.sheetController showPerson:current];
    [self.listController revealPerson:current];
    [self.objectList reload];
    if (!self.objectEditor.editing) [self.objectEditor showObject:self.objectList.selectedHandle kind:self.objectList.listKind];
    [self updateNavigationControls];
}

- (NSString *)currentName
{
    return [MGTreeSession displayNameForSummary:[self.session summaryForHandle:self.session.history.current ?: @""]];
}

- (void)fillPane:(NSView *)view
{
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.rightPane.view addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.topAnchor constraintEqualToAnchor:self.rightPane.view.topAnchor],
        [view.leadingAnchor constraintEqualToAnchor:self.rightPane.view.leadingAnchor],
        [view.trailingAnchor constraintEqualToAnchor:self.rightPane.view.trailingAnchor],
        [view.bottomAnchor constraintEqualToAnchor:self.rightPane.view.bottomAnchor],
    ]];
}

/// Mode édition : l'éditeur remplace la fiche dans le panneau de droite.
- (void)enterEditMode
{
    NSString *current = self.session.history.current;
    if (!current || !self.session.isEditable || self.editController) return;
    if (self.leftTabs.selectedTabViewItemIndex == MGLeftPaneSources) {
        [self showLeftPane:self.lastPersonPane];
        if (self.leftTabs.selectedTabViewItemIndex == MGLeftPaneSources) return;
    }
    MGPersonEditViewController *edit = [[MGPersonEditViewController alloc] initWithSession:self.session personHandle:current];
    __weak typeof(self) weakSelf = self;
    edit.finished = ^(BOOL saved) { [weakSelf exitEditMode]; };
    edit.relativeRequested = ^(NSString *request) {
        // Les champs modifiés sont enregistrés avant d'ajouter le proche ; l'édition reprend ensuite.
        if (![weakSelf.editController save]) return;
        [weakSelf performEditRequest:request reenterEditing:YES];
    };
    self.editController = edit;
    [self.rightPane addChildViewController:edit];
    [self fillPane:edit.view];
    self.sheetController.view.hidden = YES;
    self.editButton.state = NSControlStateValueOn;
}

- (void)exitEditMode
{
    if (!self.editController) return;
    [self.editController.view removeFromSuperview];
    [self.editController removeFromParentViewController];
    self.editController = nil;
    self.sheetController.view.hidden = NO;
    self.editButton.state = NSControlStateValueOff;
    [self.window makeFirstResponder:self.sheetController.view];
}

/// Bouton stylo et ⌘E : entrer en mode édition, ou enregistrer et en sortir.
- (BOOL)showingSources { return self.leftTabs.selectedTabViewItemIndex == MGLeftPaneSources; }

- (IBAction)toggleEditMode:(id)sender
{
    if (self.showingSources) {
        // Vue « Sources » : le stylo modifie l'objet affiché (enregistré en sortant du mode).
        if (self.objectEditor.editing) [self.objectEditor save];
        else self.objectEditor.editing = YES;
        [self updateNavigationControls];
        return;
    }
    if (self.editController) {
        if (![self.editController save]) self.editButton.state = NSControlStateValueOn;
    } else {
        [self enterEditMode];
        if (!self.editController) self.editButton.state = NSControlStateValueOff;
    }
}

- (IBAction)editPerson:(id)sender { [self toggleEditMode:sender]; }

- (void)pickRelative:(MGRelativeKind)kind family:(nullable NSString *)family
{
    NSString *current = self.session.history.current;
    if (!self.session.isEditable || (!current && kind != MGRelativeKindNewPerson)) return;
    MGRelativePickerController *picker = [[MGRelativePickerController alloc] initWithSession:self.session kind:kind
                                                                                      person:kind == MGRelativeKindNewPerson ? nil : current];
    self.activeSheet = picker;
    __weak typeof(self) weakSelf = self;
    [picker beginSheetForWindow:self.window completion:^(MGRelativeChoice *choice) {
        weakSelf.activeSheet = nil;
        if (choice) [weakSelf addRelative:choice kind:kind person:current family:family ?: choice.familyHandle];
        [weakSelf resumeEditingIfNeeded];
    }];
}

- (void)addRelative:(MGRelativeChoice *)choice kind:(MGRelativeKind)kind person:(NSString *)person family:(NSString *)family
{
    NSString *label = [MGRelativePickerController titleForKind:kind personName:[self currentName]];
    __block NSString *newHandle = nil;
    MGChangeSet *set = [self.session performAction:label window:self.window block:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSString *h = choice.existingHandle;
        if (!h) h = [t createPersonWithGiven:choice.given surname:choice.surname gender:choice.gender error:e];
        if (!h) return NO;
        newHandle = h;
        switch (kind) {
            case MGRelativeKindFather: return [t addParent:h asFather:YES toChild:person error:e];
            case MGRelativeKindMother: return [t addParent:h asFather:NO toChild:person error:e];
            case MGRelativeKindSpouse: return [t addSpouse:h toPerson:person error:e] != nil;
            case MGRelativeKindChild: return [t addChild:h toPerson:person family:family error:e];
            case MGRelativeKindSibling: return [t addSibling:h toPerson:person error:e];
            case MGRelativeKindNewPerson: case MGRelativeKindParticipant: return YES;
        }
        return YES;
    }];
    // Une nouvelle personne sans lien devient la personne active ; un proche reste visible dans l'arbre.
    if (set && kind == MGRelativeKindNewPerson && newHandle) [self goToPerson:newHandle];
}

- (IBAction)newPerson:(id)sender { [self pickRelative:MGRelativeKindNewPerson family:nil]; }
- (IBAction)addFather:(id)sender { [self pickRelative:MGRelativeKindFather family:nil]; }
- (IBAction)addMother:(id)sender { [self pickRelative:MGRelativeKindMother family:nil]; }
- (IBAction)addSpouse:(id)sender { [self pickRelative:MGRelativeKindSpouse family:nil]; }
- (IBAction)addChild:(id)sender { [self pickRelative:MGRelativeKindChild family:[sender respondsToSelector:@selector(representedObject)] ? [sender representedObject] : nil]; }
- (IBAction)addSibling:(id)sender { [self pickRelative:MGRelativeKindSibling family:nil]; }

- (IBAction)setHomePerson:(id)sender
{
    NSString *current = self.session.history.current;
    if (!current) return;
    [self.session performAction:@"Personne de référence" window:self.window block:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t setDefaultPersonHandle:current error:e];
    }];
    [self updateNavigationControls];
}

- (IBAction)deletePerson:(id)sender
{
    NSString *current = self.session.history.current;
    if (!current || !self.session.isEditable) return;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = [NSString stringWithFormat:@"Supprimer %@ ?", [self currentName]];
    alert.informativeText = @"La personne est retirée de ses familles (une famille qui devient vide est supprimée). Ses événements sont conservés. "
                            @"Vous pourrez annuler avec ⌘Z.";
    [alert addButtonWithTitle:@"Supprimer"];
    [alert addButtonWithTitle:@"Annuler"];
    alert.buttons.firstObject.hasDestructiveAction = YES;
    __weak typeof(self) weakSelf = self;
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r != NSAlertFirstButtonReturn) return;
        [weakSelf.session performAction:[NSString stringWithFormat:@"Supprimer %@", [weakSelf currentName]] window:weakSelf.window
                                  block:^BOOL(MGWriteTransaction *t, NSError **e) { return [t deletePersonWithHandle:current error:e]; }];
    }];
}

- (void)performEditRequest:(NSString *)request
{
    [self performEditRequest:request reenterEditing:NO];
}

/// Demande d'édition (« pere », « enfant:<famille> »…) ; `reenterEditing` : l'éditeur rouvre ensuite.
- (void)performEditRequest:(NSString *)request reenterEditing:(BOOL)reenter
{
    if (reenter) {
        self.reenterEditingAfterPick = YES;
    }
    NSArray *parts = [request componentsSeparatedByString:@":"];
    NSString *action = parts.firstObject, *family = parts.count > 1 ? parts[1] : nil;
    if ([action isEqualToString:@"modifier"]) [self editPerson:nil];
    else if ([action isEqualToString:@"pere"]) [self pickRelative:MGRelativeKindFather family:nil];
    else if ([action isEqualToString:@"mere"]) [self pickRelative:MGRelativeKindMother family:nil];
    else if ([action isEqualToString:@"conjoint"]) [self pickRelative:MGRelativeKindSpouse family:nil];
    else if ([action isEqualToString:@"enfant"]) [self pickRelative:MGRelativeKindChild family:family];
    else if ([action isEqualToString:@"fratrie"]) [self pickRelative:MGRelativeKindSibling family:nil];
    else if ([action isEqualToString:@"fait-nouveau"]) [self editFactOfType:family.integerValue event:nil];
    else if ([action isEqualToString:@"fait-modifier"]) [self editFactOfType:0 event:family];
    else if ([action isEqualToString:@"fait-supprimer"]) [self deleteFact:family participant:parts.count > 2 && [parts[2] isEqualToString:@"participant"]];
}

/// Fin d'une feuille ouverte depuis le mode édition : l'éditeur rouvre.
- (void)resumeEditingIfNeeded
{
    if (!self.reenterEditingAfterPick) return;
    self.reenterEditingAfterPick = NO;
    [self enterEditMode];
}

/// Saisie d'un fait (nouveau si `event` est nil).
- (void)editFactOfType:(NSInteger)type event:(nullable NSString *)event
{
    NSString *current = self.session.history.current;
    if (!current || !self.session.isEditable) { [self resumeEditingIfNeeded]; return; }
    MGFactEditorController *editor = event
        ? [[MGFactEditorController alloc] initWithSession:self.session person:current event:event]
        : [[MGFactEditorController alloc] initWithSession:self.session person:current newEventOfType:type family:nil];
    self.activeSheet = editor;
    __weak typeof(self) weakSelf = self;
    [editor beginSheetForWindow:self.window completion:^(BOOL saved) {
        weakSelf.activeSheet = nil;
        [weakSelf resumeEditingIfNeeded];
    }];
}

- (IBAction)addFact:(id)sender
{
    BOOL editing = self.editController != nil;
    if (editing && ![self.editController save]) return;   // l'enregistrement quitte le mode édition
    self.reenterEditingAfterPick = editing;
    [self editFactOfType:12 event:nil];
}

/// Supprime un fait (l'événement, avec ses références), ou retire la personne d'un événement où
/// elle n'est que participante.
- (void)deleteFact:(NSString *)event participant:(BOOL)participant
{
    NSString *current = self.session.history.current;
    MGEvent *ev = [self.session.database objectWithHandle:event kind:MGObjectKindEvent];
    if (!current || !ev) { [self resumeEditingIfNeeded]; return; }
    NSAlert *alert = [[NSAlert alloc] init];
    NSString *what = ev.type.localizedName ?: @"ce fait";
    alert.messageText = participant ? [NSString stringWithFormat:@"Retirer %@ de l'événement « %@ » ?", [self currentName], what]
                                    : [NSString stringWithFormat:@"Supprimer le fait « %@ » ?", what];
    alert.informativeText = participant ? @"L'événement reste attaché aux autres personnes."
                                        : @"L'événement est supprimé pour toutes les personnes qui y figurent ; son acte (citation) reste dans la base. Vous pourrez annuler (⌘Z).";
    [alert addButtonWithTitle:participant ? @"Retirer" : @"Supprimer"];
    [alert addButtonWithTitle:@"Annuler"];
    alert.buttons.firstObject.hasDestructiveAction = YES;
    __weak typeof(self) weakSelf = self;
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r == NSAlertFirstButtonReturn) {
            [weakSelf.session performAction:participant ? @"Retirer de l'événement" : @"Supprimer le fait" window:weakSelf.window
                                      block:^BOOL(MGWriteTransaction *t, NSError **e) {
                return participant ? [t removePerson:current fromEvent:event error:e]
                                   : [t removeObjectWithHandle:event kind:MGObjectKindEvent error:e];
            }];
        }
        [weakSelf resumeEditingIfNeeded];
    }];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    SEL a = item.action;
    if (a == @selector(newPerson:)) return self.session.isEditable;
    if (a == @selector(resumeEditing:)) return self.session.canResumeEditing;
    if (a == @selector(zoomIn:) || a == @selector(zoomOut:) || a == @selector(resetZoom:)) {
        NSInteger pane = self.leftTabs.selectedTabViewItemIndex;
        return pane == MGLeftPaneTree || pane == MGLeftPaneMap;
    }
    NSString *cur = self.session.history.current;
    if (a == @selector(addFather:)) return self.session.isEditable && cur && ![self.session.familyGraph fatherOf:cur];
    if (a == @selector(addMother:)) return self.session.isEditable && cur && ![self.session.familyGraph motherOf:cur];
    if ((a == @selector(toggleEditMode:) || a == @selector(editPerson:)) && self.showingSources) return self.objectEditor.canEdit;
    if (a == @selector(toggleEditMode:) || a == @selector(addFact:)) return self.session.isEditable && cur != nil;
    if (a == @selector(editPerson:) || a == @selector(addFather:) || a == @selector(addMother:) || a == @selector(addSpouse:)
        || a == @selector(addChild:) || a == @selector(addSibling:) || a == @selector(deletePerson:) || a == @selector(setHomePerson:)) {
        return self.session.isEditable && self.session.history.current != nil;
    }
    if (item.action == @selector(goBack:)) return self.session.history.canGoBack;
    if (item.action == @selector(goForward:)) return self.session.history.canGoForward;
    if (item.action == @selector(goHome:)) return self.session.database.defaultPersonHandle != nil;
    if (item.action == @selector(selectLeftPane:)) {
        item.state = (item.tag == self.leftTabs.selectedTabViewItemIndex) ? NSControlStateValueOn : NSControlStateValueOff;
        return YES;
    }
    return YES;
}

/// Menu contextuel d'une personne dans l'arbre : elle devient active, puis les actions s'y appliquent.
- (NSMenu *)contextMenuForPerson:(NSString *)handle
{
    NSMenu *menu = [[NSMenu alloc] init];
    NSString *name = [MGTreeSession displayNameForSummary:[self.session summaryForHandle:handle]];
    NSMenuItem *title = [menu addItemWithTitle:name action:nil keyEquivalent:@""];
    title.enabled = NO;
    [menu addItem:[NSMenuItem separatorItem]];
    if (![handle isEqualToString:self.session.history.current ?: @""]) [self goToPerson:handle];
    if (!self.session.isEditable) {
        [menu addItemWithTitle:@"Base ouverte en lecture seule" action:nil keyEquivalent:@""].enabled = NO;
        return menu;
    }
    NSArray *items = @[@[@"Modifier…", NSStringFromSelector(@selector(editPerson:))],
                       @[@"Ajouter le père…", NSStringFromSelector(@selector(addFather:))],
                       @[@"Ajouter la mère…", NSStringFromSelector(@selector(addMother:))],
                       @[@"Ajouter un conjoint…", NSStringFromSelector(@selector(addSpouse:))],
                       @[@"Ajouter un enfant…", NSStringFromSelector(@selector(addChild:))],
                       @[@"Ajouter un frère ou une sœur…", NSStringFromSelector(@selector(addSibling:))],
                       @[@"-", @""],
                       @[@"Définir comme personne de référence", NSStringFromSelector(@selector(setHomePerson:))],
                       @[@"-", @""],
                       @[@"Supprimer…", NSStringFromSelector(@selector(deletePerson:))]];
    for (NSArray *it in items) {
        if ([it[0] isEqualToString:@"-"]) { [menu addItem:[NSMenuItem separatorItem]]; continue; }
        NSMenuItem *mi = [menu addItemWithTitle:it[0] action:NSSelectorFromString(it[1]) keyEquivalent:@""];
        mi.target = self;
    }
    return menu;
}

#pragma mark - Fermeture

- (void)windowWillClose:(NSNotification *)notification
{
    [[NSNotificationCenter defaultCenter] removeObserver:self name:MGTreeSessionDidReloadNotification object:self.session];
    [self.session close];
    [[NSNotificationCenter defaultCenter] postNotificationName:MGMainWindowDidCloseNotification object:self];
}

@end
