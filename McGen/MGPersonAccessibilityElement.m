//
//  MGPersonAccessibilityElement.m
//  McGen
//

#import "MGPersonAccessibilityElement.h"

@interface MGPersonAccessibilityElement ()
@property (nonatomic, readwrite) NSString *handle;
@property (nonatomic, copy) void (^press)(NSString *handle);
@end

@implementation MGPersonAccessibilityElement

+ (instancetype)elementWithHandle:(NSString *)handle label:(NSString *)label frameInView:(NSRect)frame
                           parent:(NSView *)parent press:(void (^)(NSString *))press
{
    MGPersonAccessibilityElement *e = [[self alloc] init];
    e.handle = handle;
    e.press = press;
    e.accessibilityRole = NSAccessibilityButtonRole;
    e.accessibilityLabel = label;
    e.accessibilityParent = parent;
    e.accessibilityFrameInParentSpace = frame;
    return e;
}

- (BOOL)accessibilityPerformPress
{
    if (self.press) self.press(self.handle);
    return YES;
}

@end
