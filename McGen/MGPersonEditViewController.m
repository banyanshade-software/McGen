//
//  MGPersonEditViewController.m
//  McGen
//

#import "MGPersonEditViewController.h"
#import "MGGrampsJSON.h"
#import "MGEditActions.h"
#import "MGFactService.h"
#import "MGDisplayFormatter.h"

@interface MGPersonEditViewController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, copy) NSString *handle;
@property (nonatomic, readwrite) NSString *personHandle;
@property (nonatomic, strong) NSMutableDictionary *person;          // copie de travail
@property (nonatomic, strong) NSMutableArray<NSMutableDictionary *> *alternateNames;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *filiations;   // famille, popups
@property (nonatomic, strong) NSTextField *givenField, *surnameField, *callField, *nickField, *titleField, *suffixField;
@property (nonatomic, strong) NSPopUpButton *genderPopup;
@property (nonatomic, strong) NSPopUpButton *tagsButton;
@property (nonatomic, strong) NSMutableArray<NSString *> *tags;
@property (nonatomic, strong) NSTableView *namesTable;
@end

/// Vue retournée : le formulaire commence en haut du panneau.
@interface MGFlippedView : NSView
@end
@implementation MGFlippedView
- (BOOL)isFlipped { return YES; }
@end

@implementation MGPersonEditViewController

+ (NSArray<NSArray *> *)relationChoices
{
    return @[@[@"Naissance", @1], @[@"Adoption", @2], @[@"Beau-parent (enfant du conjoint)", @3],
             @[@"Parrainage", @4], @[@"Placement (famille d'accueil)", @5], @[@"Inconnue", @6], @[@"Aucune", @0]];
}

+ (NSArray<NSArray *> *)nameTypeChoices
{
    return @[@[@"Nom de naissance", @2], @[@"Nom d'épouse", @3], @[@"Autre nom (alias)", @1], @[@"Inconnu", @-1]];
}

- (instancetype)initWithSession:(MGTreeSession *)session personHandle:(NSString *)handle
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _session = session;
        _handle = [handle copy];
        _personHandle = _handle;
        _person = [session.database JSONForHandle:handle kind:MGObjectKindPerson error:NULL] ?: [MGGrampsJSON templateForClass:@"Person"];
        _alternateNames = [NSMutableArray array];
        for (NSDictionary *n in _person[@"alternate_names"]) [_alternateNames addObject:[n mutableCopy]];
    }
    return self;
}

- (void)loadView
{
    self.view = [[NSView alloc] init];
    [self buildContent];
}

- (void)viewDidAppear
{
    [super viewDidAppear];
    [self.view.window makeFirstResponder:self.givenField];
}

#pragma mark Construction

- (NSTextField *)label:(NSString *)text
{
    NSTextField *l = [NSTextField labelWithString:text];
    l.alignment = NSTextAlignmentRight;
    return l;
}

- (NSTextField *)field:(NSString *)value
{
    NSTextField *f = [NSTextField textFieldWithString:value ?: @""];
    [f.widthAnchor constraintGreaterThanOrEqualToConstant:260].active = YES;
    return f;
}

- (NSPopUpButton *)popupWithChoices:(NSArray<NSArray *> *)choices selected:(NSInteger)value
{
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    for (NSArray *c in choices) {
        [p addItemWithTitle:c[0]];
        p.lastItem.tag = [c[1] integerValue];
    }
    [p selectItemWithTag:value];
    if (p.indexOfSelectedItem < 0) [p selectItemAtIndex:0];
    return p;
}

- (NSString *)nameString:(NSString *)key
{
    id v = self.person[@"primary_name"][key];
    return [v isKindOfClass:[NSString class]] ? v : @"";
}

- (void)buildContent
{
    NSView *content = self.view;
    NSDictionary *name = self.person[@"primary_name"];
    NSDictionary *surname = [name[@"surname_list"] firstObject];
    NSString *person = [self.session.formatter displayPerson:[self.session.database personWithHandle:self.handle]] ?: @"";

    NSTextField *heading = [NSTextField labelWithString:person.length ? person : @"Personne"];
    heading.font = [NSFont systemFontOfSize:20 weight:NSFontWeightSemibold];
    heading.lineBreakMode = NSLineBreakByTruncatingTail;
    NSTextField *mode = [NSTextField labelWithString:@"MODIFICATION"];
    mode.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
    mode.textColor = [NSColor controlAccentColor];

    self.givenField = [self field:[self nameString:@"first_name"]];
    self.surnameField = [self field:[surname[@"surname"] isKindOfClass:[NSString class]] ? surname[@"surname"] : @""];
    self.callField = [self field:[self nameString:@"call"]];
    self.nickField = [self field:[self nameString:@"nick"]];
    self.titleField = [self field:[self nameString:@"title"]];
    self.suffixField = [self field:[self nameString:@"suffix"]];
    self.genderPopup = [self popupWithChoices:@[@[@"Homme", @1], @[@"Femme", @0], @[@"Inconnu", @2], @[@"Autre", @3]]
                                     selected:[self.person[@"gender"] integerValue]];
    NSGridView *grid = [NSGridView gridViewWithViews:@[
        @[[self label:@"Prénoms :"], self.givenField],
        @[[self label:@"Nom :"], self.surnameField],
        @[[self label:@"Prénom usuel :"], self.callField],
        @[[self label:@"Surnom :"], self.nickField],
        @[[self label:@"Titre :"], self.titleField],
        @[[self label:@"Suffixe :"], self.suffixField],
        @[[self label:@"Sexe :"], self.genderPopup],
        @[[self label:@"Étiquettes :"], [self buildTagsButton]],
    ]];
    grid.rowSpacing = 6;
    grid.columnSpacing = 8;
    [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;

    // Noms alternatifs.
    NSTextField *altTitle = [NSTextField labelWithString:@"Autres noms"];
    altTitle.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    NSTableView *table = [[NSTableView alloc] init];
    for (NSArray *c in @[@[@"type", @"Type", @150], @[@"given", @"Prénoms", @140], @[@"surname", @"Nom", @140]]) {
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        col.title = c[1];
        col.width = [c[2] doubleValue];
        [table addTableColumn:col];
    }
    table.dataSource = self;
    table.delegate = self;
    table.usesAlternatingRowBackgroundColors = YES;
    self.namesTable = table;
    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.documentView = table;
    scroll.hasVerticalScroller = YES;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll.heightAnchor constraintEqualToConstant:96].active = YES;
    NSSegmentedControl *addRemove = [NSSegmentedControl segmentedControlWithImages:@[[NSImage imageNamed:NSImageNameAddTemplate], [NSImage imageNamed:NSImageNameRemoveTemplate]]
                                                                      trackingMode:NSSegmentSwitchTrackingMomentary target:self action:@selector(addRemoveName:)];

    // Filiation envers chaque famille parentale.
    NSGridView *filiationGrid = [[NSGridView alloc] init];
    filiationGrid.rowSpacing = 6;
    filiationGrid.columnSpacing = 8;
    self.filiations = [NSMutableArray array];
    for (NSString *fh in self.person[@"parent_family_list"]) {
        NSDictionary *family = [self.session.database JSONForHandle:fh kind:MGObjectKindFamily error:NULL];
        NSDictionary *ref = nil;
        for (NSDictionary *r in family[@"child_ref_list"]) if ([r[@"ref"] isEqual:self.handle]) ref = r;
        if (!ref) continue;
        NSMutableArray *parts = [NSMutableArray array];
        NSPopUpButton *fp = nil, *mp = nil;
        NSMutableArray *row = [NSMutableArray array];
        for (NSString *slot in @[@"father_handle", @"mother_handle"]) {
            NSString *ph = [family[slot] isKindOfClass:[NSString class]] ? family[slot] : nil;
            if (!ph) continue;
            NSString *pname = [self.session.formatter displayPerson:[self.session.database personWithHandle:ph]] ?: @"?";
            [parts addObject:pname];
            NSPopUpButton *p = [self popupWithChoices:[MGPersonEditViewController relationChoices]
                                             selected:[ref[[slot isEqualToString:@"father_handle"] ? @"frel" : @"mrel"][@"value"] integerValue]];
            if ([slot isEqualToString:@"father_handle"]) fp = p; else mp = p;
            NSTextField *l = [NSTextField labelWithString:[NSString stringWithFormat:@"%@ %@ :", [slot isEqualToString:@"father_handle"] ? @"Père," : @"Mère,", pname]];
            l.lineBreakMode = NSLineBreakByTruncatingTail;
            [l.widthAnchor constraintLessThanOrEqualToConstant:300].active = YES;
            [row addObject:@[l, p]];
        }
        if (!row.count) continue;
        for (NSArray *cells in row) [filiationGrid addRowWithViews:cells];
        [self.filiations addObject:@{@"family": fh, @"father": fp ?: [NSNull null], @"mother": mp ?: [NSNull null]}];
    }
    NSTextField *filTitle = [NSTextField labelWithString:@"Filiation"];
    filTitle.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];

    // Ajout des proches (le père et la mère seulement s'ils manquent).
    MGFamilyGraph *g = self.session.familyGraph;
    NSMutableArray *relativeButtons = [NSMutableArray array];
    NSArray *relatives = @[@[@"+ père", @"pere", @(![g fatherOf:self.handle])], @[@"+ mère", @"mere", @(![g motherOf:self.handle])],
                           @[@"+ conjoint", @"conjoint", @YES], @[@"+ enfant", @"enfant", @YES], @[@"+ frère ou sœur", @"fratrie", @YES]];
    for (NSArray *r in relatives) {
        if (![r[2] boolValue]) continue;
        NSButton *b = [NSButton buttonWithTitle:r[0] target:self action:@selector(relativeButton:)];
        b.identifier = r[1];
        b.bezelStyle = NSBezelStyleRecessed;
        b.controlSize = NSControlSizeSmall;
        [relativeButtons addObject:b];
    }
    NSTextField *famTitle = [NSTextField labelWithString:@"Ajouter un proche"];
    famTitle.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    NSStackView *relativesRow = [NSStackView stackViewWithViews:relativeButtons];

    // Faits : liste, modification, suppression, ajout.
    NSTextField *factsTitle = [NSTextField labelWithString:@"Faits"];
    factsTitle.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    NSGridView *factsGrid = [[NSGridView alloc] init];
    factsGrid.rowSpacing = 4;
    factsGrid.columnSpacing = 10;
    MGDisplayFormatter *fmt = self.session.formatter;
    for (MGFact *fact in [self.session.factService factsForPersonHandle:self.handle includeContext:NO]) {
        NSString *what = fact.type.localizedName ?: @"Fait";
        if (fact.origin == MGFactOriginParticipant && fact.role) what = [NSString stringWithFormat:@"%@ (%@)", what, fact.role.localizedName.lowercaseString];
        if (fact.origin == MGFactOriginFamily && fact.spouseHandle)
            what = [NSString stringWithFormat:@"%@ avec %@", what, [MGTreeSession displayNameForSummary:[self.session summaryForHandle:fact.spouseHandle]]];
        NSMutableArray *bits = [NSMutableArray array];
        NSString *date = [fmt stringFromDate:fact.date];
        if (date.length) [bits addObject:date];
        NSString *place = [fmt displayPlaceOfEvent:fact.event];
        if (place.length) [bits addObject:place];
        NSTextField *label = [NSTextField labelWithString:what];
        label.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        NSTextField *detail = [NSTextField labelWithString:[bits componentsJoinedByString:@", "]];
        detail.font = [NSFont systemFontOfSize:12];
        detail.textColor = [NSColor secondaryLabelColor];
        detail.lineBreakMode = NSLineBreakByTruncatingTail;
        [detail setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        NSButton *edit = [NSButton buttonWithTitle:@"modifier" target:self action:@selector(relativeButton:)];
        edit.identifier = [@"fait-modifier:" stringByAppendingString:fact.event.handle];
        edit.bezelStyle = NSBezelStyleInline;
        edit.controlSize = NSControlSizeSmall;
        NSButton *del = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"trash" accessibilityDescription:@"Supprimer"]
                                           target:self action:@selector(relativeButton:)];
        del.identifier = [NSString stringWithFormat:@"fait-supprimer:%@:%@", fact.event.handle, fact.origin == MGFactOriginParticipant ? @"participant" : @"fait"];
        del.bordered = NO;
        del.toolTip = fact.origin == MGFactOriginParticipant ? @"Retirer la personne de cet événement" : @"Supprimer ce fait";
        [factsGrid addRowWithViews:@[label, detail, edit, del]];
    }
    if (!factsGrid.numberOfRows) [factsGrid addRowWithViews:@[[NSTextField labelWithString:@"Aucun fait."]]];
    for (NSInteger i = 0; i < factsGrid.numberOfRows; i++) [factsGrid rowAtIndex:i].yPlacement = NSGridCellPlacementCenter;
    NSPopUpButton *addFact = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    addFact.controlSize = NSControlSizeSmall;
    addFact.bezelStyle = NSBezelStyleRecessed;
    [addFact addItemWithTitle:@"+ Ajouter un fait"];
    NSArray *factTypes = @[@[@"Naissance", @12], @[@"Baptême", @15], @[@"Mariage", @1], @[@"Décès", @13], @[@"Inhumation", @19],
                           @[@"Profession", @37], @[@"Résidence", @42], @[@"Recensement", @21], @[@"Autre…", @0]];
    for (NSArray *ft in factTypes) {
        NSMenuItem *it = [addFact.menu addItemWithTitle:ft[0] action:@selector(addFactItem:) keyEquivalent:@""];
        it.target = self;
        it.tag = [ft[1] integerValue];
    }

    NSButton *cancel = [NSButton buttonWithTitle:@"Annuler" target:self action:@selector(cancelButton:)];
    cancel.keyEquivalent = @"\e";
    NSButton *ok = [NSButton buttonWithTitle:@"Enregistrer" target:self action:@selector(saveButton:)];
    ok.keyEquivalent = @"\r";
    ok.bezelColor = [NSColor controlAccentColor];
    NSStackView *buttons = [[NSStackView alloc] init];
    [buttons setViews:@[cancel, ok] inGravity:NSStackViewGravityTrailing];

    NSMutableArray *views = [NSMutableArray arrayWithArray:@[mode, heading, grid, altTitle, scroll, addRemove]];
    if (self.filiations.count) {
        [filiationGrid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        [views addObjectsFromArray:@[filTitle, filiationGrid]];
    }
    [views addObjectsFromArray:@[factsTitle, factsGrid, addFact, famTitle, relativesRow, buttons]];
    NSStackView *main = [NSStackView stackViewWithViews:views];
    main.orientation = NSUserInterfaceLayoutOrientationVertical;
    main.alignment = NSLayoutAttributeLeading;
    main.spacing = 10;
    [main setCustomSpacing:2 afterView:mode];
    [main setCustomSpacing:16 afterView:heading];
    [main setCustomSpacing:16 afterView:grid];
    [main setCustomSpacing:18 afterView:relativesRow];
    [main setCustomSpacing:16 afterView:addFact];
    [main setCustomSpacing:4 afterView:factsTitle];
    main.edgeInsets = NSEdgeInsetsMake(18, 20, 18, 20);
    main.translatesAutoresizingMaskIntoConstraints = NO;
    // Le formulaire défile dans le panneau.
    NSScrollView *outer = [[NSScrollView alloc] init];
    outer.hasVerticalScroller = YES;
    outer.drawsBackground = YES;
    outer.backgroundColor = [NSColor textBackgroundColor];
    outer.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *doc = [[MGFlippedView alloc] init];
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:main];
    outer.documentView = doc;
    [content addSubview:outer];
    [NSLayoutConstraint activateConstraints:@[
        [outer.topAnchor constraintEqualToAnchor:content.topAnchor],
        [outer.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [outer.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [outer.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [doc.widthAnchor constraintEqualToAnchor:outer.contentView.widthAnchor],
        [main.topAnchor constraintEqualToAnchor:doc.topAnchor],
        [main.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [main.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor],
        [main.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
        [heading.widthAnchor constraintLessThanOrEqualToAnchor:main.widthAnchor constant:-40],
        [scroll.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-40],
        [buttons.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-40],
    ]];
}

#pragma mark Noms alternatifs

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return (NSInteger)self.alternateNames.count; }

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSMutableDictionary *n = self.alternateNames[row];
    NSString *ident = column.identifier;
    if ([ident isEqualToString:@"type"]) {
        NSPopUpButton *p = [self popupWithChoices:[MGPersonEditViewController nameTypeChoices] selected:[n[@"type"][@"value"] integerValue]];
        p.bordered = NO;
        p.font = [NSFont systemFontOfSize:12];
        p.tag = row;
        p.target = self;
        p.action = @selector(nameTypeChanged:);
        return p;
    }
    NSTextField *f = [NSTextField textFieldWithString:@""];
    f.bordered = NO;
    f.drawsBackground = NO;
    f.tag = row;
    f.identifier = ident;
    f.target = self;
    f.action = @selector(nameFieldChanged:);
    f.delegate = (id<NSTextFieldDelegate>)self;
    if ([ident isEqualToString:@"given"]) f.stringValue = n[@"first_name"] ?: @"";
    else f.stringValue = [[n[@"surname_list"] firstObject][@"surname"] isKindOfClass:[NSString class]] ? [n[@"surname_list"] firstObject][@"surname"] : @"";
    return f;
}

- (void)controlTextDidEndEditing:(NSNotification *)note
{
    if ([note.object isKindOfClass:[NSTextField class]] && [note.object superview] && [(NSTextField *)note.object identifier]) [self nameFieldChanged:note.object];
}

- (void)nameFieldChanged:(NSTextField *)f
{
    if (f.tag < 0 || f.tag >= (NSInteger)self.alternateNames.count) return;
    NSMutableDictionary *n = self.alternateNames[f.tag];
    if ([f.identifier isEqualToString:@"given"]) n[@"first_name"] = f.stringValue;
    else if ([f.identifier isEqualToString:@"surname"]) {
        NSMutableArray *list = [NSMutableArray arrayWithArray:n[@"surname_list"] ?: @[]];
        NSMutableDictionary *s = list.count ? [list[0] mutableCopy] : [MGGrampsJSON templateForClass:@"Surname"];
        s[@"surname"] = f.stringValue;
        if (list.count) list[0] = s; else [list addObject:s];
        n[@"surname_list"] = list;
    }
}

- (void)nameTypeChanged:(NSPopUpButton *)p
{
    if (p.tag < 0 || p.tag >= (NSInteger)self.alternateNames.count) return;
    self.alternateNames[p.tag][@"type"] = [@{@"_class": @"NameType", @"value": @(p.selectedTag), @"string": @""} mutableCopy];
}

- (void)addRemoveName:(NSSegmentedControl *)sender
{
    [self.view.window makeFirstResponder:nil];
    if (sender.selectedSegment == 0) {
        NSMutableDictionary *n = [MGGrampsJSON templateForClass:@"Name"];
        n[@"type"] = [@{@"_class": @"NameType", @"value": @2, @"string": @""} mutableCopy];
        NSMutableDictionary *s = [MGGrampsJSON templateForClass:@"Surname"];
        n[@"surname_list"] = [NSMutableArray arrayWithObject:s];
        [self.alternateNames addObject:n];
    } else if (self.namesTable.selectedRow >= 0) {
        [self.alternateNames removeObjectAtIndex:(NSUInteger)self.namesTable.selectedRow];
    }
    [self.namesTable reloadData];
}

#pragma mark Actions

- (void)addFactItem:(NSMenuItem *)sender
{
    if (self.relativeRequested) self.relativeRequested([NSString stringWithFormat:@"fait-nouveau:%ld", (long)sender.tag]);
}

- (void)relativeButton:(NSButton *)sender
{
    if (self.relativeRequested) self.relativeRequested(sender.identifier);
}

- (void)cancelButton:(id)sender { [self cancel]; }
- (void)saveButton:(id)sender { [self save]; }

- (void)cancel
{
    if (self.finished) self.finished(NO);
}

#pragma mark Étiquettes

- (NSPopUpButton *)buildTagsButton
{
    self.tags = [NSMutableArray arrayWithArray:self.person[@"tag_list"] ?: @[]];
    NSPopUpButton *b = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    b.menu.delegate = (id<NSMenuDelegate>)self;
    self.tagsButton = b;
    [self menuNeedsUpdate:b.menu];
    return b;
}

- (NSArray<NSDictionary *> *)allTags
{
    MGGrampsDatabase *db = self.session.database;
    NSMutableArray *tags = [NSMutableArray array];
    for (NSString *h in [db handlesOfKind:MGObjectKindTag]) {
        NSDictionary *t = [db JSONForHandle:h kind:MGObjectKindTag error:NULL];
        if (t) [tags addObject:t];
    }
    [tags sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"priority"] compare:b[@"priority"]]; }];
    return tags;
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    if (menu != self.tagsButton.menu) return;
    [menu removeAllItems];
    NSArray *all = [self allTags];
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *t in all) if ([self.tags containsObject:t[@"handle"]]) [names addObject:t[@"name"] ?: @"?"];
    [menu addItemWithTitle:names.count ? [names componentsJoinedByString:@", "] : @"Aucune" action:nil keyEquivalent:@""];
    for (NSDictionary *t in all) {
        NSMenuItem *i = [menu addItemWithTitle:t[@"name"] ?: @"?" action:@selector(toggleTag:) keyEquivalent:@""];
        i.target = self;
        i.representedObject = t[@"handle"];
        i.state = [self.tags containsObject:t[@"handle"]] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    if (!all.count) {
        NSMenuItem *i = [menu addItemWithTitle:@"Aucune étiquette dans la base (vue Sources › Étiquettes)" action:nil keyEquivalent:@""];
        i.enabled = NO;
    }
}

- (void)toggleTag:(NSMenuItem *)sender
{
    NSString *h = sender.representedObject;
    if ([self.tags containsObject:h]) [self.tags removeObject:h];
    else [self.tags addObject:h];
    [self menuNeedsUpdate:self.tagsButton.menu];
}

static NSString *Trimmed(NSTextField *f) { return [f.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]; }

- (BOOL)save
{
    [self.view.window makeFirstResponder:nil];   // valide le champ en cours d'édition
    NSString *handle = self.handle;
    NSArray *altNames = [self.alternateNames copy];
    NSString *given = Trimmed(self.givenField), *surname = Trimmed(self.surnameField), *call = Trimmed(self.callField);
    NSString *nick = Trimmed(self.nickField), *title = Trimmed(self.titleField), *suffix = Trimmed(self.suffixField);
    NSInteger gender = self.genderPopup.selectedTag;
    NSArray *tags = [self.tags copy];
    NSMutableArray *filiations = [NSMutableArray array];
    for (NSDictionary *f in self.filiations) {
        NSPopUpButton *fp = f[@"father"] == [NSNull null] ? nil : f[@"father"], *mp = f[@"mother"] == [NSNull null] ? nil : f[@"mother"];
        [filiations addObject:@[f[@"family"], @(fp ? fp.selectedTag : -1), @(mp ? mp.selectedTag : -1)]];
    }
    NSString *label = [NSString stringWithFormat:@"Modifier %@", given.length ? given : @"la personne"];
    MGChangeSet *set = [self.session performAction:label window:self.view.window block:^BOOL(MGWriteTransaction *t, NSError **e) {
        NSMutableDictionary *p = [t objectWithHandle:handle kind:MGObjectKindPerson];
        if (!p) return NO;
        NSMutableDictionary *name = p[@"primary_name"];
        name[@"first_name"] = given;
        name[@"call"] = call;
        name[@"nick"] = nick;
        name[@"title"] = title;
        name[@"suffix"] = suffix;
        NSMutableArray *surnames = [NSMutableArray arrayWithArray:name[@"surname_list"] ?: @[]];
        NSMutableDictionary *s = surnames.count ? [surnames[0] mutableCopy] : [MGGrampsJSON templateForClass:@"Surname"];
        s[@"surname"] = surname;
        if (surnames.count) surnames[0] = s; else [surnames addObject:s];
        name[@"surname_list"] = surnames;
        p[@"gender"] = @(gender);
        p[@"alternate_names"] = [NSMutableArray arrayWithArray:altNames];
        if (tags && ![tags isEqualToArray:p[@"tag_list"] ?: @[]]) p[@"tag_list"] = [NSMutableArray arrayWithArray:tags];
        if (![t commitObject:p kind:MGObjectKindPerson error:e]) return NO;
        for (NSArray *f in filiations) {
            NSMutableDictionary *family = [t objectWithHandle:f[0] kind:MGObjectKindFamily];
            NSInteger frel = [f[1] integerValue], mrel = [f[2] integerValue];
            for (NSDictionary *r in family[@"child_ref_list"]) {
                if (![r[@"ref"] isEqual:handle]) continue;
                if (frel < 0) frel = [r[@"frel"][@"value"] integerValue];
                if (mrel < 0) mrel = [r[@"mrel"][@"value"] integerValue];
                // N'enregistre la famille que si la filiation change.
                if (frel == [r[@"frel"][@"value"] integerValue] && mrel == [r[@"mrel"][@"value"] integerValue]) break;
                if (![t setRelationOfChild:handle inFamily:f[0] toFather:frel toMother:mrel error:e]) return NO;
                break;
            }
        }
        return YES;
    }];
    if (!set) return NO;
    if (self.finished) self.finished(YES);
    return YES;
}

@end
