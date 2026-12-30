//
//  MGPersonListViewController.m
//  McGen
//

#import "MGPersonListViewController.h"

/// Au-delà, les groupes trouvés par une recherche restent repliés.
static const NSUInteger MGExpandAllLimit = 60;

@interface MGPersonListViewController () <NSOutlineViewDataSource, NSOutlineViewDelegate>
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) NSSearchField *searchField;
@property (nonatomic, strong) NSPopUpButton *filterButton;
@property (nonatomic, strong) NSOutlineView *outlineView;
@property (nonatomic, strong) NSTextField *statusLabel;
@property (nonatomic, readwrite) NSArray<MGPersonGroup *> *displayedGroups;
/// Patronymes dépliés hors recherche (conservés d'une recherche à l'autre).
@property (nonatomic, strong) NSMutableSet<NSString *> *expandedTitles;
@property (nonatomic, copy, nullable) NSString *revealedHandle;
@property (nonatomic) BOOL updating;
@end

@implementation MGPersonListViewController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _session = session;
        _searchText = @"";
        _filter = [[MGPersonFilter alloc] init];
        _expandedTitles = [NSMutableSet set];
        _displayedGroups = session.personIndex.groups;
    }
    return self;
}

- (void)loadView
{
    NSView *root = [[NSView alloc] init];

    NSSearchField *search = [[NSSearchField alloc] init];
    search.placeholderString = @"Nom, prénom, n°, année";
    search.delegate = self;
    search.sendsSearchStringImmediately = YES;
    search.sendsWholeSearchString = NO;
    search.target = self;
    search.action = @selector(searchChanged:);
    search.translatesAutoresizingMaskIntoConstraints = NO;
    search.toolTip = @"Recherche dans l’index (⌘F) — ex. « Testard Anatole 1907 »";
    self.searchField = search;

    NSPopUpButton *filter = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    filter.bezelStyle = NSBezelStyleTexturedRounded;
    filter.translatesAutoresizingMaskIntoConstraints = NO;
    filter.menu.delegate = (id<NSMenuDelegate>)self;
    filter.toolTip = @"Filtrer : sexe, vivants ou décédés, étiquette";
    self.filterButton = filter;
    [self updateFilterButton];

    NSOutlineView *outline = [[NSOutlineView alloc] init];
    outline.dataSource = self;
    outline.delegate = self;
    outline.usesAlternatingRowBackgroundColors = YES;
    outline.allowsMultipleSelection = NO;
    outline.style = NSTableViewStyleFullWidth;
    outline.autosaveName = @"MGPersonIndex";
    outline.autosaveTableColumns = YES;
    outline.indentationPerLevel = 14;
    outline.target = self;
    outline.doubleAction = @selector(rowDoubleClicked:);
    NSArray *columns = @[@[@"name", @"Nom", @200], @[@"life", @"Dates", @90], @[@"id", @"N°", @60]];
    for (NSArray *c in columns) {
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        col.title = c[1];
        col.width = [c[2] doubleValue];
        [outline addTableColumn:col];
    }
    outline.outlineTableColumn = outline.tableColumns.firstObject;
    self.outlineView = outline;

    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.documentView = outline;
    scroll.hasVerticalScroller = YES;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;

    self.statusLabel = [NSTextField labelWithString:@""];
    self.statusLabel.font = [NSFont systemFontOfSize:11];
    self.statusLabel.textColor = [NSColor secondaryLabelColor];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    for (NSView *v in @[search, filter, scroll, self.statusLabel]) [root addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [search.topAnchor constraintEqualToAnchor:root.topAnchor constant:8],
        [search.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:8],
        [filter.centerYAnchor constraintEqualToAnchor:search.centerYAnchor],
        [filter.leadingAnchor constraintEqualToAnchor:search.trailingAnchor constant:6],
        [filter.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-8],
        [scroll.topAnchor constraintEqualToAnchor:search.bottomAnchor constant:8],
        [scroll.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [self.statusLabel.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:4],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:10],
        [self.statusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:root.trailingAnchor constant:-10],
        [self.statusLabel.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-5],
    ]];
    self.view = root;
    [self updateStatus];
}

#pragma mark - Recherche

- (void)focusSearchField
{
    [self view];
    [self.view.window makeFirstResponder:self.searchField];
    [self.searchField selectText:nil];
}

- (void)searchChanged:(NSSearchField *)sender
{
    self.searchText = sender.stringValue;
}

- (void)setSearchText:(NSString *)searchText
{
    _searchText = [searchText copy] ?: @"";
    if (_searchField && ![_searchField.stringValue isEqualToString:_searchText]) _searchField.stringValue = _searchText;
    [self reloadGroups];
}

- (BOOL)isSearching
{
    return [self.searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].length > 0 || !self.filter.isEmpty;
}

#pragma mark - Filtres

- (void)setFilter:(MGPersonFilter *)filter
{
    _filter = [filter copy] ?: [[MGPersonFilter alloc] init];
    [self updateFilterButton];
    [self reloadGroups];
}

- (void)updateFilterButton
{
    if (!self.filterButton) return;
    [self menuNeedsUpdate:self.filterButton.menu];
    NSImage *icon = [NSImage imageWithSystemSymbolName:self.filter.isEmpty ? @"line.3.horizontal.decrease.circle"
                                                                            : @"line.3.horizontal.decrease.circle.fill"
                                accessibilityDescription:@"Filtres"];
    NSMenuItem *first = self.filterButton.menu.itemArray.firstObject;
    first.image = icon;
    first.title = @"";
    self.filterButton.contentTintColor = self.filter.isEmpty ? nil : NSColor.controlAccentColor;
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    if (menu != self.filterButton.menu) return;
    NSImage *icon = menu.itemArray.firstObject.image;
    [menu removeAllItems];
    NSMenuItem *head = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];   // titre du bouton (menu déroulant)
    head.image = icon;
    MGPersonFilter *f = self.filter;
    void (^section)(NSString *) = ^(NSString *title) {
        if (menu.numberOfItems > 1) [menu addItem:[NSMenuItem separatorItem]];
        NSMenuItem *h = [menu addItemWithTitle:title action:nil keyEquivalent:@""];
        h.enabled = NO;
    };
    NSMenuItem *(^item)(NSString *, SEL, NSInteger, BOOL) = ^NSMenuItem *(NSString *title, SEL action, NSInteger tag, BOOL on) {
        NSMenuItem *i = [menu addItemWithTitle:title action:action keyEquivalent:@""];
        i.target = self;
        i.tag = tag;
        i.state = on ? NSControlStateValueOn : NSControlStateValueOff;
        i.indentationLevel = 1;
        return i;
    };
    section(@"Sexe");
    item(@"Tous", @selector(genderChosen:), -1, f.gender < 0);
    item(@"Hommes", @selector(genderChosen:), MGGenderMale, f.gender == MGGenderMale);
    item(@"Femmes", @selector(genderChosen:), MGGenderFemale, f.gender == MGGenderFemale);
    item(@"Inconnu", @selector(genderChosen:), MGGenderUnknown, f.gender == MGGenderUnknown);
    section(@"Vivants ou décédés");
    item(@"Tous", @selector(livingChosen:), MGLivingAny, f.living == MGLivingAny);
    item(@"Vivants", @selector(livingChosen:), MGLivingAlive, f.living == MGLivingAlive).toolTip
        = @"Sans décès connu et nés il y a moins de 110 ans (ou sans date)";
    item(@"Décédés", @selector(livingChosen:), MGLivingDeceased, f.living == MGLivingDeceased);
    MGGrampsDatabase *db = self.session.database;
    NSArray *tags = [db handlesOfKind:MGObjectKindTag];
    if (tags.count) {
        section(@"Étiquette");
        item(@"Toutes", @selector(tagChosen:), 0, !f.tagHandle.length).representedObject = nil;
        NSMutableArray *sorted = [NSMutableArray array];
        for (NSString *h in tags) {
            NSDictionary *t = [db JSONForHandle:h kind:MGObjectKindTag error:NULL];
            if (t) [sorted addObject:t];
        }
        [sorted sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"priority"] compare:b[@"priority"]];
        }];
        for (NSDictionary *t in sorted) {
            NSMenuItem *i = item(t[@"name"] ?: @"?", @selector(tagChosen:), 1, [f.tagHandle isEqualToString:t[@"handle"]]);
            i.representedObject = t[@"handle"];
        }
    }
    if (!f.isEmpty) {
        [menu addItem:[NSMenuItem separatorItem]];
        item(@"Retirer les filtres", @selector(clearFilters:), 0, NO).indentationLevel = 0;
    }
}

- (void)genderChosen:(NSMenuItem *)sender { MGPersonFilter *f = [self.filter copy]; f.gender = sender.tag; self.filter = f; }
- (void)livingChosen:(NSMenuItem *)sender { MGPersonFilter *f = [self.filter copy]; f.living = sender.tag; self.filter = f; }
- (void)tagChosen:(NSMenuItem *)sender { MGPersonFilter *f = [self.filter copy]; f.tagHandle = sender.representedObject; self.filter = f; }
- (void)clearFilters:(id)sender { self.filter = [[MGPersonFilter alloc] init]; }

- (void)reloadGroups
{
    self.displayedGroups = [self.session.personIndex groupsMatchingQuery:self.searchText filter:self.filter];
    if (!_outlineView) return;
    self.updating = YES;
    [self.outlineView reloadData];
    if (self.isSearching) {
        if (self.displayedGroups.count <= MGExpandAllLimit) {
            for (MGPersonGroup *g in self.displayedGroups) [self.outlineView expandItem:g];
        }
    } else {
        for (MGPersonGroup *g in self.displayedGroups) {
            if ([self.expandedTitles containsObject:g.title]) [self.outlineView expandItem:g];
        }
    }
    self.updating = NO;
    [self selectHandle:self.revealedHandle scroll:!self.isSearching];
    if (self.isSearching) [self.outlineView scrollRowToVisible:0];
    [self updateStatus];
}

- (void)reloadIndex
{
    [self reloadGroups];
}

- (void)updateStatus
{
    NSUInteger persons = 0;
    for (MGPersonGroup *g in self.displayedGroups) persons += g.persons.count;
    NSUInteger total = self.session.personIndex.count;
    NSString *text;
    if (self.isSearching) {
        text = persons ? [NSString stringWithFormat:@"%lu personne%@ trouvée%@ sur %lu", (unsigned long)persons,
                          persons > 1 ? @"s" : @"", persons > 1 ? @"s" : @"", (unsigned long)total]
                       : @"Aucune personne trouvée";
    } else {
        text = [NSString stringWithFormat:@"%lu personne%@ · %lu patronyme%@", (unsigned long)total, total > 1 ? @"s" : @"",
                (unsigned long)self.displayedGroups.count, self.displayedGroups.count > 1 ? @"s" : @""];
    }
    self.statusLabel.stringValue = text;
}

/// Première personne affichée (Entrée dans le champ de recherche).
- (nullable MGPersonSummary *)firstDisplayedPerson
{
    return self.displayedGroups.firstObject.persons.firstObject;
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command
{
    if (control != self.searchField) return NO;
    if (command == @selector(insertNewline:)) {
        // Entrée : la personne sélectionnée, ou la première trouvée.
        MGPersonSummary *s = [[self.outlineView itemAtRow:self.outlineView.selectedRow] isKindOfClass:[MGPersonSummary class]]
            ? [self.outlineView itemAtRow:self.outlineView.selectedRow] : self.firstDisplayedPerson;
        if (s && self.personChosen) self.personChosen(s.handle);
        return YES;
    }
    if (command == @selector(moveDown:)) {
        // ↓ : passe dans la liste, sur la première personne.
        MGPersonSummary *s = self.firstDisplayedPerson;
        [self.view.window makeFirstResponder:self.outlineView];
        if (s) {
            NSInteger row = [self.outlineView rowForItem:s];
            if (row < 0) { [self.outlineView expandItem:self.displayedGroups.firstObject]; row = [self.outlineView rowForItem:s]; }
            if (row >= 0) [self.outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
        }
        return YES;
    }
    if (command == @selector(cancelOperation:)) {
        self.searchText = @"";
        return YES;
    }
    return NO;
}

#pragma mark - Sélection

- (nullable MGPersonGroup *)displayedGroupOfHandle:(NSString *)handle
{
    for (MGPersonGroup *g in self.displayedGroups)
        for (MGPersonSummary *s in g.persons) if ([s.handle isEqualToString:handle]) return g;
    return nil;
}

- (void)selectHandle:(nullable NSString *)handle scroll:(BOOL)scroll
{
    self.updating = YES;
    MGPersonGroup *group = handle ? [self displayedGroupOfHandle:handle] : nil;
    NSInteger row = -1;
    if (group) {
        if (![self.outlineView isItemExpanded:group]) {
            [self.outlineView expandItem:group];
            if (!self.isSearching) [self.expandedTitles addObject:group.title];
        }
        for (MGPersonSummary *s in group.persons) {
            if ([s.handle isEqualToString:handle]) { row = [self.outlineView rowForItem:s]; break; }
        }
    }
    if (row >= 0) {
        [self.outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
        if (scroll) [self.outlineView scrollRowToVisible:row];
    } else {
        [self.outlineView deselectAll:nil];
    }
    self.updating = NO;
}

- (void)revealPerson:(NSString *)handle
{
    [self view];
    self.revealedHandle = handle;
    [self selectHandle:handle scroll:YES];
}

- (void)outlineViewSelectionDidChange:(NSNotification *)notification
{
    if (self.updating) return;
    id item = [self.outlineView itemAtRow:self.outlineView.selectedRow];
    if (![item isKindOfClass:[MGPersonSummary class]]) return;
    self.revealedHandle = [item handle];
    if (self.personChosen) self.personChosen([item handle]);
}

- (void)rowDoubleClicked:(id)sender
{
    id item = [self.outlineView itemAtRow:self.outlineView.clickedRow];
    if ([item isKindOfClass:[MGPersonGroup class]]) {
        if ([self.outlineView isItemExpanded:item]) [self.outlineView.animator collapseItem:item];
        else [self.outlineView.animator expandItem:item];
    }
}

- (void)outlineViewItemDidExpand:(NSNotification *)notification
{
    MGPersonGroup *g = notification.userInfo[@"NSObject"];
    if (!self.updating && !self.isSearching && g.title) [self.expandedTitles addObject:g.title];
}

- (void)outlineViewItemDidCollapse:(NSNotification *)notification
{
    MGPersonGroup *g = notification.userInfo[@"NSObject"];
    if (!self.updating && !self.isSearching && g.title) [self.expandedTitles removeObject:g.title];
}

#pragma mark - Données

- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
    if (!item) return (NSInteger)self.displayedGroups.count;
    if ([item isKindOfClass:[MGPersonGroup class]]) return (NSInteger)[item persons].count;
    return 0;
}

- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
    if (!item) return self.displayedGroups[index];
    return [item persons][index];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
    return [item isKindOfClass:[MGPersonGroup class]];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldSelectItem:(id)item
{
    return [item isKindOfClass:[MGPersonSummary class]];
}

- (NSView *)outlineView:(NSOutlineView *)outlineView viewForTableColumn:(NSTableColumn *)column item:(id)item
{
    NSTableCellView *cell = [outlineView makeViewWithIdentifier:column.identifier owner:self];
    if (!cell) {
        cell = [[NSTableCellView alloc] init];
        cell.identifier = column.identifier;
        NSTextField *text = [NSTextField labelWithString:@""];
        text.lineBreakMode = NSLineBreakByTruncatingTail;
        text.translatesAutoresizingMaskIntoConstraints = NO;
        [cell addSubview:text];
        cell.textField = text;
        [NSLayoutConstraint activateConstraints:@[
            [text.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:2],
            [text.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor constant:-2],
            [text.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
        ]];
    }
    NSString *ident = column.identifier;
    NSTextField *field = cell.textField;
    if ([item isKindOfClass:[MGPersonGroup class]]) {
        MGPersonGroup *g = item;
        if ([ident isEqualToString:@"name"]) {
            NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:g.title attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold], NSForegroundColorAttributeName: [NSColor labelColor]}];
            NSString *count = g.persons.count == g.totalCount ? [NSString stringWithFormat:@"  %lu", (unsigned long)g.totalCount]
                                                              : [NSString stringWithFormat:@"  %lu / %lu", (unsigned long)g.persons.count, (unsigned long)g.totalCount];
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:count attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:11], NSForegroundColorAttributeName: [NSColor tertiaryLabelColor]}]];
            field.attributedStringValue = s;
        } else {
            field.stringValue = @"";
        }
        return cell;
    }
    MGPersonSummary *s = item;
    field.font = [NSFont systemFontOfSize:13];
    if ([ident isEqualToString:@"name"]) {
        field.stringValue = s.givenName.length ? s.givenName : @"…";
        field.textColor = [NSColor labelColor];
    } else if ([ident isEqualToString:@"life"]) {
        field.stringValue = [MGTreeSession lifeSpanForSummary:s];
        field.textColor = [NSColor secondaryLabelColor];
    } else {
        field.stringValue = s.grampsID;
        field.textColor = [NSColor secondaryLabelColor];
    }
    return cell;
}

@end
