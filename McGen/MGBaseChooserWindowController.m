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
    NSArray *columns = @[@[MGColName, @"Arbre", @260], @[MGColModified, @"Dernière modification", @160], @[MGColState, @"État", @180]];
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
    NSStackView *buttons = [NSStackView stackViewWithViews:@[other, [NSView new], cancel, self.openButton]];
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
    if (tree) self.pathLabel.stringValue = tree.directoryURL.path;
}

#pragma mark - Actions

- (void)openSelected:(id)sender
{
    MGTreeInfo *tree = [self selectedTree];
    if (!tree.isSupportedBackend) return;
    [self.delegate baseChooser:self didChooseTreeAtURL:tree.directoryURL];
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
        text.stringValue = tree.isCloud ? [tree.name stringByAppendingString:@"  ☁︎"] : tree.name;
    } else if ([column.identifier isEqualToString:MGColModified]) {
        text.stringValue = tree.lastModified
            ? [NSDateFormatter localizedStringFromDate:tree.lastModified dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]
            : @"—";
    } else {
        if (!tree.isSupportedBackend) {
            text.stringValue = [NSString stringWithFormat:@"Moteur « %@ » non pris en charge", tree.backend];
            text.textColor = [NSColor secondaryLabelColor];
        } else if (tree.lockOwner) {
            text.stringValue = [NSString stringWithFormat:@"Verrouillée par %@", tree.lockOwner];
            text.textColor = [NSColor systemOrangeColor];
        } else {
            text.stringValue = @"Disponible";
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
