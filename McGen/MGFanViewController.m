//
//  MGFanViewController.m
//  McGen
//

#import "MGFanViewController.h"

@interface MGFanViewController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, readwrite) MGFanView *fanView;
@end

@implementation MGFanViewController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) _session = session;
    return self;
}

- (void)loadView
{
    MGFanView *fan = [[MGFanView alloc] initWithSession:self.session];
    __weak typeof(self) weakSelf = self;
    fan.personChosen = ^(NSString *handle) { if (weakSelf.personChosen) weakSelf.personChosen(handle); };
    fan.tooltipProvider = ^NSString *(NSString *handle) { return weakSelf.tooltipProvider ? weakSelf.tooltipProvider(handle) : nil; };
    self.fanView = fan;
    NSView *root = [[NSView alloc] init];
    fan.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:fan];
    NSSegmentedControl *mode = [NSSegmentedControl segmentedControlWithLabels:@[@"Ancêtres", @"Descendants"]
                                                                 trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                       target:self action:@selector(modeChanged:)];
    mode.controlSize = NSControlSizeSmall;
    mode.font = [NSFont systemFontOfSize:11];
    mode.translatesAutoresizingMaskIntoConstraints = NO;
    BOOL descendants = [[NSUserDefaults standardUserDefaults] boolForKey:@"MGFanShowsDescendants"];
    mode.selectedSegment = descendants ? 1 : 0;
    fan.showsDescendants = descendants;
    [root addSubview:mode];
    [NSLayoutConstraint activateConstraints:@[
        [fan.topAnchor constraintEqualToAnchor:root.topAnchor],
        [fan.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [fan.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [fan.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [mode.topAnchor constraintEqualToAnchor:root.topAnchor constant:8],
        [mode.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:10],
    ]];
    self.view = root;
}

- (void)modeChanged:(NSSegmentedControl *)sender
{
    self.fanView.showsDescendants = sender.selectedSegment == 1;
    [[NSUserDefaults standardUserDefaults] setBool:self.fanView.showsDescendants forKey:@"MGFanShowsDescendants"];
}

- (void)reloadData
{
    [self view];
    [self.fanView reloadData];
}

- (void)showPerson:(NSString *)handle animated:(BOOL)animated
{
    [self view];
    [self.fanView showPerson:handle animated:animated];
}

@end
