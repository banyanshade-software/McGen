//
//  MGObjectListViewController.m
//  McGen
//

#import "MGObjectListViewController.h"
#import "MGGrampsEnums.h"

MGObjectKind MGObjectKindForListKind(MGObjectListKind kind)
{
    switch (kind) {
        case MGObjectListSources: return MGObjectKindSource;
        case MGObjectListRepositories: return MGObjectKindRepository;
        case MGObjectListPlaces: return MGObjectKindPlace;
        case MGObjectListMedia: return MGObjectKindMedia;
        case MGObjectListNotes: return MGObjectKindNote;
        case MGObjectListTags: return MGObjectKindTag;
    }
    return MGObjectKindSource;
}

static NSString *Folded(NSString *s)
{
    return [s stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil] ?: @"";
}

static NSString *EnumName(NSString *cls, NSDictionary *value)
{
    if (![value isKindOfClass:[NSDictionary class]]) return @"";
    NSString *custom = value[@"string"];
    if ([value[@"value"] integerValue] == 0 && custom.length) return custom;
    return MGGrampsEnumTables()[cls][value[@"value"]].lastObject ?: @"";
}

/// Ligne de la liste : un objet, et pour les lieux ses sous-lieux.
@interface MGObjectRow : NSObject
@property (nonatomic, copy) NSString *handle;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, copy) NSString *grampsID;
@property (nonatomic, copy) NSString *searchKey;
@property (nonatomic, strong, nullable) NSColor *color;
@property (nonatomic, strong) NSMutableArray<MGObjectRow *> *children;
@end
@implementation MGObjectRow
- (instancetype)init { self = [super init]; _children = [NSMutableArray array]; return self; }
@end

@interface MGObjectListViewController () <NSOutlineViewDataSource, NSOutlineViewDelegate>
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) NSPopUpButton *kindPopup;
@property (nonatomic, strong) NSSearchField *searchField;
@property (nonatomic, strong) NSOutlineView *outlineView;
@property (nonatomic, strong) NSButton *addButton;
@property (nonatomic, strong) NSTextField *statusLabel;
@property (nonatomic, strong) NSArray<MGObjectRow *> *allRows;      // racines (lieux : hiérarchie)
@property (nonatomic, strong) NSArray<MGObjectRow *> *displayed;
@property (nonatomic, strong) NSMutableDictionary<NSString *, MGObjectRow *> *rowsByHandle;
@property (nonatomic, strong) NSMutableDictionary<NSString *, MGObjectRow *> *parents;
@property (nonatomic) BOOL updating;
@end

@implementation MGObjectListViewController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) _session = session;
    return self;
}

+ (NSString *)titleOfObject:(NSDictionary *)json kind:(MGObjectKind)kind session:(MGTreeSession *)session
{
    switch (kind) {
        case MGObjectKindSource: return json[@"title"] ?: @"";
        case MGObjectKindRepository: return json[@"name"] ?: @"";
        case MGObjectKindPlace: {
            MGPlace *p = [session.database placeWithHandle:json[@"handle"]];
            return [session.formatter displayPlace:p date:nil] ?: json[@"name"][@"value"] ?: @"";
        }
        case MGObjectKindMedia: {
            NSString *d = json[@"desc"];
            return d.length ? d : [json[@"path"] lastPathComponent] ?: @"";
        }
        case MGObjectKindNote: {
            NSString *text = json[@"text"][@"string"] ?: @"";
            NSString *line = [[text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] firstObject] ?: @"";
            line = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (line.length > 90) line = [[line substringToIndex:90] stringByAppendingString:@"…"];
            return line.length ? line : @"(note vide)";
        }
        case MGObjectKindTag: return json[@"name"] ?: @"";
        default: return json[@"gramps_id"] ?: @"";
    }
}

- (void)loadView
{
    NSView *root = [[NSView alloc] init];

    NSPopUpButton *kind = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [kind addItemsWithTitles:@[@"Sources", @"Dépôts", @"Lieux", @"Médias", @"Notes", @"Étiquettes"]];
    kind.target = self;
    kind.action = @selector(kindChanged:);
    kind.translatesAutoresizingMaskIntoConstraints = NO;
    self.kindPopup = kind;

    NSButton *add = [NSButton buttonWithTitle:@"+" target:self action:@selector(addObject:)];
    add.bezelStyle = NSBezelStyleRounded;
    add.translatesAutoresizingMaskIntoConstraints = NO;
    add.toolTip = @"Nouveau";
    self.addButton = add;

    NSSearchField *search = [[NSSearchField alloc] init];
    search.placeholderString = @"Rechercher";
    search.sendsSearchStringImmediately = YES;
    search.target = self;
    search.action = @selector(searchChanged:);
    search.translatesAutoresizingMaskIntoConstraints = NO;
    self.searchField = search;

    NSOutlineView *outline = [[NSOutlineView alloc] init];
    outline.dataSource = self;
    outline.delegate = self;
    outline.usesAlternatingRowBackgroundColors = YES;
    outline.style = NSTableViewStyleFullWidth;
    outline.indentationPerLevel = 14;
    outline.autosaveName = @"MGObjectList";
    outline.autosaveTableColumns = YES;
    for (NSArray *c in @[@[@"title", @"Nom", @210], @[@"detail", @"Type", @110], @[@"id", @"N°", @60]]) {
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

    for (NSView *v in @[kind, add, search, scroll, self.statusLabel]) [root addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [kind.topAnchor constraintEqualToAnchor:root.topAnchor constant:8],
        [kind.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:8],
        [add.centerYAnchor constraintEqualToAnchor:kind.centerYAnchor],
        [add.leadingAnchor constraintEqualToAnchor:kind.trailingAnchor constant:6],
        [search.centerYAnchor constraintEqualToAnchor:kind.centerYAnchor],
        [search.leadingAnchor constraintEqualToAnchor:add.trailingAnchor constant:8],
        [search.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-8],
        [scroll.topAnchor constraintEqualToAnchor:kind.bottomAnchor constant:8],
        [scroll.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [self.statusLabel.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:4],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:10],
        [self.statusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:root.trailingAnchor constant:-10],
        [self.statusLabel.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-5],
    ]];
    [kind setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    self.view = root;
    [self.kindPopup selectItemAtIndex:self.listKind];
    [self reload];
}

#pragma mark Données

- (void)setListKind:(MGObjectListKind)listKind
{
    if (_listKind == listKind) return;
    _listKind = listKind;
    if (!self.isViewLoaded) return;
    [self.kindPopup selectItemAtIndex:listKind];
    self.searchField.stringValue = @"";
    [self reload];
}

- (void)kindChanged:(NSPopUpButton *)sender
{
    self.listKind = (MGObjectListKind)sender.indexOfSelectedItem;
    if (self.objectChosen) self.objectChosen(self.listKind, nil);
}

- (void)reload
{
    if (!self.isViewLoaded) return;
    NSString *selected = self.selectedHandle;
    MGGrampsDatabase *db = self.session.database;
    MGObjectKind kind = MGObjectKindForListKind(self.listKind);
    self.rowsByHandle = [NSMutableDictionary dictionary];
    self.parents = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *enclosing = [NSMutableDictionary dictionary];
    for (NSString *h in [db handlesOfKind:kind]) {
        NSDictionary *j = [db JSONForHandle:h kind:kind error:NULL];
        if (!j) continue;
        MGObjectRow *r = [[MGObjectRow alloc] init];
        r.handle = h;
        r.grampsID = j[@"gramps_id"] ?: @"";
        switch (kind) {
            case MGObjectKindPlace: {
                r.title = j[@"name"][@"value"] ?: @"";
                r.detail = EnumName(@"PlaceType", j[@"place_type"]);
                NSString *up = [[j[@"placeref_list"] firstObject] objectForKey:@"ref"];
                if (up.length) enclosing[h] = up;
                r.searchKey = Folded([MGObjectListViewController titleOfObject:j kind:kind session:self.session]);
                break;
            }
            case MGObjectKindSource: r.title = j[@"title"] ?: @""; r.detail = j[@"author"] ?: @""; break;
            case MGObjectKindRepository: r.title = j[@"name"] ?: @""; r.detail = EnumName(@"RepositoryType", j[@"type"]); break;
            case MGObjectKindMedia:
                r.title = [MGObjectListViewController titleOfObject:j kind:kind session:self.session];
                r.detail = j[@"mime"] ?: @"";
                break;
            case MGObjectKindNote:
                r.title = [MGObjectListViewController titleOfObject:j kind:kind session:self.session];
                r.detail = EnumName(@"NoteType", j[@"type"]);
                r.searchKey = Folded(j[@"text"][@"string"] ?: @"");
                break;
            case MGObjectKindTag: {
                r.title = j[@"name"] ?: @"";
                r.detail = @"";
                r.color = [MGObjectListViewController colorFromGramps:j[@"color"]];
                break;
            }
            default: r.title = r.grampsID; r.detail = @"";
        }
        if (!r.searchKey) r.searchKey = Folded([NSString stringWithFormat:@"%@ %@", r.title, r.detail]);
        r.searchKey = [r.searchKey stringByAppendingFormat:@" %@", Folded(r.grampsID)];
        self.rowsByHandle[h] = r;
    }
    NSMutableArray *roots = [NSMutableArray array];
    for (MGObjectRow *r in self.rowsByHandle.allValues) {
        MGObjectRow *parent = self.rowsByHandle[enclosing[r.handle] ?: @""];
        // Une boucle dans la hiérarchie des lieux ne doit pas faire disparaître de lieux.
        BOOL loop = NO;
        NSMutableSet *seen = [NSMutableSet set];
        for (MGObjectRow *up = parent; up; up = self.rowsByHandle[enclosing[up.handle] ?: @""]) {
            if (up == r || [seen containsObject:up.handle]) { loop = YES; break; }
            [seen addObject:up.handle];
        }
        if (parent && !loop) {
            [parent.children addObject:r];
            self.parents[r.handle] = parent;
        } else {
            [roots addObject:r];
        }
    }
    NSComparator byTitle = ^NSComparisonResult(MGObjectRow *a, MGObjectRow *b) {
        if (self.listKind == MGObjectListTags) return NSOrderedSame;
        return [a.title localizedStandardCompare:b.title];
    };
    [roots sortUsingComparator:byTitle];
    for (MGObjectRow *r in self.rowsByHandle.allValues) [r.children sortUsingComparator:byTitle];
    if (self.listKind == MGObjectListTags) {
        [roots sortUsingComparator:^NSComparisonResult(MGObjectRow *a, MGObjectRow *b) {
            NSInteger pa = [[db JSONForHandle:a.handle kind:MGObjectKindTag error:NULL][@"priority"] integerValue];
            NSInteger pb = [[db JSONForHandle:b.handle kind:MGObjectKindTag error:NULL][@"priority"] integerValue];
            return pa < pb ? NSOrderedAscending : pa > pb ? NSOrderedDescending : NSOrderedSame;
        }];
    }
    self.allRows = roots;
    self.addButton.enabled = self.session.isEditable && self.listKind != MGObjectListMedia && self.listKind != MGObjectListNotes;
    self.addButton.toolTip = self.listKind == MGObjectListMedia ? @"Les médias s'ajoutent depuis un fait (image de l'acte)"
                           : self.listKind == MGObjectListNotes ? @"Les notes s'ajoutent depuis l'objet qu'elles concernent" : @"Nouveau";
    NSTableColumn *detail = [self.outlineView tableColumnWithIdentifier:@"detail"];
    detail.title = @[@"Auteur", @"Type", @"Type", @"Type MIME", @"Type", @""][self.listKind];
    detail.hidden = self.listKind == MGObjectListTags;
    [self.outlineView tableColumnWithIdentifier:@"id"].hidden = self.listKind == MGObjectListTags;
    [self applySearch];
    [self selectHandle:selected kind:self.listKind];
}

+ (NSColor *)colorFromGramps:(NSString *)value
{
    // Gramps : « #rrggbb » (éditeur) ou « #rrrrggggbbbb » (ancien format).
    if (![value isKindOfClass:[NSString class]] || ![value hasPrefix:@"#"]) return nil;
    NSString *hex = [value substringFromIndex:1];
    NSUInteger n = hex.length / 3;
    if (n < 2 || hex.length % 3) return nil;
    CGFloat c[3];
    for (int i = 0; i < 3; i++) {
        unsigned v = 0;
        [[NSScanner scannerWithString:[hex substringWithRange:NSMakeRange(i * n, 2)]] scanHexInt:&v];
        c[i] = v / 255.0;
    }
    return [NSColor colorWithSRGBRed:c[0] green:c[1] blue:c[2] alpha:1];
}

- (void)searchChanged:(id)sender { [self applySearch]; }

- (void)applySearch
{
    NSArray *words = [Folded(self.searchField.stringValue) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    words = [words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
    if (!words.count) {
        self.displayed = self.allRows;
    } else {
        NSMutableArray *found = [NSMutableArray array];
        for (MGObjectRow *r in self.rowsByHandle.allValues) {
            BOOL all = YES;
            for (NSString *w in words) if (![r.searchKey containsString:w]) { all = NO; break; }
            if (all) [found addObject:r];
        }
        [found sortUsingComparator:^NSComparisonResult(MGObjectRow *a, MGObjectRow *b) { return [a.title localizedStandardCompare:b.title]; }];
        self.displayed = found;
    }
    self.updating = YES;
    [self.outlineView reloadData];
    self.updating = NO;
    NSUInteger total = self.rowsByHandle.count;
    NSString *noun = @[@"source", @"dépôt", @"lieu", @"média", @"note", @"étiquette"][self.listKind];
    NSString *plural = self.listKind == MGObjectListPlaces ? @"lieux" : [noun stringByAppendingString:@"s"];
    self.statusLabel.stringValue = words.count
        ? [NSString stringWithFormat:@"%lu sur %lu %@", (unsigned long)self.displayed.count, (unsigned long)total, total > 1 ? plural : noun]
        : [NSString stringWithFormat:@"%lu %@", (unsigned long)total, total > 1 ? plural : noun];
}

- (BOOL)searching { return self.searchField.stringValue.length > 0; }

- (NSString *)selectedHandle
{
    NSInteger row = self.outlineView.selectedRow;
    return row < 0 ? nil : [(MGObjectRow *)[self.outlineView itemAtRow:row] handle];
}

- (void)selectHandle:(NSString *)handle kind:(MGObjectListKind)kind
{
    [self view];
    self.listKind = kind;
    MGObjectRow *r = handle ? self.rowsByHandle[handle] : nil;
    self.updating = YES;
    if (!r) {
        [self.outlineView deselectAll:nil];
    } else {
        if (!self.searching) {
            NSMutableArray *chain = [NSMutableArray array];
            for (MGObjectRow *p = self.parents[r.handle]; p; p = self.parents[p.handle]) [chain insertObject:p atIndex:0];
            for (MGObjectRow *p in chain) [self.outlineView expandItem:p];
        }
        NSInteger row = [self.outlineView rowForItem:r];
        if (row >= 0) {
            [self.outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
            [self.outlineView scrollRowToVisible:row];
        }
    }
    self.updating = NO;
}

- (void)addObject:(id)sender
{
    if (self.newObjectRequested) self.newObjectRequested(self.listKind);
}

#pragma mark Liste

- (NSArray *)childrenOf:(MGObjectRow *)item
{
    if (!item) return self.displayed;
    return self.searching ? @[] : item.children;
}

- (NSInteger)outlineView:(NSOutlineView *)ov numberOfChildrenOfItem:(id)item { return (NSInteger)[self childrenOf:item].count; }
- (id)outlineView:(NSOutlineView *)ov child:(NSInteger)index ofItem:(id)item { return [self childrenOf:item][index]; }
- (BOOL)outlineView:(NSOutlineView *)ov isItemExpandable:(id)item { return [self childrenOf:item].count > 0; }

- (NSView *)outlineView:(NSOutlineView *)ov viewForTableColumn:(NSTableColumn *)column item:(MGObjectRow *)item
{
    NSTableCellView *cell = [ov makeViewWithIdentifier:column.identifier owner:self];
    if (!cell) {
        cell = [[NSTableCellView alloc] init];
        cell.identifier = column.identifier;
        NSTextField *t = [NSTextField labelWithString:@""];
        t.lineBreakMode = NSLineBreakByTruncatingTail;
        t.translatesAutoresizingMaskIntoConstraints = NO;
        [cell addSubview:t];
        cell.textField = t;
        [NSLayoutConstraint activateConstraints:@[
            [t.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:2],
            [t.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor constant:-2],
            [t.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
        ]];
    }
    NSString *ident = column.identifier;
    if ([ident isEqualToString:@"title"]) {
        if (item.color) {
            NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:@"● "
                attributes:@{NSForegroundColorAttributeName: item.color}];
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:item.title
                attributes:@{NSForegroundColorAttributeName: NSColor.labelColor}]];
            cell.textField.attributedStringValue = s;
        } else {
            cell.textField.stringValue = item.title.length ? item.title : @"(sans nom)";
        }
        cell.textField.textColor = item.title.length || item.color ? NSColor.labelColor : NSColor.secondaryLabelColor;
    } else if ([ident isEqualToString:@"detail"]) {
        cell.textField.stringValue = item.detail ?: @"";
        cell.textField.textColor = NSColor.secondaryLabelColor;
    } else {
        cell.textField.stringValue = item.grampsID ?: @"";
        cell.textField.textColor = NSColor.secondaryLabelColor;
    }
    return cell;
}

- (void)outlineViewSelectionDidChange:(NSNotification *)note
{
    if (self.updating) return;
    if (self.objectChosen) self.objectChosen(self.listKind, self.selectedHandle);
}

@end
