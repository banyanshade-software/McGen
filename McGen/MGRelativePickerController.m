//
//  MGRelativePickerController.m
//  McGen
//

#import "MGRelativePickerController.h"

@implementation MGRelativeChoice
@end

@interface MGRelativePickerController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic) MGRelativeKind kind;
@property (nonatomic, copy, nullable) NSString *person;
@property (nonatomic, strong) NSSegmentedControl *modeControl;
@property (nonatomic, strong) NSView *creationPane, *existingPane;
@property (nonatomic, strong) NSTextField *givenField, *surnameField;
@property (nonatomic, strong) NSPopUpButton *genderPopup, *unionPopup;
@property (nonatomic, strong) NSSearchField *searchField;
@property (nonatomic, strong) NSTableView *resultsTable;
@property (nonatomic, strong) NSArray<MGPersonSummary *> *results;
@property (nonatomic, strong) NSStackView *mainStack;
@property (nonatomic, strong) NSSet<NSString *> *excluded;
@property (nonatomic, copy, nullable) void (^completion)(MGRelativeChoice *_Nullable);
@property (nonatomic, weak) NSWindow *parentWindow;
@end

@implementation MGRelativePickerController

+ (NSString *)titleForKind:(MGRelativeKind)kind personName:(NSString *)name
{
    NSString *n = name.length ? name : @"la personne";
    switch (kind) {
        case MGRelativeKindFather: return [NSString stringWithFormat:@"Ajouter le père de %@", n];
        case MGRelativeKindMother: return [NSString stringWithFormat:@"Ajouter la mère de %@", n];
        case MGRelativeKindSpouse: return [NSString stringWithFormat:@"Ajouter un conjoint à %@", n];
        case MGRelativeKindChild: return [NSString stringWithFormat:@"Ajouter un enfant à %@", n];
        case MGRelativeKindSibling: return [NSString stringWithFormat:@"Ajouter un frère ou une sœur à %@", n];
        case MGRelativeKindNewPerson: return @"Nouvelle personne";
        case MGRelativeKindParticipant: return @"Ajouter un participant";
    }
    return @"";
}

- (instancetype)initWithSession:(MGTreeSession *)session kind:(MGRelativeKind)kind person:(NSString *)person
{
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 520, 420) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    self = [super initWithWindow:w];
    if (self) {
        _session = session;
        _kind = kind;
        _person = [person copy];
        _results = @[];
        _excluded = [self computeExcluded];
        [self buildContent];
        [self updateResults];
    }
    return self;
}

/// Personnes à ne pas proposer : la personne elle-même, et ses proches déjà liés de cette façon.
- (NSSet *)computeExcluded
{
    NSMutableSet *set = [NSMutableSet set];
    if (!self.person) return set;
    [set addObject:self.person];
    MGFamilyGraph *g = self.session.familyGraph;
    if ([g fatherOf:self.person]) [set addObject:[g fatherOf:self.person]];
    if ([g motherOf:self.person]) [set addObject:[g motherOf:self.person]];
    for (MGGraphUnion *u in [g unionsOf:self.person]) {
        if (u.spouseHandle && self.kind == MGRelativeKindSpouse) [set addObject:u.spouseHandle];
        if (self.kind == MGRelativeKindChild) [set addObjectsFromArray:u.childHandles];
    }
    return set;
}

#pragma mark Construction

- (MGPersonSummary *)personSummary { return self.person ? [self.session summaryForHandle:self.person] : nil; }

- (NSString *)suggestedSurname
{
    MGPersonSummary *p = self.personSummary;
    switch (self.kind) {
        case MGRelativeKindFather: case MGRelativeKindSibling: return p.surname ?: @"";
        case MGRelativeKindChild:
            // L'enfant d'un homme prend son nom ; celui d'une femme, le nom de son conjoint s'il est connu.
            if (p.gender == MGGenderMale) return p.surname ?: @"";
            for (MGGraphUnion *u in [self.session.familyGraph unionsOf:self.person]) {
                MGPersonSummary *s = u.spouseHandle ? [self.session summaryForHandle:u.spouseHandle] : nil;
                if (s.gender == MGGenderMale) return s.surname ?: @"";
            }
            return p.surname ?: @"";
        default: return @"";
    }
}

- (MGGender)suggestedGender
{
    switch (self.kind) {
        case MGRelativeKindFather: return MGGenderMale;
        case MGRelativeKindMother: return MGGenderFemale;
        case MGRelativeKindSpouse: {
            MGGender g = self.personSummary.gender;
            return g == MGGenderMale ? MGGenderFemale : g == MGGenderFemale ? MGGenderMale : MGGenderUnknown;
        }
        default: return MGGenderUnknown;
    }
}

- (void)buildContent
{
    NSView *content = self.window.contentView;
    NSString *name = [MGTreeSession displayNameForSummary:self.personSummary];
    NSTextField *heading = [NSTextField labelWithString:[MGRelativePickerController titleForKind:self.kind personName:self.person ? name : nil]];
    heading.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];

    self.modeControl = [NSSegmentedControl segmentedControlWithLabels:@[@"Nouvelle personne", @"Personne existante"]
                                                         trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(modeChanged:)];
    self.modeControl.selectedSegment = 0;

    // Nouvelle personne.
    self.givenField = [NSTextField textFieldWithString:@""];
    self.givenField.placeholderString = @"Prénoms";
    self.surnameField = [NSTextField textFieldWithString:[self suggestedSurname]];
    self.surnameField.placeholderString = @"Nom";
    [self.givenField.widthAnchor constraintGreaterThanOrEqualToConstant:280].active = YES;
    self.genderPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    for (NSArray *c in @[@[@"Homme", @1], @[@"Femme", @0], @[@"Inconnu", @2]]) {
        [self.genderPopup addItemWithTitle:c[0]];
        self.genderPopup.lastItem.tag = [c[1] integerValue];
    }
    [self.genderPopup selectItemWithTag:[self suggestedGender]];
    self.genderPopup.enabled = self.kind != MGRelativeKindFather && self.kind != MGRelativeKindMother;
    NSGridView *grid = [NSGridView gridViewWithViews:@[
        @[[NSTextField labelWithString:@"Prénoms :"], self.givenField],
        @[[NSTextField labelWithString:@"Nom :"], self.surnameField],
        @[[NSTextField labelWithString:@"Sexe :"], self.genderPopup],
    ]];
    grid.rowSpacing = 6;
    [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    self.creationPane = grid;

    // Personne existante.
    self.searchField = [[NSSearchField alloc] init];
    self.searchField.placeholderString = @"Nom, prénom, n°, année";
    self.searchField.delegate = self;
    self.searchField.target = self;
    self.searchField.action = @selector(searchChanged:);
    NSTableView *table = [[NSTableView alloc] init];
    for (NSArray *c in @[@[@"name", @"Nom", @260], @[@"life", @"Dates", @90], @[@"id", @"N°", @60]]) {
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        col.title = c[1];
        col.width = [c[2] doubleValue];
        [table addTableColumn:col];
    }
    table.dataSource = self;
    table.delegate = self;
    table.target = self;
    table.doubleAction = @selector(ok:);
    table.usesAlternatingRowBackgroundColors = YES;
    self.resultsTable = table;
    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.documentView = table;
    scroll.hasVerticalScroller = YES;
    [scroll.heightAnchor constraintEqualToConstant:200].active = YES;
    [scroll.widthAnchor constraintGreaterThanOrEqualToConstant:460].active = YES;
    NSStackView *existing = [NSStackView stackViewWithViews:@[self.searchField, scroll]];
    existing.orientation = NSUserInterfaceLayoutOrientationVertical;
    existing.alignment = NSLayoutAttributeLeading;
    existing.hidden = YES;
    self.existingPane = existing;

    // Union, pour un enfant d'une personne qui en a plusieurs.
    NSMutableArray *views = [NSMutableArray arrayWithArray:@[heading, self.modeControl, self.creationPane, self.existingPane]];
    NSArray<MGGraphUnion *> *unions = self.kind == MGRelativeKindChild && self.person ? [self.session.familyGraph unionsOf:self.person] : @[];
    if (unions.count > 1) {
        self.unionPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        for (MGGraphUnion *u in unions) {
            NSString *spouse = u.spouseHandle ? [MGTreeSession displayNameForSummary:[self.session summaryForHandle:u.spouseHandle]] : @"conjoint inconnu";
            [self.unionPopup addItemWithTitle:[NSString stringWithFormat:@"Avec %@", spouse]];
            self.unionPopup.lastItem.representedObject = u.familyHandle;
        }
        [views addObject:[NSStackView stackViewWithViews:@[[NSTextField labelWithString:@"Union :"], self.unionPopup]]];
    }
    if (self.kind == MGRelativeKindNewPerson) self.modeControl.hidden = YES;

    NSButton *cancel = [NSButton buttonWithTitle:@"Annuler" target:self action:@selector(cancel:)];
    cancel.keyEquivalent = @"\e";
    NSButton *ok = [NSButton buttonWithTitle:@"Ajouter" target:self action:@selector(ok:)];
    ok.keyEquivalent = @"\r";
    NSStackView *buttons = [[NSStackView alloc] init];
    [buttons setViews:@[cancel, ok] inGravity:NSStackViewGravityTrailing];
    [views addObject:buttons];

    NSStackView *main = [NSStackView stackViewWithViews:views];
    main.orientation = NSUserInterfaceLayoutOrientationVertical;
    main.alignment = NSLayoutAttributeLeading;
    main.spacing = 12;
    main.edgeInsets = NSEdgeInsetsMake(18, 20, 18, 20);
    main.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:main];
    [NSLayoutConstraint activateConstraints:@[
        [main.topAnchor constraintEqualToAnchor:content.topAnchor],
        [main.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [main.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [main.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [buttons.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-40],
    ]];
    self.mainStack = main;
    [self fitWindow];
}

#pragma mark Recherche

- (void)fitWindow
{
    [self.mainStack layoutSubtreeIfNeeded];
    NSSize size = self.mainStack.fittingSize;
    NSRect frame = self.window.frame;
    NSRect content = [self.window contentRectForFrameRect:frame];
    CGFloat dy = size.height - content.size.height;
    // La feuille garde son bord supérieur en changeant de hauteur.
    frame.origin.y -= dy;
    frame.size.height += dy;
    frame.size.width = [self.window frameRectForContentRect:NSMakeRect(0, 0, MAX(520, size.width), size.height)].size.width;
    [self.window setFrame:frame display:YES animate:self.window.isVisible];
}

- (void)modeChanged:(id)sender
{
    BOOL existing = self.modeControl.selectedSegment == 1;
    self.creationPane.hidden = existing;
    self.existingPane.hidden = !existing;
    [self fitWindow];
    [self.window makeFirstResponder:existing ? self.searchField : self.givenField];
}

- (void)searchChanged:(id)sender { [self updateResults]; }

- (void)updateResults
{
    NSMutableArray *list = [NSMutableArray array];
    NSString *query = self.searchField.stringValue ?: @"";
    for (MGPersonGroup *g in [self.session.personIndex groupsMatchingQuery:query]) {
        for (MGPersonSummary *s in g.persons) {
            if ([self.excluded containsObject:s.handle]) continue;
            [list addObject:s];
            if (list.count >= 500) break;
        }
        if (list.count >= 500) break;
    }
    self.results = list;
    [self.resultsTable reloadData];
    if (list.count) [self.resultsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return (NSInteger)self.results.count; }

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSTextField *f = [tableView makeViewWithIdentifier:column.identifier owner:self];
    if (!f) {
        f = [NSTextField labelWithString:@""];
        f.identifier = column.identifier;
        f.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    MGPersonSummary *s = self.results[row];
    if ([column.identifier isEqualToString:@"name"]) f.stringValue = [MGTreeSession sortNameForSummary:s];
    else if ([column.identifier isEqualToString:@"life"]) f.stringValue = [MGTreeSession lifeSpanForSummary:s];
    else f.stringValue = s.grampsID;
    f.textColor = [column.identifier isEqualToString:@"name"] ? [NSColor labelColor] : [NSColor secondaryLabelColor];
    return f;
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command
{
    if (control != self.searchField) return NO;
    if (command == @selector(moveDown:) || command == @selector(moveUp:)) {
        NSInteger row = self.resultsTable.selectedRow + (command == @selector(moveDown:) ? 1 : -1);
        if (row >= 0 && row < (NSInteger)self.results.count) {
            [self.resultsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
            [self.resultsTable scrollRowToVisible:row];
        }
        return YES;
    }
    if (command == @selector(insertNewline:)) { [self ok:nil]; return YES; }
    return NO;
}

#pragma mark Feuille

- (void)beginSheetForWindow:(NSWindow *)window completion:(void (^)(MGRelativeChoice *))completion
{
    self.completion = completion;
    self.parentWindow = window;
    [window beginSheet:self.window completionHandler:nil];
    [self.window makeFirstResponder:self.givenField];
}

- (void)finishWith:(MGRelativeChoice *)choice
{
    [self.parentWindow endSheet:self.window];
    if (self.completion) self.completion(choice);
    self.completion = nil;
}

- (void)cancel:(id)sender { [self finishWith:nil]; }

- (void)ok:(id)sender
{
    [self.window makeFirstResponder:nil];
    MGRelativeChoice *choice = [[MGRelativeChoice alloc] init];
    choice.familyHandle = self.unionPopup.selectedItem.representedObject;
    if (self.modeControl.selectedSegment == 1) {
        NSInteger row = self.resultsTable.selectedRow;
        if (row < 0 || row >= (NSInteger)self.results.count) { NSBeep(); return; }
        choice.existingHandle = self.results[row].handle;
    } else {
        choice.given = [self.givenField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        choice.surname = [self.surnameField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        choice.gender = (MGGender)self.genderPopup.selectedTag;
        if (!choice.given.length && !choice.surname.length) { NSBeep(); return; }
    }
    [self finishWith:choice];
}

@end
