//
//  MGObjectEditorViewController.m
//  McGen
//

#import "MGObjectEditorViewController.h"
#import "MGObjectActions.h"
#import "MGFactActions.h"
#import "MGDateParser.h"
#import "MGGrampsEnums.h"
#import <ImageIO/ImageIO.h>

@interface MGObjectFlippedView : NSView
@end
@implementation MGObjectFlippedView
- (BOOL)isFlipped { return YES; }
@end

static NSString *Trim(NSString *s)
{
    return [s ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *Folded(NSString *s)
{
    return [s stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil] ?: @"";
}

static NSTextField *Label(NSString *s)
{
    NSTextField *l = [NSTextField labelWithString:s];
    l.alignment = NSTextAlignmentRight;
    return l;
}

static NSTextField *Hint(NSString *s)
{
    NSTextField *l = [NSTextField wrappingLabelWithString:s ?: @""];
    l.font = [NSFont systemFontOfSize:11];
    l.textColor = NSColor.secondaryLabelColor;
    return l;
}

static NSTextField *Section(NSString *s)
{
    NSTextField *l = [NSTextField labelWithString:s];
    l.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    return l;
}

/// Types énumérés de Gramps dans l'ordre de leurs valeurs (Inconnu et Personnalisé exclus).
static NSPopUpButton *EnumPopup(NSString *cls, NSInteger selected)
{
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    NSDictionary<NSNumber *, NSArray *> *table = MGGrampsEnumTables()[cls];
    NSArray *values = [table.allKeys sortedArrayUsingSelector:@selector(compare:)];
    for (NSNumber *v in values) {
        if (v.integerValue <= 0 && v.integerValue != selected) continue;
        [p addItemWithTitle:table[v].lastObject];
        p.lastItem.tag = v.integerValue;
    }
    if (![p selectItemWithTag:selected]) [p selectItemAtIndex:0];
    return p;
}

/// Note rattachée à l'objet : existante (handle) ou nouvelle.
@interface MGInlineNote : NSObject
@property (nonatomic, copy, nullable) NSString *handle;
@property (nonatomic, copy) NSString *original;
@property (nonatomic) NSInteger type;
@property (nonatomic, strong) NSTextView *textView;
@end
@implementation MGInlineNote
@end

@interface MGObjectEditorViewController () <NSTextFieldDelegate, NSTextViewDelegate, NSComboBoxDataSource, NSComboBoxDelegate, NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, readwrite, nullable) NSString *handle;
@property (nonatomic, readwrite) MGObjectListKind kind;
@property (nonatomic, readwrite) BOOL hasChanges;
@property (nonatomic, strong, nullable) NSDictionary *json;
@property (nonatomic, strong) NSScrollView *scrollView;
@property (nonatomic, strong) NSStackView *stack;
@property (nonatomic, strong) NSTextField *emptyLabel;
@property (nonatomic, strong) NSButton *saveButton, *revertButton;
// Champs de la fiche affichée.
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSControl *> *fields;
@property (nonatomic, strong) NSTextView *noteTextView;
@property (nonatomic, strong) NSTextField *dateHint;
@property (nonatomic, weak) NSGridView *mediaGrid;
@property (nonatomic, strong) NSImageView *preview;
@property (nonatomic, strong) NSColorWell *colorWell;
@property (nonatomic, strong) NSMutableArray<MGInlineNote *> *notes;
@property (nonatomic, strong) NSStackView *notesStack;
// Lieu englobant : choix parmi les lieux.
@property (nonatomic, strong) NSArray<NSString *> *placeTitles, *placeHandles, *placeFolded;
// Dépôts d'une source.
@property (nonatomic, strong) NSArray<NSString *> *repoTitles, *repoHandles;
@property (nonatomic, strong) NSMutableArray<NSMutableArray *> *repoRefs;   // @[handle, cote]
@property (nonatomic, strong) NSTableView *repoTable;
@end

@implementation MGObjectEditorViewController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) _session = session;
    return self;
}

- (MGGrampsDatabase *)db { return self.session.database; }
- (BOOL)editable { return self.session.isEditable && self.editing; }
- (BOOL)canEdit { return self.session.isEditable && self.json != nil; }

- (void)setEditing:(BOOL)editing
{
    editing = editing && self.canEdit;
    if (_editing == editing) return;
    _editing = editing;
    if (!editing && self.isNew) self.json = nil;   // création abandonnée
    else if (!editing && self.handle) self.json = [self.db JSONForHandle:self.handle kind:MGObjectKindForListKind(self.kind) error:NULL];
    [self rebuild];
    if (editing) [self.view.window makeFirstResponder:self.fields[@"name"] ?: self.noteTextView];
    if (self.editingChanged) self.editingChanged(editing);
}

- (void)loadView
{
    NSView *root = [[NSView alloc] init];
    MGObjectFlippedView *doc = [[MGObjectFlippedView alloc] init];
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    NSStackView *stack = [NSStackView stackViewWithViews:@[]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 10;
    stack.edgeInsets = NSEdgeInsetsMake(18, 20, 18, 20);
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:stack];
    self.stack = stack;

    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.documentView = doc;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView = scroll;

    self.saveButton = [NSButton buttonWithTitle:@"Enregistrer" target:self action:@selector(saveClicked:)];
    self.saveButton.keyEquivalent = @"\r";
    self.saveButton.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    self.saveButton.toolTip = @"Enregistrer (⌘↩)";
    self.revertButton = [NSButton buttonWithTitle:@"Annuler les modifications" target:self action:@selector(revertClicked:)];
    NSStackView *buttons = [NSStackView stackViewWithViews:@[self.revertButton, self.saveButton]];
    buttons.translatesAutoresizingMaskIntoConstraints = NO;

    self.emptyLabel = [NSTextField labelWithString:@"Choisissez un élément dans la liste."];
    self.emptyLabel.textColor = NSColor.secondaryLabelColor;
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;

    for (NSView *v in @[scroll, buttons, self.emptyLabel]) [root addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:root.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [buttons.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:8],
        [buttons.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-20],
        [buttons.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-14],
        [doc.leadingAnchor constraintEqualToAnchor:scroll.contentView.leadingAnchor],
        [doc.trailingAnchor constraintEqualToAnchor:scroll.contentView.trailingAnchor],
        [doc.topAnchor constraintEqualToAnchor:scroll.contentView.topAnchor],
        [stack.topAnchor constraintEqualToAnchor:doc.topAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:root.centerXAnchor],
        [self.emptyLabel.centerYAnchor constraintEqualToAnchor:root.centerYAnchor],
    ]];
    self.view = root;
    [self rebuild];
}

#pragma mark Affichage

- (void)showObject:(NSString *)handle kind:(MGObjectListKind)kind
{
    self.kind = kind;
    self.handle = handle;
    self.json = handle ? [self.db JSONForHandle:handle kind:MGObjectKindForListKind(kind) error:NULL] : nil;
    if (!self.json) self.handle = nil;
    BOOL wasEditing = _editing;
    _editing = NO;
    [self rebuild];
    if (wasEditing && self.editingChanged) self.editingChanged(NO);
}

- (void)newObjectOfKind:(MGObjectListKind)kind
{
    self.kind = kind;
    self.handle = nil;
    self.json = @{};
    _editing = NO;
    self.editing = YES;
    self.hasChanges = YES;
    [self updateButtons];
}

- (BOOL)isNew { return self.json && !self.handle; }

- (void)rebuild
{
    if (!self.isViewLoaded) return;
    for (NSView *v in self.stack.arrangedSubviews.copy) [v removeFromSuperview];
    self.fields = [NSMutableDictionary dictionary];
    self.notes = [NSMutableArray array];
    self.noteTextView = nil; self.preview = nil; self.colorWell = nil; self.dateHint = nil; self.repoTable = nil;
    self.hasChanges = NO;
    BOOL showing = self.json != nil;
    self.emptyLabel.hidden = showing;
    self.scrollView.hidden = !showing;
    if (showing) {
        NSString *kindTitle = @[@"SOURCE", @"DÉPÔT", @"LIEU", @"MÉDIA", @"NOTE", @"ÉTIQUETTE"][self.kind];
        NSString *newTitle = @[@"Nouvelle source", @"Nouveau dépôt", @"Nouveau lieu", @"", @"", @"Nouvelle étiquette"][self.kind];
        NSTextField *caption = [NSTextField labelWithString:self.isNew ? [@"CRÉATION · " stringByAppendingString:kindTitle]
                                                            : self.editing ? [@"MODIFICATION · " stringByAppendingString:kindTitle] : kindTitle];
        caption.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
        caption.textColor = self.editing ? NSColor.controlAccentColor : [NSColor colorWithSRGBRed:0.29 green:0.31 blue:0.55 alpha:1];
        NSString *title = self.isNew ? newTitle
            : [MGObjectListViewController titleOfObject:self.json kind:MGObjectKindForListKind(self.kind) session:self.session];
        NSTextField *header = [NSTextField wrappingLabelWithString:title.length ? title : @"(sans nom)"];
        header.font = [NSFont systemFontOfSize:20 weight:NSFontWeightBold];
        header.selectable = YES;
        [self.stack addArrangedSubview:caption];
        [self.stack addArrangedSubview:header];
        [self.stack setCustomSpacing:2 afterView:caption];
        switch (self.kind) {
            case MGObjectListSources: [self buildSource]; break;
            case MGObjectListRepositories: [self buildRepository]; break;
            case MGObjectListPlaces: [self buildPlace]; break;
            case MGObjectListMedia: [self buildMedia]; break;
            case MGObjectListNotes: [self buildNote]; break;
            case MGObjectListTags: [self buildTag]; break;
        }
        if (self.kind != MGObjectListNotes && self.kind != MGObjectListTags) [self buildNotes];
        if (!self.isNew) [self buildUsage];
        for (NSView *v in self.stack.arrangedSubviews) {
            if ([v isKindOfClass:[NSGridView class]] || [v isKindOfClass:[NSScrollView class]] || v == self.notesStack)
                [v.trailingAnchor constraintEqualToAnchor:self.stack.trailingAnchor constant:-20].active = YES;
        }
        if (!self.editable) [self makeReadOnly];
    }
    [self updateButtons];
}

/// Fiche en lecture : champs sans cadre, menus remplacés par leur valeur.
- (void)makeReadOnly
{
    for (NSString *key in self.fields.allKeys) {
        NSControl *c = self.fields[key];
        if ([c isKindOfClass:[NSPopUpButton class]] || [c isKindOfClass:[NSComboBox class]]) {
            NSString *value = [c isKindOfClass:[NSPopUpButton class]] ? ((NSPopUpButton *)c).titleOfSelectedItem : c.stringValue;
            NSTextField *l = [NSTextField labelWithString:value.length ? value : @"—"];
            l.selectable = YES;
            if (!value.length) l.textColor = NSColor.tertiaryLabelColor;
            NSGridView *grid = [c.superview isKindOfClass:[NSGridView class]] ? (NSGridView *)c.superview : nil;
            NSGridCell *cell = [grid cellForView:c];
            if (cell) cell.contentView = l;
        } else if ([c isKindOfClass:[NSTextField class]]) {
            NSTextField *f = (NSTextField *)c;
            f.editable = NO;
            f.selectable = YES;
            f.bordered = NO;
            f.bezeled = NO;
            f.drawsBackground = NO;
            if (!f.stringValue.length) {
                f.stringValue = @"—";
                f.textColor = NSColor.tertiaryLabelColor;
            }
        } else {
            c.enabled = NO;
        }
    }
    for (MGInlineNote *n in self.notes) n.textView.drawsBackground = NO;
    self.noteTextView.drawsBackground = NO;
}

- (void)updateButtons
{
    BOOL showing = self.json != nil;
    self.saveButton.hidden = self.revertButton.hidden = !showing || !self.editable;
    self.saveButton.enabled = self.hasChanges;
    // Annuler quitte le mode modification sans enregistrer (le stylo, lui, enregistre).
    self.revertButton.enabled = YES;
    self.revertButton.title = @"Annuler";
}

- (NSTextField *)field:(NSString *)key value:(NSString *)value placeholder:(NSString *)placeholder
{
    NSTextField *f = [NSTextField textFieldWithString:value ?: @""];
    f.placeholderString = placeholder;
    f.delegate = self;
    self.fields[key] = f;
    return f;
}

- (NSGridView *)grid:(NSArray<NSArray<NSView *> *> *)rows
{
    NSGridView *g = [NSGridView gridViewWithViews:rows];
    g.rowSpacing = 8;
    g.columnSpacing = 8;
    [g columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    g.rowAlignment = NSGridRowAlignmentFirstBaseline;
    [g columnAtIndex:0].width = 110;
    [self.stack addArrangedSubview:g];
    [self.stack setCustomSpacing:18 afterView:g];
    return g;
}

- (NSPopUpButton *)popup:(NSString *)key cls:(NSString *)cls value:(NSDictionary *)value fallback:(NSInteger)fallback
{
    NSInteger v = [value isKindOfClass:[NSDictionary class]] ? [value[@"value"] integerValue] : fallback;
    NSPopUpButton *p = EnumPopup(cls, v);
    p.target = self;
    p.action = @selector(controlChanged:);
    self.fields[key] = p;
    return p;
}

- (NSTextView *)textViewWithString:(NSString *)s height:(CGFloat)height
{
    NSScrollView *scroll = [NSTextView scrollableTextView];
    NSTextView *tv = scroll.documentView;
    tv.string = s ?: @"";
    tv.font = [NSFont systemFontOfSize:13];
    tv.richText = NO;
    tv.allowsUndo = YES;
    tv.delegate = self;
    tv.editable = self.editable;
    scroll.borderType = NSBezelBorder;
    [scroll.heightAnchor constraintEqualToConstant:height].active = YES;
    return tv;
}

- (void)buildSource
{
    NSDictionary *j = self.json;
    [self grid:@[
        @[Label(@"Titre :"), [self field:@"name" value:j[@"title"] placeholder:@"Registre, fonds, ouvrage…"]],
        @[Label(@"Auteur :"), [self field:@"author" value:j[@"author"] placeholder:@"Commune, paroisse, auteur"]],
        @[Label(@"Publication :"), [self field:@"pubinfo" value:j[@"pubinfo"] placeholder:@"Années, éditeur…"]],
        @[Label(@"Abréviation :"), [self field:@"abbrev" value:j[@"abbrev"] placeholder:@""]],
    ]];
    // Dépôts.
    NSMutableArray *t = [NSMutableArray array], *h = [NSMutableArray array];
    for (NSString *rh in [self.db handlesOfKind:MGObjectKindRepository]) {
        NSDictionary *r = [self.db JSONForHandle:rh kind:MGObjectKindRepository error:NULL];
        [t addObject:[r[@"name"] length] ? r[@"name"] : r[@"gramps_id"] ?: @"?"];
        [h addObject:rh];
    }
    NSArray *order = [[NSArray arrayWithArray:t] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    NSMutableArray *sh = [NSMutableArray array];
    for (NSString *title in order) [sh addObject:h[[t indexOfObject:title]]];
    self.repoTitles = order; self.repoHandles = sh;
    self.repoRefs = [NSMutableArray array];
    for (NSDictionary *r in j[@"reporef_list"]) [self.repoRefs addObject:[@[r[@"ref"] ?: @"", r[@"call_number"] ?: @""] mutableCopy]];

    [self.stack addArrangedSubview:Section(@"Dépôts")];
    NSTableView *table = [[NSTableView alloc] init];
    table.dataSource = self;
    table.delegate = self;
    table.style = NSTableViewStylePlain;
    table.usesAlternatingRowBackgroundColors = YES;
    for (NSArray *c in @[@[@"repo", @"Dépôt", @220], @[@"call", @"Cote", @160]]) {
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        col.title = c[1];
        col.width = [c[2] doubleValue];
        [table addTableColumn:col];
    }
    table.rowHeight = 24;
    self.repoTable = table;
    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.documentView = table;
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;
    [scroll.heightAnchor constraintEqualToConstant:110].active = YES;
    [self.stack addArrangedSubview:scroll];
    NSSegmentedControl *pm = [NSSegmentedControl segmentedControlWithLabels:@[@"+", @"−"] trackingMode:NSSegmentSwitchTrackingMomentary
                                                                     target:self action:@selector(repoPlusMinus:)];
    pm.enabled = self.repoHandles.count > 0;
    pm.hidden = !self.editable;
    [self.stack addArrangedSubview:pm];
    if (!self.repoRefs.count && !self.editable) [self.stack addArrangedSubview:Hint(@"Aucun dépôt.")];
    if (!self.repoHandles.count && self.editable) [self.stack addArrangedSubview:Hint(@"Créez d'abord un dépôt (liste « Dépôts »).")];
    [self.stack setCustomSpacing:18 afterView:self.stack.arrangedSubviews.lastObject];
}

- (void)buildRepository
{
    NSDictionary *j = self.json;
    [self grid:@[
        @[Label(@"Nom :"), [self field:@"name" value:j[@"name"] placeholder:@"Archives départementales…"]],
        @[Label(@"Type :"), [self popup:@"type" cls:@"RepositoryType" value:j[@"type"] fallback:4]],
    ]];
}

- (void)buildPlace
{
    NSDictionary *j = self.json;
    NSMutableArray *t = [NSMutableArray array], *h = [NSMutableArray array];
    for (NSString *ph in [self.db handlesOfKind:MGObjectKindPlace]) {
        if ([ph isEqualToString:self.handle ?: @""]) continue;
        NSString *title = [self.session.formatter displayPlace:[self.db placeWithHandle:ph] date:nil];
        if (!title.length) continue;
        [t addObject:title];
        [h addObject:ph];
    }
    NSArray *order = [t sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    NSMutableArray *sh = [NSMutableArray array], *f = [NSMutableArray array];
    for (NSString *title in order) { [sh addObject:h[[t indexOfObject:title]]]; [f addObject:Folded(title)]; }
    self.placeTitles = order; self.placeHandles = sh; self.placeFolded = f;

    NSComboBox *enclosing = [[NSComboBox alloc] init];
    enclosing.usesDataSource = YES;
    enclosing.dataSource = self;
    enclosing.completes = YES;
    enclosing.delegate = self;
    enclosing.numberOfVisibleItems = 14;
    enclosing.placeholderString = @"Aucun (lieu de premier niveau)";
    NSString *up = [[j[@"placeref_list"] firstObject] objectForKey:@"ref"];
    NSUInteger i = up ? [self.placeHandles indexOfObject:up] : NSNotFound;
    enclosing.stringValue = i == NSNotFound ? @"" : self.placeTitles[i];
    self.fields[@"enclosing"] = enclosing;
    NSPopUpButton *type = [self popup:@"type" cls:@"PlaceType" value:j[@"place_type"] fallback:14];
    [self grid:@[
        @[Label(@"Nom :"), [self field:@"name" value:j[@"name"][@"value"] placeholder:@"Commune, hameau, pays…"]],
        @[Label(@"Type :"), type],
        @[Label(@"Englobé par :"), enclosing],
        @[Label(@"Latitude :"), [self field:@"lat" value:j[@"lat"] placeholder:@"48.1173 ou 48°7'2\"N"]],
        @[Label(@"Longitude :"), [self field:@"long" value:j[@"long"] placeholder:@"-1.6778"]],
        @[Label(@"Code :"), [self field:@"code" value:j[@"code"] placeholder:@"Code INSEE, postal…"]],
    ]];
    if (!self.isNew) {
        NSUInteger subs = 0;
        for (MGBacklink *b in [self.db backlinksToHandle:self.handle grampsClass:@"Place"]) { (void)b; subs++; }
        if (subs) [self.stack addArrangedSubview:Hint([NSString stringWithFormat:@"%lu sous-lieu%@", (unsigned long)subs, subs > 1 ? @"x" : @""])];
    }
}

- (void)buildMedia
{
    NSDictionary *j = self.json;
    NSDictionary *date = j[@"date"];
    NSString *dateText = date[@"text"];
    if (!dateText.length && [date[@"sortval"] integerValue] != 0)
        dateText = [self.session.formatter stringFromDate:[[MGDate alloc] initWithJSON:date]];
    NSTextField *path = [self field:@"path" value:j[@"path"] placeholder:@"Chemin du fichier"];
    NSButton *choose = [NSButton buttonWithTitle:@"Choisir…" target:self action:@selector(chooseMediaFile:)];
    choose.hidden = !self.editable;
    NSStackView *pathRow = [NSStackView stackViewWithViews:@[path, choose]];
    NSTextField *dateField = [self field:@"date" value:dateText placeholder:@"14 mai 1907, vers 1850…"];
    self.dateHint = Hint(@"");
    NSGridView *g = [self grid:@[
        @[Label(@"Description :"), [self field:@"desc" value:j[@"desc"] placeholder:@""]],
        @[Label(@"Fichier :"), pathRow],
        @[Label(@"Date :"), dateField],
        @[[NSGridCell emptyContentView], self.dateHint],
        @[Label(@"Type :"), [NSTextField labelWithString:[j[@"mime"] length] ? j[@"mime"] : @"—"]],
    ]];
    self.mediaGrid = g;
    [self updateDateHint];
    NSImageView *iv = [[NSImageView alloc] init];
    iv.imageScaling = NSImageScaleProportionallyDown;
    iv.imageFrameStyle = NSImageFrameGrayBezel;
    [iv.heightAnchor constraintEqualToConstant:260].active = YES;
    [iv.widthAnchor constraintEqualToConstant:360].active = YES;
    self.preview = iv;
    [self.stack addArrangedSubview:iv];
    [self updatePreview];
}

- (void)updatePreview
{
    NSString *path = Trim(((NSTextField *)self.fields[@"path"]).stringValue);
    NSURL *url = path.length ? [self.db resolvedURLForMediaPath:path] : nil;
    NSImageView *preview = self.preview;
    preview.image = nil;
    // Les images d'actes sont souvent grandes : aperçu réduit, préparé en arrière-plan.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSImage *image = nil;
        CGImageSourceRef src = url ? CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL) : NULL;
        if (src) {
            NSDictionary *opts = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id)kCGImageSourceThumbnailMaxPixelSize: @900,
                                   (id)kCGImageSourceCreateThumbnailWithTransform: @YES};
            CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
            if (thumb) {
                image = [[NSImage alloc] initWithCGImage:thumb size:NSZeroSize];
                CGImageRelease(thumb);
            }
            CFRelease(src);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (preview != self.preview) return;
            preview.image = image ?: [NSImage imageWithSystemSymbolName:@"questionmark.square.dashed" accessibilityDescription:@"Fichier introuvable"];
            preview.toolTip = image ? url.path : [NSString stringWithFormat:@"Fichier introuvable : %@", url.path ?: path];
        });
    });
}

- (void)chooseMediaFile:(id)sender
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = NO;
    NSString *path = Trim(((NSTextField *)self.fields[@"path"]).stringValue);
    if (path.length) panel.directoryURL = [[self.db resolvedURLForMediaPath:path] URLByDeletingLastPathComponent];
    [panel beginSheetModalForWindow:self.view.window completionHandler:^(NSModalResponse r) {
        if (r != NSModalResponseOK) return;
        NSString *stored = [MGWriteTransaction storedPathForFile:panel.URL mediaBase:self.db.resolvedMediaBaseURL];
        ((NSTextField *)self.fields[@"path"]).stringValue = stored;
        [self markChanged];
        [self updatePreview];
    }];
}

- (void)buildNote
{
    NSDictionary *j = self.json;
    [self grid:@[@[Label(@"Type :"), [self popup:@"type" cls:@"NoteType" value:j[@"type"] fallback:1]]]];
    self.noteTextView = [self textViewWithString:j[@"text"][@"string"] height:280];
    [self.stack addArrangedSubview:self.noteTextView.enclosingScrollView];
    if ([j[@"text"][@"tags"] count])
        [self.stack addArrangedSubview:Hint(@"Cette note a une mise en forme (Gramps) : elle sera perdue si le texte est modifié.")];
}

- (void)buildTag
{
    NSDictionary *j = self.json;
    NSColorWell *well = [[NSColorWell alloc] init];
    well.color = [MGObjectListViewController colorFromGramps:j[@"color"]] ?: NSColor.blackColor;
    well.target = self;
    well.action = @selector(controlChanged:);
    [well.widthAnchor constraintEqualToConstant:44].active = YES;
    [well.heightAnchor constraintEqualToConstant:24].active = YES;
    self.colorWell = well;
    self.fields[@"color"] = well;
    [self grid:@[
        @[Label(@"Nom :"), [self field:@"name" value:j[@"name"] placeholder:@"À vérifier, branche paternelle…"]],
        @[Label(@"Couleur :"), well],
    ]];
}

- (NSInteger)noteTypeForKind
{
    switch (self.kind) {
        case MGObjectListSources: return 12;
        case MGObjectListRepositories: return 15;
        case MGObjectListPlaces: return 14;
        case MGObjectListMedia: return 17;
        default: return 1;
    }
}

- (void)buildNotes
{
    [self.stack addArrangedSubview:Section(@"Notes")];
    NSStackView *notes = [NSStackView stackViewWithViews:@[]];
    notes.orientation = NSUserInterfaceLayoutOrientationVertical;
    notes.alignment = NSLayoutAttributeLeading;
    notes.spacing = 6;
    self.notesStack = notes;
    [self.stack addArrangedSubview:notes];
    for (NSString *nh in self.json[@"note_list"]) {
        NSDictionary *n = [self.db JSONForHandle:nh kind:MGObjectKindNote error:NULL];
        if (!n) continue;
        [self addInlineNote:nh text:n[@"text"][@"string"] type:[n[@"type"][@"value"] integerValue]];
    }
    NSButton *add = [NSButton buttonWithTitle:@"+ Ajouter une note" target:self action:@selector(addNote:)];
    add.bezelStyle = NSBezelStyleRecessed;
    add.hidden = !self.editable;
    if (!self.editable && !self.notes.count) [self.notesStack addArrangedSubview:Hint(@"Aucune note.")];
    [self.stack addArrangedSubview:add];
    [self.stack setCustomSpacing:18 afterView:add];
}

- (void)addInlineNote:(NSString *)handle text:(NSString *)text type:(NSInteger)type
{
    MGInlineNote *n = [[MGInlineNote alloc] init];
    n.handle = handle;
    n.original = text ?: @"";
    n.type = type;
    n.textView = [self textViewWithString:text height:70];
    [self.notesStack addArrangedSubview:n.textView.enclosingScrollView];
    [n.textView.enclosingScrollView.widthAnchor constraintEqualToAnchor:self.notesStack.widthAnchor].active = YES;
    [self.notes addObject:n];
}

- (void)addNote:(id)sender
{
    [self addInlineNote:nil text:@"" type:[self noteTypeForKind]];
    [self.view.window makeFirstResponder:self.notes.lastObject.textView];
}

- (void)buildUsage
{
    NSArray<MGBacklink *> *links = [self.db backlinksToHandle:self.handle grampsClass:nil];
    if (self.kind == MGObjectListPlaces)
        links = [links filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"grampsClass != 'Place'"]];
    [self.stack addArrangedSubview:Section(@"Utilisé par")];
    if (!links.count) {
        [self.stack addArrangedSubview:Hint(@"Aucun objet.")];
        return;
    }
    NSDictionary *names = @{@"Person": @"personne", @"Family": @"famille", @"Event": @"événement", @"Citation": @"citation",
                            @"Source": @"source", @"Place": @"lieu", @"Media": @"média", @"Repository": @"dépôt", @"Note": @"note"};
    NSCountedSet *counts = [NSCountedSet set];
    for (MGBacklink *b in links) [counts addObject:b.grampsClass];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *cls in @[@"Person", @"Family", @"Event", @"Citation", @"Source", @"Place", @"Media", @"Repository", @"Note"]) {
        NSUInteger c = [counts countForObject:cls];
        if (!c) continue;
        NSString *n = names[cls];
        [parts addObject:[NSString stringWithFormat:@"%lu %@%@", (unsigned long)c, n, c > 1 && ![n hasSuffix:@"s"] ? ([n isEqualToString:@"lieu"] ? @"x" : @"s") : @""]];
    }
    [self.stack addArrangedSubview:Hint([parts componentsJoinedByString:@", "])];
    // Personnes concernées (directement, ou par leurs événements et citations), pour y aller.
    NSMutableOrderedSet *people = [NSMutableOrderedSet orderedSet];
    NSMutableArray *queue = [links mutableCopy];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSUInteger i = 0; i < queue.count && i < 400 && people.count < 12; i++) {
        MGBacklink *b = queue[i];
        if ([seen containsObject:b.handle]) continue;
        [seen addObject:b.handle];
        if ([b.grampsClass isEqualToString:@"Person"]) [people addObject:b.handle];
        else if ([b.grampsClass isEqualToString:@"Event"] || [b.grampsClass isEqualToString:@"Citation"] || [b.grampsClass isEqualToString:@"Family"])
            [queue addObjectsFromArray:[self.db backlinksToHandle:b.handle grampsClass:nil]];
    }
    if (!people.count) return;
    [self.stack addArrangedSubview:Hint(@"Personnes concernées :")];
    NSStackView *list = [NSStackView stackViewWithViews:@[]];
    list.orientation = NSUserInterfaceLayoutOrientationVertical;
    list.alignment = NSLayoutAttributeLeading;
    list.spacing = 2;
    for (NSString *ph in people) {
        NSString *name = [MGTreeSession displayNameForSummary:[self.session summaryForHandle:ph]];
        NSButton *b = [NSButton buttonWithTitle:name target:self action:@selector(personClicked:)];
        b.bordered = NO;
        b.contentTintColor = NSColor.linkColor;
        b.identifier = ph;
        [list addArrangedSubview:b];
    }
    [self.stack addArrangedSubview:list];
}

- (void)personClicked:(NSButton *)sender
{
    if (self.personChosen) self.personChosen(sender.identifier);
}

#pragma mark Modifications

- (void)markChanged
{
    if (self.hasChanges) return;
    self.hasChanges = YES;
    [self updateButtons];
}

- (void)controlTextDidChange:(NSNotification *)note
{
    [self markChanged];
    if (note.object == self.fields[@"date"]) [self updateDateHint];
    if (note.object == self.fields[@"path"]) [self updatePreview];
}

- (void)textDidChange:(NSNotification *)note { [self markChanged]; }
- (void)controlChanged:(id)sender { [self markChanged]; }
- (void)comboBoxSelectionDidChange:(NSNotification *)note { [self markChanged]; }

- (void)updateDateHint
{
    NSString *text = Trim(((NSTextField *)self.fields[@"date"]).stringValue);
    [self.mediaGrid rowAtIndex:3].hidden = text.length == 0;
    if (!text.length) { self.dateHint.stringValue = @""; return; }
    NSDictionary *json = [MGDateParser dateJSONFromString:text];
    if ([json[@"modifier"] integerValue] == MGDateModifierTextOnly) {
        self.dateHint.stringValue = @"Date non reconnue : elle sera gardée comme texte.";
        self.dateHint.textColor = NSColor.systemOrangeColor;
    } else {
        self.dateHint.stringValue = [@"→ " stringByAppendingString:[[MGDate alloc] initWithJSON:json].localizedString];
        self.dateHint.textColor = NSColor.secondaryLabelColor;
    }
}

- (void)revertClicked:(id)sender
{
    self.editing = NO;
}

- (void)saveClicked:(id)sender { [self save]; }

- (NSString *)text:(NSString *)key { return Trim(((NSTextField *)self.fields[key]).stringValue); }
- (NSInteger)tagOf:(NSString *)key { return ((NSPopUpButton *)self.fields[key]).selectedTag; }

static NSString *HexColor(NSColor *color)
{
    NSColor *c = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: NSColor.blackColor;
    return [NSString stringWithFormat:@"#%02x%02x%02x", (int)lround(c.redComponent * 255), (int)lround(c.greenComponent * 255),
            (int)lround(c.blueComponent * 255)];
}

- (BOOL)save
{
    if (!self.json || !self.editable) return YES;
    if (!self.hasChanges) { self.editing = NO; return YES; }
    [self.view.window makeFirstResponder:nil];
    MGObjectKind kind = MGObjectKindForListKind(self.kind);
    NSString *name = [self text:@"name"];
    // Lieu englobant : un nom saisi doit désigner un lieu existant.
    NSString *enclosing = nil;
    if (self.kind == MGObjectListPlaces) {
        NSString *t = [self text:@"enclosing"];
        if (t.length) {
            NSUInteger i = [self.placeFolded indexOfObject:Folded(t)];
            if (i == NSNotFound) {
                [self alert:@"Lieu englobant inconnu" info:[NSString stringWithFormat:@"« %@ » n'est pas un lieu de la base. Choisissez-le dans la liste.", t]];
                return NO;
            }
            enclosing = self.placeHandles[i];
        }
    }
    NSString *label = self.isNew
        ? [@"Ajouter : " stringByAppendingString:name.length ? name : @"objet"]
        : [@"Modifier : " stringByAppendingString:[MGObjectListViewController titleOfObject:self.json kind:kind session:self.session]];
    if (label.length > 60) label = [[label substringToIndex:60] stringByAppendingString:@"…"];
    __block NSString *handle = self.handle;
    NSArray *notes = self.notes.copy;
    MGChangeSet *set = [self.session performAction:label window:self.view.window block:^BOOL(MGWriteTransaction *t, NSError **e) {
        switch (self.kind) {
            case MGObjectListSources: {
                if (!handle) handle = [t createSourceWithTitle:name author:nil repository:nil callNumber:nil error:e];
                if (!handle || ![t updateSource:handle title:name author:[self text:@"author"] pubInfo:[self text:@"pubinfo"]
                                   abbreviation:[self text:@"abbrev"] error:e]) return NO;
                NSMutableArray *refs = [NSMutableArray array];
                for (NSArray *r in self.repoRefs) if ([r[0] length]) [refs addObject:@[r[0], Trim(r[1])]];
                if (![t setRepositoryRefs:refs ofSource:handle error:e]) return NO;
                break;
            }
            case MGObjectListRepositories:
                if (!handle) handle = [t createRepositoryWithName:name error:e];
                if (!handle || ![t updateRepository:handle name:name type:[self tagOf:@"type"] error:e]) return NO;
                break;
            case MGObjectListPlaces:
                if (!handle) handle = [t createPlaceWithName:name type:[self tagOf:@"type"] enclosedBy:enclosing error:e];
                if (!handle || ![t updatePlace:handle name:name type:[self tagOf:@"type"] enclosedBy:enclosing
                                      latitude:[self text:@"lat"] longitude:[self text:@"long"] code:[self text:@"code"] error:e]) return NO;
                break;
            case MGObjectListMedia: {
                NSString *path = [self text:@"path"];
                NSString *dateText = [self text:@"date"];
                NSURL *file = path.length ? [self.db resolvedURLForMediaPath:path] : nil;
                if (![t updateMedia:handle path:path description:[self text:@"desc"]
                               date:dateText.length ? [MGDateParser dateJSONFromString:dateText] : nil fileURL:file error:e]) return NO;
                break;
            }
            case MGObjectListNotes:
                if (![t updateNote:handle text:self.noteTextView.string type:[self tagOf:@"type"] error:e]) return NO;
                break;
            case MGObjectListTags: {
                NSString *color = HexColor(self.colorWell.color);
                if (!handle) handle = [t createTagWithName:name color:color error:e];
                else if (![t updateTag:handle name:name color:color error:e]) return NO;
                if (!handle) return NO;
                break;
            }
        }
        for (MGInlineNote *n in notes) {
            NSString *text = n.textView.string;
            if (n.handle) {
                if ([text isEqualToString:n.original]) continue;
                if (Trim(text).length) {
                    if (![t updateNote:n.handle text:text type:n.type error:e]) return NO;
                } else {
                    // Note vidée : elle est retirée de l'objet et supprimée si rien d'autre ne l'utilise.
                    NSMutableDictionary *o = [t objectWithHandle:handle kind:kind];
                    NSMutableArray *list = [o[@"note_list"] mutableCopy];
                    [list removeObject:n.handle];
                    o[@"note_list"] = list;
                    if (![t commitObject:o kind:kind error:e]) return NO;
                    if ([t backlinksTo:n.handle].count == 0 && ![t removeObjectWithHandle:n.handle kind:MGObjectKindNote error:e]) return NO;
                }
            } else if (Trim(text).length) {
                if (![t addNoteWithText:text type:n.type toObject:handle kind:kind error:e]) return NO;
            }
        }
        return YES;
    }];
    if (!set) return NO;
    self.handle = handle;
    if (self.saved) self.saved(self.kind, handle);
    [self showObject:handle kind:self.kind];
    return YES;
}

- (void)alert:(NSString *)message info:(NSString *)info
{
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = message;
    a.informativeText = info;
    if (self.view.window) [a beginSheetModalForWindow:self.view.window completionHandler:nil];
    else [a runModal];
}

#pragma mark Lieu englobant (boîte combinée)

- (NSInteger)numberOfItemsInComboBox:(NSComboBox *)box { return (NSInteger)self.placeTitles.count; }
- (id)comboBox:(NSComboBox *)box objectValueForItemAtIndex:(NSInteger)index { return self.placeTitles[index]; }
- (NSUInteger)comboBox:(NSComboBox *)box indexOfItemWithStringValue:(NSString *)string { return [self.placeFolded indexOfObject:Folded(string)]; }
- (NSString *)comboBox:(NSComboBox *)box completedString:(NSString *)string
{
    NSString *p = Folded(string);
    if (!p.length) return nil;
    for (NSUInteger i = 0; i < self.placeFolded.count; i++) if ([self.placeFolded[i] hasPrefix:p]) return self.placeTitles[i];
    return nil;
}

#pragma mark Dépôts (tableau)

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv { return (NSInteger)self.repoRefs.count; }

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSMutableArray *ref = self.repoRefs[row];
    if (!self.editable) {
        NSUInteger i = [self.repoHandles indexOfObject:ref[0]];
        NSString *value = [column.identifier isEqualToString:@"repo"] ? (i == NSNotFound ? @"?" : self.repoTitles[i]) : ref[1];
        NSTextField *l = [NSTextField labelWithString:value ?: @""];
        l.selectable = YES;
        l.lineBreakMode = NSLineBreakByTruncatingTail;
        return l;
    }
    if ([column.identifier isEqualToString:@"repo"]) {
        NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        p.bordered = NO;
        p.font = [NSFont systemFontOfSize:12];
        [p addItemsWithTitles:self.repoTitles];
        NSUInteger i = [self.repoHandles indexOfObject:ref[0]];
        if (i != NSNotFound) [p selectItemAtIndex:i];
        p.tag = row;
        p.target = self;
        p.action = @selector(repoChanged:);
        p.enabled = self.editable;
        return p;
    }
    NSTextField *f = [NSTextField textFieldWithString:ref[1]];
    f.bordered = NO;
    f.drawsBackground = NO;
    f.tag = row;
    f.target = self;
    f.action = @selector(callNumberChanged:);
    f.delegate = self;
    f.editable = self.editable;
    f.placeholderString = @"Cote";
    return f;
}

- (void)repoChanged:(NSPopUpButton *)sender
{
    if (sender.tag < (NSInteger)self.repoRefs.count) self.repoRefs[sender.tag][0] = self.repoHandles[sender.indexOfSelectedItem];
    [self markChanged];
}

- (void)callNumberChanged:(NSTextField *)sender
{
    if (sender.tag < (NSInteger)self.repoRefs.count) self.repoRefs[sender.tag][1] = sender.stringValue;
    [self markChanged];
}

- (void)controlTextDidEndEditing:(NSNotification *)note
{
    NSTextField *f = note.object;
    if ([f superview] && [f isDescendantOf:self.repoTable]) [self callNumberChanged:f];
}

- (void)repoPlusMinus:(NSSegmentedControl *)sender
{
    if (sender.selectedSegment == 0) {
        [self.repoRefs addObject:[@[self.repoHandles.firstObject ?: @"", @""] mutableCopy]];
    } else {
        NSInteger row = self.repoTable.selectedRow;
        if (row < 0) row = (NSInteger)self.repoRefs.count - 1;
        if (row < 0) return;
        [self.repoRefs removeObjectAtIndex:row];
    }
    [self.repoTable reloadData];
    [self markChanged];
}

@end
