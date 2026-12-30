//
//  MGFactEditorController.m
//  McGen
//

#import "MGFactEditorController.h"
#import "MGRelativePickerController.h"
#import "MGCropImageView.h"
#import "MGDateParser.h"
#import "MGFactActions.h"
#import "MGEditActions.h"
#import "MGGrampsEnums.h"
#import "MGDisplayFormatter.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *EnumLabel(NSString *cls, NSInteger value)
{
    return MGGrampsEnumTables()[cls][@(value)][1] ?: [NSString stringWithFormat:@"%ld", (long)value];
}

static NSString *Trim(NSString *s)
{
    return [s ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *Folded(NSString *s)
{
    return [Trim(s) stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:[NSLocale localeWithLocaleIdentifier:@"fr_FR"]];
}

/// Liste de choix d'une boîte combinée : libellés et handles.
@interface MGChoiceList : NSObject
@property (nonatomic, strong) NSArray<NSString *> *titles;
@property (nonatomic, strong) NSArray<NSString *> *handles;
@property (nonatomic, strong) NSArray<NSString *> *folded;
@end
@implementation MGChoiceList
- (instancetype)initWithTitles:(NSArray *)titles handles:(NSArray *)handles
{
    self = [super init];
    NSMutableArray *order = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) [order addObject:@(i)];
    [order sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        return [titles[a.unsignedIntegerValue] localizedStandardCompare:titles[b.unsignedIntegerValue]];
    }];
    NSMutableArray *t = [NSMutableArray array], *h = [NSMutableArray array], *f = [NSMutableArray array];
    for (NSNumber *i in order) {
        [t addObject:titles[i.unsignedIntegerValue]];
        [h addObject:handles[i.unsignedIntegerValue]];
        [f addObject:Folded(titles[i.unsignedIntegerValue])];
    }
    _titles = t; _handles = h; _folded = f;
    return self;
}
- (NSString *)handleForTitle:(NSString *)title
{
    NSUInteger i = [self.folded indexOfObject:Folded(title)];
    return i == NSNotFound ? nil : self.handles[i];
}
- (NSString *)titleForHandle:(NSString *)handle
{
    NSUInteger i = handle ? [self.handles indexOfObject:handle] : NSNotFound;
    return i == NSNotFound ? nil : self.titles[i];
}
- (NSString *)completion:(NSString *)prefix
{
    NSString *p = Folded(prefix);
    if (!p.length) return nil;
    for (NSUInteger i = 0; i < self.folded.count; i++) if ([self.folded[i] hasPrefix:p]) return self.titles[i];
    return nil;
}
@end

/// Participant de l'événement (personne existante ou à créer).
@interface MGParticipantRow : NSObject
@property (nonatomic, copy, nullable) NSString *handle;
@property (nonatomic, strong, nullable) MGRelativeChoice *creation;
@property (nonatomic, copy) NSString *name;
@property (nonatomic) NSInteger role;
@end
@implementation MGParticipantRow
@end

@interface MGFactEditorController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, copy) NSString *person;
@property (nonatomic, copy, nullable) NSString *event;
@property (nonatomic) NSInteger initialType;
@property (nonatomic, copy, nullable) NSString *initialFamily;
@property (nonatomic, copy, nullable) void (^completion)(BOOL);
@property (nonatomic, weak) NSWindow *parentWindow;
@property (nonatomic, strong, nullable) NSWindowController *subsheet;

// Fait
@property (nonatomic, strong) NSGridView *factGrid, *actGrid;
@property (nonatomic, strong) NSPopUpButton *typePopup;
@property (nonatomic, strong) NSTextField *customTypeField;
@property (nonatomic, strong) NSPopUpButton *unionPopup;
@property (nonatomic, strong) NSTextField *unionLabel;
@property (nonatomic, strong) NSTextField *dateField;
@property (nonatomic, strong) NSTextField *dateHint;
@property (nonatomic, strong) NSComboBox *placeBox;
@property (nonatomic, strong) NSTextField *placeHint;
@property (nonatomic, strong) NSTextField *descriptionField;
@property (nonatomic, strong) NSPopUpButton *rolePopup;
@property (nonatomic, strong) NSTextField *roleLabel;
// Acte
@property (nonatomic, strong) NSComboBox *sourceBox;
@property (nonatomic, strong) NSComboBox *repositoryBox;
@property (nonatomic, strong) NSTextField *repositoryLabel;
@property (nonatomic, strong) NSTextField *pageField;
@property (nonatomic, strong) NSPopUpButton *confidencePopup;
@property (nonatomic, strong) NSTextView *transcriptionView;
@property (nonatomic, strong) MGCropImageView *imageView;
// Participants
@property (nonatomic, strong) NSTableView *participantsTable;
@property (nonatomic, strong) NSMutableArray<MGParticipantRow *> *participants;
@property (nonatomic, strong) NSDictionary<NSString *, NSNumber *> *originalRoles;

@property (nonatomic, strong) MGChoiceList *places, *sources, *repositories;
// État d'origine (fait existant)
@property (nonatomic, copy, nullable) NSString *eventFamily;
@property (nonatomic) NSInteger originalRole;
@property (nonatomic, copy, nullable) NSString *citation, *citationSource, *note, *media;
@property (nonatomic) CGRect originalRegion;
@end

@implementation MGFactEditorController

+ (BOOL)isFamilyEventType:(NSInteger)type { return type >= 1 && type <= 10; }

- (instancetype)initWithSession:(MGTreeSession *)session person:(NSString *)person
{
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 860, 600) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    self = [super initWithWindow:w];
    if (self) {
        _session = session;
        _person = [person copy];
        _participants = [NSMutableArray array];
        _originalRoles = @{};
        _originalRole = MGEventRolePrimary;
        _originalRegion = CGRectNull;
    }
    return self;
}

- (instancetype)initWithSession:(MGTreeSession *)session person:(NSString *)person newEventOfType:(NSInteger)type family:(NSString *)family
{
    self = [self initWithSession:session person:person];
    if (self) {
        _initialType = type;
        _initialFamily = [family copy];
        [self buildContent];
    }
    return self;
}

- (instancetype)initWithSession:(MGTreeSession *)session person:(NSString *)person event:(NSString *)event
{
    self = [self initWithSession:session person:person];
    if (self) {
        _event = [event copy];
        [self buildContent];
        [self loadEvent];
    }
    return self;
}

#pragma mark Listes

- (MGGrampsDatabase *)db { return self.session.database; }

- (void)loadChoiceLists
{
    MGGrampsDatabase *db = self.db;
    NSMutableArray *t = [NSMutableArray array], *h = [NSMutableArray array];
    for (NSString *ph in [db handlesOfKind:MGObjectKindPlace]) {
        NSString *title = [self.session.formatter displayPlace:[db placeWithHandle:ph] date:nil];
        if (!title.length) continue;
        [t addObject:title];
        [h addObject:ph];
    }
    self.places = [[MGChoiceList alloc] initWithTitles:t handles:h];
    t = [NSMutableArray array]; h = [NSMutableArray array];
    for (NSString *sh in [db handlesOfKind:MGObjectKindSource]) {
        MGSource *s = [db objectWithHandle:sh kind:MGObjectKindSource];
        if (!s.title.length) continue;
        [t addObject:s.title];
        [h addObject:sh];
    }
    self.sources = [[MGChoiceList alloc] initWithTitles:t handles:h];
    t = [NSMutableArray array]; h = [NSMutableArray array];
    for (NSString *rh in [db handlesOfKind:MGObjectKindRepository]) {
        MGRepository *r = [db objectWithHandle:rh kind:MGObjectKindRepository];
        if (!r.name.length) continue;
        [t addObject:r.name];
        [h addObject:rh];
    }
    self.repositories = [[MGChoiceList alloc] initWithTitles:t handles:h];
}

- (MGChoiceList *)listForBox:(NSComboBox *)box
{
    if (box == self.placeBox) return self.places;
    if (box == self.sourceBox) return self.sources;
    return self.repositories;
}

- (NSInteger)numberOfItemsInComboBox:(NSComboBox *)box { return (NSInteger)[self listForBox:box].titles.count; }
- (id)comboBox:(NSComboBox *)box objectValueForItemAtIndex:(NSInteger)index { return [self listForBox:box].titles[index]; }
- (NSString *)comboBox:(NSComboBox *)box completedString:(NSString *)string { return [[self listForBox:box] completion:string]; }
- (NSUInteger)comboBox:(NSComboBox *)box indexOfItemWithStringValue:(NSString *)string
{
    MGChoiceList *l = [self listForBox:box];
    NSUInteger i = [l.folded indexOfObject:Folded(string)];
    return i;
}

#pragma mark Construction

static NSTextField *Label(NSString *s)
{
    NSTextField *l = [NSTextField labelWithString:s];
    l.alignment = NSTextAlignmentRight;
    return l;
}

static NSTextField *Hint(void)
{
    NSTextField *l = [NSTextField labelWithString:@""];
    l.font = [NSFont systemFontOfSize:11];
    l.textColor = [NSColor secondaryLabelColor];
    return l;
}

static NSTextField *SectionTitle(NSString *s)
{
    NSTextField *l = [NSTextField labelWithString:s];
    l.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    return l;
}

- (NSComboBox *)comboBox
{
    NSComboBox *b = [[NSComboBox alloc] init];
    b.usesDataSource = YES;
    b.dataSource = self;
    b.delegate = self;
    b.completes = YES;
    b.numberOfVisibleItems = 12;
    return b;
}

- (void)fillTypePopup
{
    NSMenu *menu = self.typePopup.menu;
    [menu removeAllItems];
    BOOL editing = self.event != nil;
    BOOL family = [MGFactEditorController isFamilyEventType:self.initialType];
    NSArray *common = family ? @[@1, @4, @5, @7] : @[@12, @15, @13, @19, @37, @42, @21];
    void (^add)(NSInteger) = ^(NSInteger v) {
        NSMenuItem *it = [menu addItemWithTitle:EnumLabel(@"EventType", v) action:nil keyEquivalent:@""];
        it.tag = v;
    };
    // Un fait existant garde sa nature (individuel ou familial) ; un nouveau fait peut tout être.
    for (NSNumber *v in common) add(v.integerValue);
    [menu addItem:[NSMenuItem separatorItem]];
    NSMutableArray *others = [NSMutableArray array];
    for (NSNumber *v in MGGrampsEnumTables()[@"EventType"]) {
        NSInteger t = v.integerValue;
        if (t <= 0 || [common containsObject:v]) continue;
        if (editing && [MGFactEditorController isFamilyEventType:t] != family) continue;
        [others addObject:v];
    }
    [others sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        return [EnumLabel(@"EventType", a.integerValue) localizedStandardCompare:EnumLabel(@"EventType", b.integerValue)];
    }];
    for (NSNumber *v in others) add(v.integerValue);
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *custom = [menu addItemWithTitle:@"Autre type…" action:nil keyEquivalent:@""];
    custom.tag = 0;
}

- (void)fillUnionPopup
{
    [self.unionPopup removeAllItems];
    for (MGGraphUnion *u in [self.session.familyGraph unionsOf:self.person]) {
        NSString *title = u.spouseHandle ? [NSString stringWithFormat:@"Avec %@", [self nameOf:u.spouseHandle]] : @"Sans conjoint connu";
        [self.unionPopup addItemWithTitle:title];
        self.unionPopup.lastItem.representedObject = u.familyHandle;
    }
    if (!self.unionPopup.numberOfItems) {
        [self.unionPopup addItemWithTitle:@"Nouvelle union (conjoint inconnu)"];
    }
    NSString *wanted = self.eventFamily ?: self.initialFamily;
    for (NSMenuItem *it in self.unionPopup.itemArray) if (wanted && [it.representedObject isEqual:wanted]) [self.unionPopup selectItem:it];
}

- (NSString *)nameOf:(NSString *)handle
{
    return [MGTreeSession displayNameForSummary:[self.session summaryForHandle:handle]];
}

+ (NSArray<NSNumber *> *)participantRoles
{
    return @[@7, @9, @10, @11, @12, @13, @14, @3, @2, @4, @16, @17, @5, @6, @1, @-1];
}

- (NSPopUpButton *)rolePopupWithSelection:(NSInteger)role
{
    NSPopUpButton *p = [[NSPopUpButton alloc] init];
    NSArray *roles = [MGFactEditorController participantRoles];
    if (![roles containsObject:@(role)] && role != 0) roles = [roles arrayByAddingObject:@(role)];
    for (NSNumber *r in roles) {
        [p addItemWithTitle:EnumLabel(@"EventRoleType", r.integerValue)];
        p.lastItem.tag = r.integerValue;
    }
    [p selectItemWithTag:role];
    return p;
}

- (void)buildContent
{
    [self loadChoiceLists];
    NSView *content = self.window.contentView;
    NSString *name = [self nameOf:self.person];
    NSTextField *heading = [NSTextField labelWithString:[NSString stringWithFormat:@"%@ — %@", self.event ? @"Modifier le fait" : @"Nouveau fait", name]];
    heading.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    heading.lineBreakMode = NSLineBreakByTruncatingTail;

    // --- Fait ---
    self.typePopup = [[NSPopUpButton alloc] init];
    self.typePopup.target = self;
    self.typePopup.action = @selector(typeChanged:);
    [self fillTypePopup];
    [self.typePopup selectItemWithTag:self.initialType ?: 12];
    self.customTypeField = [NSTextField textFieldWithString:@""];
    self.customTypeField.placeholderString = @"Type personnalisé";
    NSStackView *typeRow = [NSStackView stackViewWithViews:@[self.typePopup, self.customTypeField]];

    self.unionPopup = [[NSPopUpButton alloc] init];
    self.unionLabel = Label(@"Union :");
    [self fillUnionPopup];

    self.dateField = [NSTextField textFieldWithString:@""];
    self.dateField.placeholderString = @"14 mai 1907, vers 1850, entre 1850 et 1860…";
    self.dateField.delegate = self;
    self.dateHint = Hint();
    self.placeBox = [self comboBox];
    self.placeBox.placeholderString = @"Commune, département, pays";
    self.placeHint = Hint();
    self.descriptionField = [NSTextField textFieldWithString:@""];
    self.rolePopup = [self rolePopupWithSelection:MGEventRolePrimary];
    self.roleLabel = Label(@"Rôle :");

    NSGridView *factGrid = [NSGridView gridViewWithViews:@[
        @[Label(@"Type :"), typeRow],
        @[self.unionLabel, self.unionPopup],
        @[Label(@"Date :"), self.dateField],
        @[[NSGridCell emptyContentView], self.dateHint],
        @[Label(@"Lieu :"), self.placeBox],
        @[[NSGridCell emptyContentView], self.placeHint],
        @[Label(@"Description :"), self.descriptionField],
        @[self.roleLabel, self.rolePopup],
    ]];
    self.factGrid = factGrid;
    [factGrid setContentHuggingPriority:NSLayoutPriorityDefaultHigh forOrientation:NSLayoutConstraintOrientationVertical];
    factGrid.rowAlignment = NSGridRowAlignmentFirstBaseline;
    factGrid.rowSpacing = 6;
    factGrid.columnSpacing = 8;
    [factGrid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [factGrid rowAtIndex:3].topPadding = -3;
    [factGrid rowAtIndex:5].topPadding = -3;


    // --- Participants ---
    NSTableView *table = [[NSTableView alloc] init];
    NSTableColumn *pc = [[NSTableColumn alloc] initWithIdentifier:@"person"];
    pc.title = @"Personne";
    pc.width = 210;
    NSTableColumn *rc = [[NSTableColumn alloc] initWithIdentifier:@"role"];
    rc.title = @"Rôle";
    rc.width = 150;
    [table addTableColumn:pc];
    [table addTableColumn:rc];
    table.dataSource = self;
    table.delegate = self;
    table.rowHeight = 24;
    table.usesAlternatingRowBackgroundColors = YES;
    self.participantsTable = table;
    NSScrollView *tableScroll = [[NSScrollView alloc] init];
    tableScroll.documentView = table;
    tableScroll.hasVerticalScroller = YES;
    tableScroll.borderType = NSBezelBorder;
    [tableScroll.heightAnchor constraintEqualToConstant:130].active = YES;
    NSSegmentedControl *addRemove = [NSSegmentedControl segmentedControlWithImages:@[[NSImage imageNamed:NSImageNameAddTemplate], [NSImage imageNamed:NSImageNameRemoveTemplate]]
                                                                      trackingMode:NSSegmentSwitchTrackingMomentary target:self action:@selector(addRemoveParticipant:)];
    [addRemove setToolTip:@"Ajouter un participant (témoin, parrain, déclarant…)" forSegment:0];

    NSView *leftSpacer = [[NSView alloc] init];
    [leftSpacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    NSStackView *left = [NSStackView stackViewWithViews:@[SectionTitle(@"Fait"), factGrid, SectionTitle(@"Participants"), tableScroll, addRemove, leftSpacer]];
    left.orientation = NSUserInterfaceLayoutOrientationVertical;
    left.alignment = NSLayoutAttributeLeading;
    left.spacing = 8;
    [left setCustomSpacing:16 afterView:factGrid];

    // --- Acte ---
    self.sourceBox = [self comboBox];
    self.sourceBox.placeholderString = @"Registre, fonds…";
    self.sourceBox.delegate = self;
    self.repositoryBox = [self comboBox];
    self.repositoryBox.placeholderString = @"Archives départementales…";
    self.repositoryLabel = Label(@"Dépôt :");
    self.pageField = [NSTextField textFieldWithString:@""];
    self.pageField.placeholderString = @"Cote, vue, n° d'acte";
    self.confidencePopup = [[NSPopUpButton alloc] init];
    NSArray *conf = @[@"Très faible", @"Faible", @"Normale", @"Bonne", @"Très bonne"];
    for (NSUInteger i = 0; i < conf.count; i++) { [self.confidencePopup addItemWithTitle:conf[i]]; self.confidencePopup.lastItem.tag = (NSInteger)i; }
    [self.confidencePopup selectItemWithTag:2];
    NSGridView *actGrid = [NSGridView gridViewWithViews:@[
        @[Label(@"Source :"), self.sourceBox],
        @[self.repositoryLabel, self.repositoryBox],
        @[Label(@"Cote / page :"), self.pageField],
        @[Label(@"Confiance :"), self.confidencePopup],
    ]];
    self.actGrid = actGrid;
    [actGrid setContentHuggingPriority:NSLayoutPriorityDefaultHigh forOrientation:NSLayoutConstraintOrientationVertical];
    actGrid.rowAlignment = NSGridRowAlignmentFirstBaseline;
    actGrid.rowSpacing = 6;
    actGrid.columnSpacing = 8;
    [actGrid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;


    self.imageView = [[MGCropImageView alloc] init];
    [self.imageView.heightAnchor constraintEqualToConstant:190].active = YES;
    NSButton *choose = [NSButton buttonWithTitle:@"Choisir une image…" target:self action:@selector(chooseImage:)];
    choose.controlSize = NSControlSizeSmall;
    NSButton *whole = [NSButton buttonWithTitle:@"Image entière" target:self action:@selector(wholeImage:)];
    whole.controlSize = NSControlSizeSmall;
    NSStackView *imageButtons = [NSStackView stackViewWithViews:@[choose, whole]];

    NSScrollView *transcriptionScroll = [NSTextView scrollableTextView];
    self.transcriptionView = transcriptionScroll.documentView;
    self.transcriptionView.font = [NSFont systemFontOfSize:12];
    self.transcriptionView.richText = NO;
    self.transcriptionView.allowsUndo = YES;
    transcriptionScroll.borderType = NSBezelBorder;
    [transcriptionScroll.heightAnchor constraintEqualToConstant:120].active = YES;

    NSStackView *right = [NSStackView stackViewWithViews:@[SectionTitle(@"Acte"), actGrid, self.imageView, imageButtons,
                                                           SectionTitle(@"Transcription"), transcriptionScroll]];
    right.orientation = NSUserInterfaceLayoutOrientationVertical;
    right.alignment = NSLayoutAttributeLeading;
    right.spacing = 8;
    [right setCustomSpacing:12 afterView:actGrid];
    [right setCustomSpacing:14 afterView:imageButtons];

    NSStackView *columns = [NSStackView stackViewWithViews:@[left, right]];
    columns.alignment = NSLayoutAttributeTop;
    columns.spacing = 28;
    columns.distribution = NSStackViewDistributionFillEqually;

    NSButton *cancel = [NSButton buttonWithTitle:@"Annuler" target:self action:@selector(cancel:)];
    cancel.keyEquivalent = @"\e";
    NSButton *ok = [NSButton buttonWithTitle:@"Enregistrer" target:self action:@selector(save:)];
    ok.keyEquivalent = @"\r";
    ok.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    ok.toolTip = @"Enregistrer (⌘↩)";
    NSStackView *buttons = [[NSStackView alloc] init];
    [buttons setViews:@[cancel, ok] inGravity:NSStackViewGravityTrailing];

    NSStackView *main = [NSStackView stackViewWithViews:@[heading, columns, buttons]];
    main.orientation = NSUserInterfaceLayoutOrientationVertical;
    main.alignment = NSLayoutAttributeLeading;
    main.spacing = 14;
    main.edgeInsets = NSEdgeInsetsMake(18, 20, 18, 20);
    main.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:main];
    [NSLayoutConstraint activateConstraints:@[
        [main.topAnchor constraintEqualToAnchor:content.topAnchor],
        [main.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [main.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [main.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [columns.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-40],
        [buttons.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-40],
        [heading.widthAnchor constraintLessThanOrEqualToAnchor:main.widthAnchor constant:-40],
        [factGrid.widthAnchor constraintEqualToAnchor:left.widthAnchor],
        [tableScroll.widthAnchor constraintEqualToAnchor:left.widthAnchor],
        [actGrid.widthAnchor constraintEqualToAnchor:right.widthAnchor],
        [self.imageView.widthAnchor constraintEqualToAnchor:right.widthAnchor],
        [transcriptionScroll.widthAnchor constraintEqualToAnchor:right.widthAnchor],
        [self.dateField.widthAnchor constraintGreaterThanOrEqualToConstant:220],
    ]];
    [self typeChanged:nil];
    [self updateHints];
    [main layoutSubtreeIfNeeded];
    [self.window setContentSize:NSMakeSize(MAX(860, main.fittingSize.width), main.fittingSize.height)];
}

#pragma mark Fait existant

- (void)loadEvent
{
    MGGrampsDatabase *db = self.db;
    MGEvent *ev = [db objectWithHandle:self.event kind:MGObjectKindEvent];
    if (!ev) return;
    NSInteger type = ev.type.value;
    self.initialType = type;
    [self fillTypePopup];
    if (type == 0 || ![self.typePopup selectItemWithTag:type]) {
        [self.typePopup selectItemWithTag:0];
        self.customTypeField.stringValue = ev.type.customString ?: @"";
    }
    NSDictionary *evJSON = [db JSONForHandle:self.event kind:MGObjectKindEvent error:NULL];
    NSString *text = evJSON[@"date"][@"text"];
    self.dateField.stringValue = text.length ? text : [self.session.formatter stringFromDate:ev.date];
    self.placeBox.stringValue = [self.places titleForHandle:ev.placeHandle] ?: @"";
    self.descriptionField.stringValue = ev.eventDescription ?: @"";

    // Famille de l'événement, rôle de la personne, autres participants.
    NSMutableDictionary *roles = [NSMutableDictionary dictionary];
    for (MGBacklink *link in [db backlinksToHandle:self.event grampsClass:nil]) {
        if ([link.grampsClass isEqualToString:@"Family"]) {
            self.eventFamily = link.handle;
            continue;
        }
        if (![link.grampsClass isEqualToString:@"Person"]) continue;
        NSDictionary *p = [db JSONForHandle:link.handle kind:MGObjectKindPerson error:NULL];
        for (NSDictionary *ref in p[@"event_ref_list"]) {
            if (![ref[@"ref"] isEqualToString:self.event]) continue;
            NSInteger role = [ref[@"role"][@"value"] integerValue];
            if ([link.handle isEqualToString:self.person]) {
                self.originalRole = role;
            } else {
                MGParticipantRow *row = [[MGParticipantRow alloc] init];
                row.handle = link.handle;
                row.name = [self nameOf:link.handle];
                row.role = role;
                [self.participants addObject:row];
                roles[link.handle] = @(role);
            }
        }
    }
    self.originalRoles = roles;
    [self.participantsTable reloadData];
    [self fillUnionPopup];
    [self.rolePopup selectItemWithTag:self.originalRole];

    // Acte : première citation, sa transcription et sa première image.
    self.citation = ev.citationHandles.firstObject;
    MGCitation *c = self.citation ? [db objectWithHandle:self.citation kind:MGObjectKindCitation] : nil;
    if (c) {
        self.citationSource = c.sourceHandle;
        self.sourceBox.stringValue = [self.sources titleForHandle:c.sourceHandle] ?: @"";
        self.pageField.stringValue = c.page ?: @"";
        [self.confidencePopup selectItemWithTag:c.confidence];
        for (NSString *nh in c.noteHandles) {
            MGNote *n = [db objectWithHandle:nh kind:MGObjectKindNote];
            if (n.isTranscript) { self.note = nh; self.transcriptionView.string = n.text ?: @""; break; }
        }
        if (!self.note && c.noteHandles.count == 1) {
            // Note unique d'un autre type : la transcription n'est souvent pas typée.
            MGNote *n = [db objectWithHandle:c.noteHandles.firstObject kind:MGObjectKindNote];
            self.note = n.handle;
            self.transcriptionView.string = n.text ?: @"";
        }
        MGMediaRef *ref = c.mediaRefs.firstObject;
        if (ref) {
            self.media = ref.ref;
            MGMedia *m = [db objectWithHandle:ref.ref kind:MGObjectKindMedia];
            NSURL *url = m.path.length ? [db resolvedURLForMediaPath:m.path] : nil;
            if (url.isFileURL) [self.imageView loadFileURL:url];
            self.imageView.fileURL = nil;   // image déjà enregistrée : seule la zone peut changer
            self.originalRegion = ref.hasRegion ? ref.normalizedRegion : CGRectNull;
            self.imageView.region = self.originalRegion;
            if (!self.imageView.image) self.imageView.placeholder = @"Image de l'acte introuvable";
        }
    }
    [self typeChanged:nil];
    [self updateHints];
}

#pragma mark Interactions

- (NSInteger)selectedType { return self.typePopup.selectedItem.tag; }

- (void)typeChanged:(id)sender
{
    NSInteger type = [self selectedType];
    self.customTypeField.hidden = type != 0;
    BOOL family = [MGFactEditorController isFamilyEventType:type];
    [self.factGrid rowAtIndex:1].hidden = !family;
    self.unionPopup.enabled = self.eventFamily == nil;
    // Le rôle n'est modifiable que pour un fait où la personne n'est pas le sujet.
    BOOL participant = self.event && self.originalRole != MGEventRolePrimary && self.originalRole != MGEventRoleFamily && !self.eventFamily;
    self.rolePopup.hidden = !participant;
    [self.factGrid rowAtIndex:7].hidden = !participant;
    if (sender && type == 0) [self.window makeFirstResponder:self.customTypeField];
}

- (void)controlTextDidChange:(NSNotification *)note
{
    [self updateHints];
}

- (void)comboBoxSelectionDidChange:(NSNotification *)note
{
    dispatch_async(dispatch_get_main_queue(), ^{ [self updateHints]; });
}

- (void)updateHints
{
    NSString *text = Trim(self.dateField.stringValue);
    if (!text.length) {
        self.dateHint.stringValue = @"";
    } else {
        NSDictionary *json = [MGDateParser dateJSONFromString:text];
        if ([json[@"modifier"] integerValue] == MGDateModifierTextOnly) {
            self.dateHint.stringValue = @"Date non reconnue : elle sera gardée comme texte.";
            self.dateHint.textColor = [NSColor systemOrangeColor];
        } else {
            MGDate *d = [[MGDate alloc] initWithJSON:json];
            self.dateHint.stringValue = [@"→ " stringByAppendingString:d.localizedString];
            self.dateHint.textColor = [NSColor secondaryLabelColor];
        }
    }
    NSString *place = Trim(self.placeBox.stringValue);
    self.placeHint.stringValue = (place.length && ![self.places handleForTitle:place])
        ? [NSString stringWithFormat:@"Nouveau lieu « %@ »", place] : @"";
    [self.factGrid rowAtIndex:3].hidden = !self.dateHint.stringValue.length;
    [self.factGrid rowAtIndex:5].hidden = !self.placeHint.stringValue.length;
    NSString *source = Trim(self.sourceBox.stringValue);
    BOOL newSource = source.length && ![self.sources handleForTitle:source];
    [self.actGrid rowAtIndex:1].hidden = !newSource;
}

- (void)chooseImage:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowedContentTypes = @[UTTypeImage, UTTypePDF];
    panel.message = @"Image de l'acte";
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r == NSModalResponseOK && ![self.imageView loadFileURL:panel.URL]) NSBeep();
    }];
}

- (void)wholeImage:(id)sender
{
    self.imageView.region = CGRectNull;
}

#pragma mark Participants

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return (NSInteger)self.participants.count; }

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    MGParticipantRow *p = self.participants[row];
    if ([column.identifier isEqualToString:@"role"]) {
        NSPopUpButton *popup = [self rolePopupWithSelection:p.role];
        popup.bordered = NO;
        popup.controlSize = NSControlSizeSmall;
        popup.font = [NSFont systemFontOfSize:12];
        popup.tag = row;
        popup.target = self;
        popup.action = @selector(participantRoleChanged:);
        return popup;
    }
    NSTextField *t = [NSTextField labelWithString:p.handle ? p.name : [p.name stringByAppendingString:@" (nouvelle personne)"]];
    t.lineBreakMode = NSLineBreakByTruncatingTail;
    return t;
}

- (void)participantRoleChanged:(NSPopUpButton *)sender
{
    if (sender.tag < (NSInteger)self.participants.count) self.participants[sender.tag].role = sender.selectedItem.tag;
}

- (void)addRemoveParticipant:(NSSegmentedControl *)sender
{
    if (sender.selectedSegment == 1) {
        NSInteger row = self.participantsTable.selectedRow;
        if (row >= 0) [self.participants removeObjectAtIndex:row];
        [self.participantsTable reloadData];
        return;
    }
    MGRelativePickerController *picker = [[MGRelativePickerController alloc] initWithSession:self.session kind:MGRelativeKindParticipant person:self.person];
    self.subsheet = picker;
    __weak typeof(self) weakSelf = self;
    [picker beginSheetForWindow:self.window completion:^(MGRelativeChoice *choice) {
        weakSelf.subsheet = nil;
        if (!choice) return;
        MGParticipantRow *row = [[MGParticipantRow alloc] init];
        row.handle = choice.existingHandle;
        row.creation = choice.existingHandle ? nil : choice;
        row.name = choice.existingHandle ? [weakSelf nameOf:choice.existingHandle]
                                         : Trim([NSString stringWithFormat:@"%@ %@", choice.given, choice.surname.uppercaseString]);
        // Rôle proposé selon le fait : parrain pour un baptême, déclarant pour une naissance ou un décès.
        NSInteger type = [weakSelf selectedType];
        row.role = (type == 15 || type == 22) ? MGEventRoleGodparent : (type == 12 || type == 13) ? MGEventRoleInformant : MGEventRoleWitness;
        [weakSelf.participants addObject:row];
        [weakSelf.participantsTable reloadData];
    }];
}

#pragma mark Feuille

- (void)beginSheetForWindow:(NSWindow *)window completion:(void (^)(BOOL))completion
{
    self.completion = completion;
    self.parentWindow = window;
    [window beginSheet:self.window completionHandler:nil];
    [self.window makeFirstResponder:self.event ? self.dateField : self.typePopup];
}

- (void)finish:(BOOL)saved
{
    [self.parentWindow endSheet:self.window];
    if (self.completion) self.completion(saved);
    self.completion = nil;
}

- (void)cancel:(id)sender { [self finish:NO]; }

#pragma mark Enregistrement

- (void)save:(id)sender
{
    [self.window makeFirstResponder:nil];
    NSInteger type = [self selectedType];
    NSString *custom = type == 0 ? Trim(self.customTypeField.stringValue) : nil;
    if (type == 0 && !custom.length) {
        NSBeep();
        [self.window makeFirstResponder:self.customTypeField];
        return;
    }
    NSDictionary *date = [MGDateParser dateJSONFromString:self.dateField.stringValue];
    NSString *placeText = Trim(self.placeBox.stringValue);
    NSString *placeHandle = [self.places handleForTitle:placeText];
    NSString *description = Trim(self.descriptionField.stringValue);
    NSString *sourceText = Trim(self.sourceBox.stringValue), *repoText = Trim(self.repositoryBox.stringValue);
    NSString *page = Trim(self.pageField.stringValue), *transcription = Trim(self.transcriptionView.string);
    NSInteger confidence = self.confidencePopup.selectedItem.tag;
    NSURL *newImage = self.imageView.fileURL;
    CGRect region = self.imageView.region;
    BOOL actData = sourceText.length || page.length || transcription.length || newImage;
    if (actData && !sourceText.length && !self.citation) {
        NSAlert *a = [[NSAlert alloc] init];
        a.messageText = @"Indiquez la source de l'acte.";
        a.informativeText = @"La cote, la transcription et l'image sont rattachées à une source (registre, fonds d'archives…).";
        [a beginSheetModalForWindow:self.window completionHandler:nil];
        return;
    }
    BOOL familyType = [MGFactEditorController isFamilyEventType:type];
    NSString *family = familyType ? (self.eventFamily ?: self.unionPopup.selectedItem.representedObject) : nil;
    NSInteger role = self.rolePopup.hidden ? self.originalRole : self.rolePopup.selectedItem.tag;
    MGGender gender = [self.session summaryForHandle:self.person].gender;
    NSURL *mediaBase = self.db.resolvedMediaBaseURL;
    NSArray<MGParticipantRow *> *participants = [self.participants copy];
    NSDictionary *originalRoles = self.originalRoles;
    NSString *person = self.person;
    __block NSString *event = self.event;
    NSString *citation = self.citation, *note = self.note, *media = self.media, *citationSource = self.citationSource;
    BOOL regionChanged = media && !CGRectEqualToRect(region, self.originalRegion);
    NSInteger originalRole = self.originalRole;
    NSString *label = self.event ? @"Modifier le fait" : [NSString stringWithFormat:@"Ajouter : %@", type ? EnumLabel(@"EventType", type) : custom];

    MGChangeSet *set = [self.session performAction:label window:self.window block:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSString *place = placeHandle;
        if (!place && placeText.length) {
            place = [t createPlaceWithName:placeText type:-1 enclosedBy:nil error:e];
            if (!place) return NO;
        }
        if (event) {
            if (![t updateEvent:event type:type custom:custom date:date place:place description:description error:e]) return NO;
            if (role != originalRole && ![t setRole:role customRole:nil ofPerson:person inEvent:event error:e]) return NO;
        } else {
            event = [t createEventOfType:type custom:custom date:date place:place description:description error:e];
            if (!event) return NO;
            if (familyType) {
                NSString *f = family;
                if (!f) {
                    BOOL male = gender != MGGenderFemale;
                    f = [t createFamilyWithFather:male ? person : nil mother:male ? nil : person children:@[] error:e];
                    if (!f) return NO;
                }
                if (![t addEvent:event toFamily:f error:e]) return NO;
            } else if (![t addEvent:event toPerson:person role:MGEventRolePrimary customRole:nil error:e]) {
                return NO;
            }
        }
        // Participants : retirés, ajoutés, rôle changé.
        NSMutableSet *kept = [NSMutableSet set];
        for (MGParticipantRow *p in participants) {
            NSString *h = p.handle;
            if (!h) {
                h = [t createPersonWithGiven:p.creation.given surname:p.creation.surname gender:p.creation.gender error:e];
                if (!h) return NO;
            }
            [kept addObject:h];
            NSNumber *before = originalRoles[h];
            if (!before) {
                if (![t addEvent:event toPerson:h role:p.role customRole:nil error:e]) return NO;
            } else if (before.integerValue != p.role) {
                if (![t setRole:p.role customRole:nil ofPerson:h inEvent:event error:e]) return NO;
            }
        }
        for (NSString *h in originalRoles) {
            if (![kept containsObject:h] && ![t removePerson:h fromEvent:event error:e]) return NO;
        }
        // Acte.
        if (!actData && !citation) return YES;
        NSString *source = sourceText.length ? [self.sources handleForTitle:sourceText] : citationSource;
        if (!source && sourceText.length) {
            NSString *repo = repoText.length ? [self.repositories handleForTitle:repoText] : nil;
            if (!repo && repoText.length) {
                repo = [t createRepositoryWithName:repoText error:e];
                if (!repo) return NO;
            }
            source = [t createSourceWithTitle:sourceText author:nil repository:repo callNumber:nil error:e];
            if (!source) return NO;
        }
        NSString *c = citation;
        if (c) {
            if (![t updateCitation:c source:([source isEqualToString:citationSource] ? nil : source) page:page confidence:confidence error:e]) return NO;
        } else {
            c = [t addCitationToEvent:event source:source page:page confidence:confidence error:e];
            if (!c) return NO;
        }
        if ((note || transcription.length) && ![t setTranscription:transcription note:note ofCitation:c error:e]) return NO;
        NSArray *rect = CGRectIsNull(region) ? nil : [MGWriteTransaction rectFromNormalizedRegion:region];
        if (newImage) {
            NSString *stored = [MGWriteTransaction storedPathForFile:newImage mediaBase:mediaBase];
            if (![t addMediaFile:newImage storedPath:stored toCitation:c rect:rect error:e]) return NO;
        } else if (regionChanged && ![t setRect:rect ofMedia:media inCitation:c error:e]) {
            return NO;
        }
        return YES;
    }];
    if (set) [self finish:YES];
}

@end
