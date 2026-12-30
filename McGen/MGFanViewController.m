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
    self.view = fan;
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
