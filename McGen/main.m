//
//  main.m
//  McGen
//

#import <Cocoa/Cocoa.h>
#import "MGAppDelegate.h"

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        MGAppDelegate *delegate = [[MGAppDelegate alloc] init];
        app.delegate = delegate;
        // Pas de NSApplicationMain : il chargerait un nib principal, or les menus sont construits
        // en code (MGAppDelegate). Sans NSMainNibFile, AppKit chargeait le seul nib présent
        // (la fenêtre À propos) avec NSApp pour propriétaire, et plantait.
        [app run];
        return 0;
    }
}
