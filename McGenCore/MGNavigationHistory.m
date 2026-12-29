//
//  MGNavigationHistory.m
//  McGenCore
//

#import "MGNavigationHistory.h"

@interface MGNavigationHistory ()
@property (nonatomic, readwrite, nullable) NSString *current;
@end

@implementation MGNavigationHistory {
    NSMutableArray<NSString *> *_back;
    NSMutableArray<NSString *> *_forward;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _back = [NSMutableArray array];
        _forward = [NSMutableArray array];
    }
    return self;
}

+ (NSSet<NSString *> *)keyPathsForValuesAffectingCanGoBack { return [NSSet setWithObject:@"current"]; }
+ (NSSet<NSString *> *)keyPathsForValuesAffectingCanGoForward { return [NSSet setWithObject:@"current"]; }

- (BOOL)canGoBack { return _back.count > 0; }
- (BOOL)canGoForward { return _forward.count > 0; }
- (NSArray<NSString *> *)backItems { return [_back copy]; }
- (NSArray<NSString *> *)forwardItems { return [[_forward reverseObjectEnumerator] allObjects]; }

- (void)goTo:(NSString *)handle
{
    if (!handle.length || [handle isEqualToString:self.current]) return;
    if (self.current) [_back addObject:self.current];
    [_forward removeAllObjects];
    self.current = handle;
}

- (NSString *)goBack
{
    if (!_back.count) return nil;
    NSString *target = _back.lastObject;
    [_back removeLastObject];
    if (self.current) [_forward addObject:self.current];
    self.current = target;
    return target;
}

- (NSString *)goForward
{
    if (!_forward.count) return nil;
    NSString *target = _forward.lastObject;
    [_forward removeLastObject];
    if (self.current) [_back addObject:self.current];
    self.current = target;
    return target;
}

- (void)resetTo:(NSString *)handle
{
    self.current = handle;
}

@end
