//
//  MGPreferencesWindowController.m
//  McGen
//

#import "MGPreferencesWindowController.h"
#import "MGGrampsConfig.h"
#import "MGDisplayFormatter.h"
#import "MGTreeInfo.h"

NSString *const MGReopenLastDatabaseKey = @"MGReopenLastDatabase";

/// Champs du chercheur : clé de la base, clé de gramps.ini, libellé.
static NSArray<NSArray<NSString *> *> *ResearcherFields(void)
{
    return @[
        @[@"name", @"researcher.researcher-name", @"Nom :"],
        @[@"addr", @"researcher.researcher-addr", @"Adresse :"],
        @[@"locality", @"researcher.researcher-locality", @"Lieu-dit :"],
        @[@"city", @"researcher.researcher-city", @"Ville :"],
        @[@"state", @"researcher.researcher-state", @"Département :"],
        @[@"postal", @"researcher.researcher-postal", @"Code postal :"],
        @[@"country", @"researcher.researcher-country", @"Pays :"],
        @[@"phone", @"researcher.researcher-phone", @"Téléphone :"],
        @[@"email", @"researcher.researcher-email", @"Courriel :"],
    ];
}

static NSTextField *Label(NSString *s)
{
    NSTextField *l = [NSTextField labelWithString:s];
    l.alignment = NSTextAlignmentRight;
    return l;
}

static NSTextField *Note(NSString *s)
{
    NSTextField *l = [NSTextField wrappingLabelWithString:s];
    l.font = [NSFont systemFontOfSize:11];
    l.textColor = NSColor.secondaryLabelColor;
    [l.widthAnchor constraintLessThanOrEqualToConstant:520].active = YES;
    return l;
}

static NSGridView *Grid(NSArray *rows)
{
    NSGridView *g = [NSGridView gridViewWithViews:rows];
    g.rowSpacing = 8;
    g.columnSpacing = 8;
    g.rowAlignment = NSGridRowAlignmentFirstBaseline;
    [g columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [g columnAtIndex:0].width = 170;
    return g;
}

@interface MGPreferencesWindowController () <NSTextFieldDelegate>
@property (nonatomic, strong) NSTabView *tabs;
// McGen
@property (nonatomic, strong) NSButton *reopenCheck;
// Gramps
@property (nonatomic, strong) MGGrampsConfig *config;
@property (nonatomic, strong) NSTextField *configPathLabel, *databasePathLabel, *imageDirLabel;
@property (nonatomic, strong) NSPopUpButton *namePopup, *datePopup;
@property (nonatomic, strong) NSButton *relativeCheck;
// Base
@property (nonatomic, strong) NSTabViewItem *baseItem;
@property (nonatomic, strong) NSTextField *baseTitle, *nameField, *mediaField;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTextField *> *researcherFields;
@property (nonatomic, strong) NSButton *renameButton, *mediaButton, *saveResearcherButton, *fromGrampsButton;
@property (nonatomic, strong) NSTextField *baseStatus;
@end

@implementation MGPreferencesWindowController

- (instancetype)init
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 640, 520)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                     backing:NSBackingStoreBuffered defer:YES];
    window.title = @"Réglages";
    window.frameAutosaveName = @"MGPreferences";
    self = [super initWithWindow:window];
    if (self) {
        [[NSUserDefaults standardUserDefaults] registerDefaults:@{MGReopenLastDatabaseKey: @YES}];
        [self build];
        [window center];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(sessionReloaded:)
                                                     name:MGTreeSessionDidReloadNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(sessionReloaded:)
                                                     name:MGTreeSessionDidBecomeReadOnlyNotification object:nil];
    }
    return self;
}

- (void)sessionReloaded:(NSNotification *)note
{
    if (note.object == self.session && self.window.isVisible) [self reloadBase];
}

- (void)showWindow:(id)sender
{
    [self reloadGramps];
    [self reloadBase];
    [super showWindow:sender];
}

- (void)setSession:(MGTreeSession *)session
{
    _session = session;
    if (self.window.isVisible) [self reloadBase];
}

#pragma mark Construction

- (NSView *)pane:(NSArray<NSView *> *)views
{
    NSStackView *stack = [NSStackView stackViewWithViews:views];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 14;
    stack.edgeInsets = NSEdgeInsetsMake(20, 20, 20, 20);
    NSView *container = [[NSView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:container.topAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:container.trailingAnchor],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:container.bottomAnchor],
    ]];
    return container;
}

- (NSButton *)button:(NSString *)title action:(SEL)action
{
    NSButton *b = [NSButton buttonWithTitle:title target:self action:action];
    return b;
}

- (NSTextField *)pathLabel
{
    NSTextField *l = [NSTextField labelWithString:@""];
    l.lineBreakMode = NSLineBreakByTruncatingMiddle;
    l.selectable = YES;
    [l.widthAnchor constraintLessThanOrEqualToConstant:340].active = YES;
    [l setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return l;
}

- (void)build
{
    NSTabView *tabs = [[NSTabView alloc] init];
    tabs.translatesAutoresizingMaskIntoConstraints = NO;
    self.tabs = tabs;

    // McGen.
    self.reopenCheck = [NSButton checkboxWithTitle:@"Rouvrir la dernière base au lancement" target:self action:@selector(reopenChanged:)];
    NSTabViewItem *mcgen = [[NSTabViewItem alloc] initWithIdentifier:@"mcgen"];
    mcgen.label = @"McGen";
    mcgen.view = [self pane:@[self.reopenCheck,
        Note(@"Sinon, McGen ouvre la fenêtre de choix des bases. Les autres réglages de McGen (vue choisie, largeur des panneaux, dernière personne de chaque base) sont mémorisés automatiquement.")]];

    // Gramps (gramps.ini).
    self.configPathLabel = [self pathLabel];
    self.databasePathLabel = [self pathLabel];
    self.imageDirLabel = [self pathLabel];
    self.namePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    self.namePopup.target = self;
    self.namePopup.action = @selector(nameFormatChanged:);
    self.datePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.datePopup addItemsWithTitles:MGDisplayFormatter.dateFormatNames];
    self.datePopup.target = self;
    self.datePopup.action = @selector(dateFormatChanged:);
    self.relativeCheck = [NSButton checkboxWithTitle:@"Chemins relatifs au répertoire des médias de la base"
                                              target:self action:@selector(relativeChanged:)];
    NSStackView *dbRow = [NSStackView stackViewWithViews:@[self.databasePathLabel, [self button:@"Choisir…" action:@selector(chooseDatabaseDir:)]]];
    NSStackView *imgRow = [NSStackView stackViewWithViews:@[self.imageDirLabel, [self button:@"Choisir…" action:@selector(chooseImageDir:)],
                                                            [self button:@"Aucun" action:@selector(clearImageDir:)]]];
    NSGridView *grampsGrid = Grid(@[
        @[Label(@"Répertoire des bases :"), dbRow],
        @[Label(@"Format des noms :"), self.namePopup],
        @[Label(@"Format des dates :"), self.datePopup],
        @[Label(@"Ajout d'images :"), self.relativeCheck],
        @[Label(@"Dossier proposé :"), imgRow],
    ]);
    NSTabViewItem *gramps = [[NSTabViewItem alloc] initWithIdentifier:@"gramps"];
    gramps.label = @"Gramps";
    gramps.view = [self pane:@[
        Note(@"Ces préférences sont celles de Gramps, partagées par les deux programmes. McGen ne modifie que la ligne concernée de gramps.ini. Si Gramps est ouvert, il réécrit ses préférences en quittant : modifiez-les de préférence quand il est fermé."),
        grampsGrid, self.configPathLabel]];

    // Base ouverte (métadonnées).
    self.baseTitle = [NSTextField labelWithString:@""];
    self.baseTitle.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    self.nameField = [NSTextField textFieldWithString:@""];
    [self.nameField.widthAnchor constraintEqualToConstant:260].active = YES;
    self.renameButton = [self button:@"Renommer" action:@selector(rename:)];
    self.mediaField = [NSTextField textFieldWithString:@""];
    self.mediaField.placeholderString = @"Aucun (chemins des médias absolus)";
    [self.mediaField.widthAnchor constraintEqualToConstant:260].active = YES;
    self.mediaButton = [self button:@"Choisir…" action:@selector(chooseMediaDir:)];
    NSButton *applyMedia = [self button:@"Appliquer" action:@selector(applyMediaPath:)];
    NSMutableArray *rows = [NSMutableArray arrayWithArray:@[
        @[Label(@"Nom de la base :"), [NSStackView stackViewWithViews:@[self.nameField, self.renameButton]]],
        @[Label(@"Répertoire des médias :"), [NSStackView stackViewWithViews:@[self.mediaField, self.mediaButton, applyMedia]]],
    ]];
    self.researcherFields = [NSMutableDictionary dictionary];
    for (NSArray *f in ResearcherFields()) {
        NSTextField *field = [NSTextField textFieldWithString:@""];
        [field.widthAnchor constraintEqualToConstant:260].active = YES;
        self.researcherFields[f[0]] = field;
        [rows addObject:@[Label(f[2]), field]];
    }
    NSGridView *baseGrid = Grid(rows);
    NSTextField *researcherTitle = [NSTextField labelWithString:@"Chercheur (propriétaire de la base)"];
    researcherTitle.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    [baseGrid insertRowAtIndex:2 withViews:@[[NSGridCell emptyContentView], researcherTitle]];
    [baseGrid rowAtIndex:2].topPadding = 14;
    self.saveResearcherButton = [self button:@"Enregistrer le chercheur" action:@selector(saveResearcher:)];
    self.fromGrampsButton = [self button:@"Reprendre celui des préférences de Gramps" action:@selector(researcherFromGramps:)];
    self.baseStatus = Note(@"");
    NSTabViewItem *base = [[NSTabViewItem alloc] initWithIdentifier:@"base"];
    base.label = @"Base ouverte";
    base.view = [self pane:@[self.baseTitle, baseGrid,
                             [NSStackView stackViewWithViews:@[self.fromGrampsButton, self.saveResearcherButton]], self.baseStatus]];
    self.baseItem = base;

    [tabs addTabViewItem:mcgen];
    [tabs addTabViewItem:gramps];
    [tabs addTabViewItem:base];
    NSView *content = self.window.contentView;
    [content addSubview:tabs];
    [NSLayoutConstraint activateConstraints:@[
        [tabs.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
        [tabs.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
        [tabs.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],
        [tabs.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-12],
    ]];
    self.reopenCheck.state = [[NSUserDefaults standardUserDefaults] boolForKey:MGReopenLastDatabaseKey];
}

#pragma mark McGen

- (void)reopenChanged:(NSButton *)sender
{
    [[NSUserDefaults standardUserDefaults] setBool:sender.state == NSControlStateValueOn forKey:MGReopenLastDatabaseKey];
}

#pragma mark Gramps

- (void)reloadGramps
{
    self.config = [MGGrampsConfig defaultConfig];
    NSURL *url = self.config.URL ?: [[MGGrampsConfig grampsUserDataURL] URLByAppendingPathComponent:@"gramps60/gramps.ini"];
    self.configPathLabel.stringValue = [@"Fichier : " stringByAppendingString:[url.path stringByAbbreviatingWithTildeInPath]];
    self.databasePathLabel.stringValue = [self.config.databaseDirectoryURL.path stringByAbbreviatingWithTildeInPath];
    NSString *imageDir = [self.config stringForConfigKey:@"behavior.addmedia-image-dir"];
    self.imageDirLabel.stringValue = imageDir.length ? [imageDir stringByAbbreviatingWithTildeInPath] : @"—";
    self.relativeCheck.state = [self.config boolForConfigKey:@"behavior.addmedia-relative-path"];
    MGDisplayFormatter *formatter = [[MGDisplayFormatter alloc] initWithConfig:self.config database:self.session.database];
    [self.namePopup removeAllItems];
    for (NSNumber *n in formatter.nameFormatNumbers) {
        [self.namePopup addItemWithTitle:[formatter titleOfNameFormat:n.integerValue] ?: n.stringValue];
        self.namePopup.lastItem.tag = n.integerValue;
    }
    NSInteger name = self.config.nameFormat ?: 1;
    if (![self.namePopup selectItemWithTag:name]) [self.namePopup selectItemAtIndex:0];
    NSInteger date = self.config.dateFormat;
    if (date >= 0 && date < self.datePopup.numberOfItems) [self.datePopup selectItemAtIndex:date];
    BOOL writable = self.config.URL != nil;
    for (NSControl *c in @[self.namePopup, self.datePopup, self.relativeCheck]) c.enabled = writable;
}

- (BOOL)setGramps:(id)value key:(NSString *)key
{
    // Le fichier a pu être modifié par Gramps depuis l'affichage : setConfigValue relit avant d'écrire.
    NSError *error = nil;
    MGGrampsConfig *config = [MGGrampsConfig defaultConfig];
    if (![config setConfigValue:value forKey:key error:&error]) {
        [[NSAlert alertWithError:error] beginSheetModalForWindow:self.window completionHandler:nil];
        [self reloadGramps];
        return NO;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:MGGrampsPreferencesDidChangeNotification object:self];
    [self reloadGramps];
    return YES;
}

- (void)nameFormatChanged:(NSPopUpButton *)sender { [self setGramps:@(sender.selectedTag) key:@"preferences.name-format"]; }
- (void)dateFormatChanged:(NSPopUpButton *)sender { [self setGramps:@(sender.indexOfSelectedItem) key:@"preferences.date-format"]; }
- (void)relativeChanged:(NSButton *)sender { [self setGramps:@(sender.state == NSControlStateValueOn) key:@"behavior.addmedia-relative-path"]; }
- (void)clearImageDir:(id)sender { [self setGramps:@"" key:@"behavior.addmedia-image-dir"]; }

- (void)chooseDirectory:(NSString *)message start:(NSURL *)start completion:(void (^)(NSURL *url))completion
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.canCreateDirectories = YES;
    panel.message = message;
    if (start) panel.directoryURL = start;
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r == NSModalResponseOK && panel.URL) completion(panel.URL);
    }];
}

- (void)chooseDatabaseDir:(id)sender
{
    [self chooseDirectory:@"Répertoire où Gramps et McGen rangent les bases" start:self.config.databaseDirectoryURL completion:^(NSURL *url) {
        [self setGramps:url.path key:@"database.path"];
    }];
}

- (void)chooseImageDir:(id)sender
{
    NSString *current = [self.config stringForConfigKey:@"behavior.addmedia-image-dir"];
    [self chooseDirectory:@"Dossier proposé pour ajouter des images" start:current.length ? [NSURL fileURLWithPath:current] : nil completion:^(NSURL *url) {
        [self setGramps:url.path key:@"behavior.addmedia-image-dir"];
    }];
}

#pragma mark Base ouverte

- (void)reloadBase
{
    MGTreeSession *s = self.session;
    BOOL editable = s.isEditable;
    self.baseTitle.stringValue = s ? [NSString stringWithFormat:@"%@%@", s.database.treeName, editable ? @"" : @" (lecture seule)"]
                                   : @"Aucune base ouverte.";
    self.nameField.stringValue = s.database.treeName ?: @"";
    self.mediaField.stringValue = s.database.mediaPath ?: @"";
    id researcher = [s.database metadataValueForKey:@"researcher"];
    for (NSArray *f in ResearcherFields()) {
        NSString *v = [researcher isKindOfClass:[NSDictionary class]] ? researcher[f[0]] : nil;
        self.researcherFields[f[0]].stringValue = [v isKindOfClass:[NSString class]] ? v : @"";
        self.researcherFields[f[0]].enabled = editable;
    }
    for (NSControl *c in @[self.nameField, self.renameButton, self.mediaField, self.mediaButton, self.saveResearcherButton, self.fromGrampsButton])
        c.enabled = editable;
    self.baseStatus.stringValue = s ? @"Le répertoire des médias et le chercheur sont enregistrés dans la base (annulables par ⌘Z dans la fenêtre de la base), comme dans les préférences de la base de Gramps."
                                    : @"";
}

- (void)rename:(id)sender
{
    MGTreeSession *s = self.session;
    NSString *name = [self.nameField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!s || [name isEqualToString:s.database.treeName]) return;
    NSError *error = nil;
    // La base est verrouillée par McGen lui-même : name.txt est écrit directement.
    if (![MGTreeInfo writeName:name toTreeAtURL:s.database.directoryURL error:&error]) {
        [[NSAlert alertWithError:error] beginSheetModalForWindow:self.window completionHandler:nil];
        return;
    }
    [s noteBaseInfoChanged];
    [self reloadBase];
}

- (void)chooseMediaDir:(id)sender
{
    NSString *current = self.mediaField.stringValue;
    [self chooseDirectory:@"Répertoire de base des médias de cette base" start:current.length ? [NSURL fileURLWithPath:current.stringByExpandingTildeInPath] : nil
               completion:^(NSURL *url) {
        self.mediaField.stringValue = url.path;
        [self applyMediaPath:nil];
    }];
}

- (void)applyMediaPath:(id)sender
{
    MGTreeSession *s = self.session;
    NSString *path = [self.mediaField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!s || [path isEqualToString:s.database.mediaPath ?: @""]) return;
    [s performAction:@"Modifier le répertoire des médias" window:self.window block:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t setMediaPath:path error:e];
    }];
    [self reloadBase];
}

- (void)saveResearcher:(id)sender
{
    MGTreeSession *s = self.session;
    if (!s) return;
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSArray *f in ResearcherFields())
        fields[f[0]] = [self.researcherFields[f[0]].stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    id current = [s.database metadataValueForKey:@"researcher"];
    // Conserve rue et comté, que Gramps ne propose pas dans l'éditeur du propriétaire.
    if ([current isKindOfClass:[NSDictionary class]]) {
        for (NSString *k in @[@"street", @"county"]) if ([current[k] isKindOfClass:[NSString class]]) fields[k] = current[k];
    }
    [s performAction:@"Modifier le chercheur" window:self.window block:^BOOL(MGWriteTransaction *t, NSError **e) {
        return [t setResearcher:fields error:e];
    }];
    [self reloadBase];
}

- (void)researcherFromGramps:(id)sender
{
    MGGrampsConfig *config = [MGGrampsConfig defaultConfig];
    for (NSArray *f in ResearcherFields()) self.researcherFields[f[0]].stringValue = [config stringForConfigKey:f[1]] ?: @"";
}

@end
