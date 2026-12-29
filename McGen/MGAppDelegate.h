//
//  MGAppDelegate.h
//  McGen
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGAppDelegate : NSObject <NSApplicationDelegate>

- (IBAction)showAboutWindow:(nullable id)sender;
/// Fenêtre de choix des bases (répertoire des bases de Gramps).
- (IBAction)showBaseChooser:(nullable id)sender;
/// Ouvre un dossier de base quelconque (panneau standard).
- (IBAction)openDatabase:(nullable id)sender;

/// « Version 0.1 (Build 1) »
+ (NSString *)versionStringWithInfo:(NSDictionary *)info;

@end

NS_ASSUME_NONNULL_END
