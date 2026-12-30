//
//  MGBaseChooserWindowController.m
//  McGen
//

#import "MGBaseChooserWindowController.h"
#import "MGTreeInfo.h"
#import "MGGrampsLock.h"

static NSUserInterfaceItemIdentifier const MGColName = @"name";
static NSUserInterfaceItemIdentifier const MGColModified = @"modified";
static NSUserInterfaceItemIdentifier const MGColState = @"state";

@interface MGBaseChooserWindowController () <NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate>
@property (nonatomic, strong) NSTableView *tableView;
@property (nonatomic, strong) NSButton *openButton;
@property (nonatomic, strong) NSButton *duplicateButton;
@property (nonatomic, strong) NSButton *renameButton;
@property (nonatomic, strong) NSTextField *pathLabel;
@property (nonatomic, copy) NSArray<MGTreeInfo *> *trees;
@end

@implementation MGBaseChooserWindowController

- (instancetype)initWithDatabasesDirectory:(NSURL *)databasesDirectoryURL
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 640, 380)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered defer:NO];
    window.title = @"Bases Gramps";
    window.minSize = NSMakeSize(480, 260);
    [window center];
    window.frameAutosaveName = @"MGBaseChooser";   // restaure la position mémorisée s'il y en a une
    self = [super initWithWindow:window];
    if (self) {
        _databasesDirectoryURL = databasesDirectoryURL;
        window.delegate = self;
        [self buildContent];
        [self reload];
    }
    return self;
}

- (void)buildContent
{
    NSTableView *table = [[NSTableView alloc] init];
    table.dataSource = self;
    table.delegate = self;
    table.allowsMultipleSelection = NO;
    table.usesAlternatingRowBackgroundColors = YES;
    table.doubleAction = @selector(openSelected:);
    table.target = self;
    table.style = NSTableViewStyleFullWidth;
    NSArray *columns = @[@[MGColName, @"Arbre", @230], @[MGColModified, @"Dernière modification", @160], @[MGColState, @"État", @230]];
    for (NSArray *c in columns) {
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:c[0]];
        col.title = c[1];
        col.width = [c[2] doubleValue];
        [table addTableColumn:col];
    }
    self.tableView = table;

    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.documentView = table;
    scroll.hasVerticalScroller = YES;
    scroll.borderType = NSBezelBorder;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;

    self.pathLabel = [NSTextField labelWithString:@""];
    self.pathLabel.textColor = [NSColor secondaryLabelColor];
    self.pathLabel.font = [NSFont systemFontOfSize:[NSFont smallSystemFontSize]];
    self.pathLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    self.pathLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.pathLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSButton *other = [NSButton buttonWithTitle:@"Ouvrir un autre dossier…" target:self action:@selector(otherFolder:)];
    NSButton *cancel = [NSButton buttonWithTitle:@"Annuler" target:self action:@selector(cancel:)];
    cancel.keyEquivalent = @"\e";
    self.openButton = [NSButton buttonWithTitle:@"Ouvrir" target:self action:@selector(openSelected:)];
    self.openButton.keyEquivalent = @"\r";
    self.duplicateButton = [NSButton buttonWithTitle:@"Copier…" target:self action:@selector(copySelected:)];
    self.duplicateButton.toolTip = @"Faire une copie de la base sélectionnée (par exemple pour faire des essais)";
    NSButton *create = [NSButton buttonWithTitle:@"Nouvelle…" target:self action:@selector(createTree:)];
    create.toolTip = @"Créer une base vide, qui s'ouvre aussi dans Gramps";
    self.renameButton = [NSButton buttonWithTitle:@"Renommer…" target:self action:@selector(renameSelected:)];
    NSStackView *buttons = [NSStackView stackViewWithViews:@[create, self.duplicateButton, self.renameButton, other, [NSView new], cancel, self.openButton]];
    [buttons setHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    buttons.translatesAutoresizingMaskIntoConstraints = NO;

    NSView *content = self.window.contentView;
    [content addSubview:scroll];
    [content addSubview:self.pathLabel];
    [content addSubview:buttons];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:content.topAnchor constant:16],
        [scroll.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [scroll.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [self.pathLabel.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:6],
        [self.pathLabel.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor],
        [self.pathLabel.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor],
        [buttons.topAnchor constraintEqualToAnchor:self.pathLabel.bottomAnchor constant:12],
        [buttons.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor],
        [buttons.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor],
        [buttons.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-16],
    ]];
}

- (void)reload
{
    NSURL *selected = [self selectedTree].directoryURL;
    self.trees = [MGTreeInfo treesInDirectory:self.databasesDirectoryURL];
    [self.tableView reloadData];
    NSUInteger row = [self.trees indexOfObjectPassingTest:^BOOL(MGTreeInfo *t, NSUInteger i, BOOL *stop) {
        return [t.directoryURL isEqual:selected];
    }];
    if (row == NSNotFound && self.trees.count) row = 0;
    if (row != NSNotFound) [self.tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [self updateButtons];
    if (!self.trees.count) {
        self.pathLabel.stringValue = [NSString stringWithFormat:@"Aucune base dans %@", self.databasesDirectoryURL.path];
    }
}

- (void)windowDidBecomeKey:(NSNotification *)notification
{
    [self reload];   // verrous et dates à jour
}

- (MGTreeInfo *)selectedTree
{
    NSInteger row = self.tableView.selectedRow;
    return (row >= 0 && row < (NSInteger)self.trees.count) ? self.trees[row] : nil;
}

- (void)updateButtons
{
    MGTreeInfo *tree = [self selectedTree];
    self.openButton.enabled = tree.isSupportedBackend;
    self.duplicateButton.enabled = tree.isSupportedBackend && tree.lastModified != nil;
    self.renameButton.enabled = tree != nil && !tree.lockOwner;
    self.renameButton.toolTip = tree.lockOwner ? @"Base ouverte : renommez-la depuis Réglages › Base ouverte, ou fermez-la d'abord" : nil;
    if (tree) self.pathLabel.stringValue = tree.directoryURL.path;
}

#pragma mark - Actions

- (void)openSelected:(id)sender
{
    MGTreeInfo *tree = [self selectedTree];
    if (!tree.isSupportedBackend) return;
    [self.delegate baseChooser:self didChooseTreeAtURL:tree.directoryURL];
}

- (void)copySelected:(id)sender
{
    MGTreeInfo *tree = [self selectedTree];
    if (!tree.isSupportedBackend) return;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = [NSString stringWithFormat:@"Copier la base « %@ »", tree.name];
    alert.informativeText = tree.lockOwner
        ? [NSString stringWithFormat:@"La base est verrouillée par %@. La copie est cohérente même si la base est ouverte, mais ne contient pas les modifications en cours d'enregistrement ailleurs.", tree.lockOwner]
        : @"La copie apparaîtra dans la liste des bases, pour McGen comme pour Gramps.";
    NSTextField *nameField = [NSTextField textFieldWithString:[MGTreeInfo suggestedCopyNameFor:tree.name existingNames:[self.trees valueForKey:@"name"]]];
    nameField.frame = NSMakeRect(0, 0, 300, 24);
    alert.accessoryView = nameField;
    [alert addButtonWithTitle:@"Copier"];
    [alert addButtonWithTitle:@"Annuler"];
    alert.window.initialFirstResponder = nameField;
    __weak typeof(self) weakSelf = self;
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response != NSAlertFirstButtonReturn) return;
        NSString *name = [nameField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (!name.length) name = [MGTreeInfo suggestedCopyNameFor:tree.name existingNames:[weakSelf.trees valueForKey:@"name"]];
        NSError *error = nil;
        NSURL *copy = [MGTreeInfo copyTreeAtURL:tree.directoryURL name:name error:&error];
        if (!copy) {
            [[NSAlert alertWithError:error] beginSheetModalForWindow:weakSelf.window completionHandler:nil];
            return;
        }
        [weakSelf reload];
        NSUInteger row = [weakSelf.trees indexOfObjectPassingTest:^BOOL(MGTreeInfo *t, NSUInteger i, BOOL *stop) { return [t.directoryURL.path isEqualToString:copy.path]; }];
        if (row != NSNotFound) {
            [weakSelf.tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
            [weakSelf.tableView scrollRowToVisible:(NSInteger)row];
        }
    }];
}

- (void)selectTreeAtURL:(NSURL *)url
{
    NSUInteger row = [self.trees indexOfObjectPassingTest:^BOOL(MGTreeInfo *t, NSUInteger i, BOOL *stop) {
        return [t.directoryURL.path.stringByStandardizingPath isEqualToString:url.path.stringByStandardizingPath];
    }];
    if (row == NSNotFound) return;
    [self.tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [self.tableView scrollRowToVisible:(NSInteger)row];
}

/// Demande un nom (feuille) ; `completion` reçoit le nom saisi, non vide.
- (void)askName:(NSString *)message info:(NSString *)info initial:(NSString *)initial button:(NSString *)button
     completion:(void (^)(NSString *name))completion
{
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = message;
    alert.informativeText = info;
    NSTextField *field = [NSTextField textFieldWithString:initial];
    field.frame = NSMakeRect(0, 0, 300, 24);
    alert.accessoryView = field;
    [alert addButtonWithTitle:button];
    [alert addButtonWithTitle:@"Annuler"];
    alert.window.initialFirstResponder = field;
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        NSString *name = [field.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (response == NSAlertFirstButtonReturn && name.length) completion(name);
    }];
}

- (void)createTree:(id)sender
{
    __weak typeof(self) weakSelf = self;
    [self askName:@"Nouvelle base" info:[NSString stringWithFormat:@"La base sera créée dans %@ et pourra aussi être ouverte par Gramps.",
                                         [self.databasesDirectoryURL.path stringByAbbreviatingWithTildeInPath]]
          initial:[MGTreeInfo suggestedNewNameWithExistingNames:[self.trees valueForKey:@"name"]] button:@"Créer"
       completion:^(NSString *name) {
        NSError *error = nil;
        NSURL *url = [MGTreeInfo createTreeNamed:name inDirectory:weakSelf.databasesDirectoryURL error:&error];
        if (!url) {
            [[NSAlert alertWithError:error] beginSheetModalForWindow:weakSelf.window completionHandler:nil];
            return;
        }
        [weakSelf reload];
        [weakSelf selectTreeAtURL:url];
    }];
}

- (void)renameSelected:(id)sender
{
    MGTreeInfo *tree = [self selectedTree];
    if (!tree) return;
    __weak typeof(self) weakSelf = self;
    [self askName:[NSString stringWithFormat:@"Renommer la base « %@ »", tree.name] info:@"Le nouveau nom apparaîtra aussi dans Gramps."
          initial:tree.name button:@"Renommer" completion:^(NSString *name) {
        NSError *error = nil;
        if (![MGTreeInfo renameTreeAtURL:tree.directoryURL to:name error:&error]) {
            [[NSAlert alertWithError:error] beginSheetModalForWindow:weakSelf.window completionHandler:nil];
            return;
        }
        [weakSelf reload];
        [weakSelf selectTreeAtURL:tree.directoryURL];
    }];
}

- (void)otherFolder:(id)sender
{
    [self.delegate baseChooserWantsOtherFolder:self];
}

- (void)cancel:(id)sender
{
    [self close];
}

#pragma mark - Table

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return (NSInteger)self.trees.count;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSTableCellView *cell = [tableView makeViewWithIdentifier:column.identifier owner:self];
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
    MGTreeInfo *tree = self.trees[row];
    NSTextField *text = cell.textField;
    text.textColor = [NSColor labelColor];
    if ([column.identifier isEqualToString:MGColName]) {
        NSMutableString *label = [NSMutableString string];
        if (tree.lockOwner) [label appendString:@"🔒 "];
        [label appendString:tree.name];
        if (tree.isCloud) [label appendString:@"  ☁︎"];
        text.stringValue = label;
    } else if ([column.identifier isEqualToString:MGColModified]) {
        text.stringValue = tree.lastModified
            ? [NSDateFormatter localizedStringFromDate:tree.lastModified dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]
            : @"—";
    } else {
        if (!tree.isSupportedBackend) {
            text.stringValue = [NSString stringWithFormat:@"Moteur « %@ » non pris en charge", tree.backend];
            text.textColor = [NSColor secondaryLabelColor];
        } else if (tree.lockOwner) {
            BOOL here = [MGGrampsLock isLockOwnerOnCurrentMachine:tree.lockOwner];
            text.stringValue = here ? @"Verrouillée, sur ce Mac" : [NSString stringWithFormat:@"Verrouillée par %@", tree.lockOwner];
            text.toolTip = [NSString stringWithFormat:@"Verrou : %@", tree.lockOwner];
            text.textColor = [NSColor systemOrangeColor];
        } else if (tree.hasCloudConflict) {
            text.stringValue = @"Conflit iCloud à résoudre";
            text.toolTip = @"Deux Mac ont enregistré la base en même temps ; McGen propose de garder la version actuelle à l'ouverture.";
            text.textColor = [NSColor systemOrangeColor];
        } else {
            text.stringValue = @"Disponible";
            text.toolTip = nil;
            text.textColor = [NSColor secondaryLabelColor];
        }
    }
    return cell;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    [self updateButtons];
}

@end
