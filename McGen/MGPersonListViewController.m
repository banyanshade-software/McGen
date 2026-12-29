//
//  MGPersonListViewController.m
//  McGen
//

#import "MGPersonListViewController.h"

@interface MGPersonListViewController () <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) NSTableView *tableView;
@property (nonatomic) BOOL revealing;
@end

@implementation MGPersonListViewController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) _session = session;
    return self;
}

- (void)loadView
{
    NSTableView *table = [[NSTableView alloc] init];
    table.dataSource = self;
    table.delegate = self;
    table.usesAlternatingRowBackgroundColors = YES;
    table.allowsMultipleSelection = NO;
    table.style = NSTableViewStyleFullWidth;
    table.autosaveName = @"MGPersonList";
    table.autosaveTableColumns = YES;
    NSArray *columns = @[@[@"name", @"Nom", @200], @[@"life", @"Dates", @90], @[@"id", @"N°", @60]];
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
    self.view = scroll;
}

- (void)revealPerson:(NSString *)handle
{
    NSUInteger row = [self.session.sortedSummaries indexOfObjectPassingTest:^BOOL(MGPersonSummary *s, NSUInteger i, BOOL *stop) {
        return [s.handle isEqualToString:handle];
    }];
    self.revealing = YES;
    if (row == NSNotFound) {
        [self.tableView deselectAll:nil];
    } else {
        [self.tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
        [self.tableView scrollRowToVisible:(NSInteger)row];
    }
    self.revealing = NO;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return (NSInteger)self.session.sortedSummaries.count;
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
    MGPersonSummary *s = self.session.sortedSummaries[row];
    NSString *ident = column.identifier;
    if ([ident isEqualToString:@"name"]) cell.textField.stringValue = [MGTreeSession sortNameForSummary:s];
    else if ([ident isEqualToString:@"life"]) cell.textField.stringValue = [MGTreeSession lifeSpanForSummary:s];
    else cell.textField.stringValue = s.grampsID;
    cell.textField.textColor = [ident isEqualToString:@"name"] ? [NSColor labelColor] : [NSColor secondaryLabelColor];
    return cell;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
    if (self.revealing) return;
    NSInteger row = self.tableView.selectedRow;
    if (row < 0) return;
    if (self.personChosen) self.personChosen(self.session.sortedSummaries[row].handle);
}

@end
