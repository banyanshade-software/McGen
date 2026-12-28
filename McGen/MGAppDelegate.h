//
//  MGAppDelegate.h
//  McGen
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGAppDelegate : NSObject <NSApplicationDelegate>

- (IBAction)showAboutWindow:(nullable id)sender;
- (IBAction)openDatabase:(nullable id)sender;

/// « Version 0.1 (Build 1) »
+ (NSString *)versionStringWithInfo:(NSDictionary *)info;

@end

NS_ASSUME_NONNULL_END
