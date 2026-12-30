//
//  MGTreeViewController.m
//  McGen
//

#import "MGTreeViewController.h"

@interface MGTreeViewController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, readwrite) MGTreeView *treeView;
@end

@implementation MGTreeViewController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) _session = session;
    return self;
}

- (void)loadView
{
    MGTreeView *tree = [[MGTreeView alloc] initWithSession:self.session];
    __weak typeof(self) weakSelf = self;
    tree.personChosen = ^(NSString *handle) { if (weakSelf.personChosen) weakSelf.personChosen(handle); };
    tree.tooltipProvider = ^NSString *(NSString *handle) { return [weakSelf tooltipForHandle:handle]; };
    tree.contextMenuProvider = ^NSMenu *(NSString *handle) { return weakSelf.contextMenuProvider ? weakSelf.contextMenuProvider(handle) : nil; };
    self.treeView = tree;
    self.view = tree;
}

- (void)reloadData
{
    [self view];
    [self.treeView reloadData];
}

- (void)showPerson:(NSString *)handle animated:(BOOL)animated
{
    [self view];
    [self.treeView showPerson:handle animated:animated];
}

- (NSString *)tooltipForHandle:(NSString *)handle
{
    MGGrampsDatabase *db = self.session.database;
    MGPerson *person = [db personWithHandle:handle];
    if (!person) return @"";
    NSMutableArray *lines = [NSMutableArray arrayWithObject:[self.session.formatter displayPerson:person] ?: @""];
    for (MGEventRef *ref in @[person.birthRef ?: (id)[NSNull null], person.deathRef ?: (id)[NSNull null]]) {
        if (![ref isKindOfClass:[MGEventRef class]]) continue;
        MGEvent *e = [db eventWithHandle:ref.ref];
        if (!e) continue;
        NSMutableArray *parts = [NSMutableArray array];
        NSString *date = [self.session.formatter stringFromDate:e.date];
        NSString *place = [self.session.formatter displayPlaceOfEvent:e];
        if (date.length) [parts addObject:date];
        if (place.length) [parts addObject:place];
        if (parts.count) [lines addObject:[NSString stringWithFormat:@"%@ : %@", e.type.localizedName ?: @"", [parts componentsJoinedByString:@", "]]];
    }
    [lines addObject:person.grampsID];
    return [lines componentsJoinedByString:@"\n"];
}

@end
