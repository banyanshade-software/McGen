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
        return NSApplicationMain(argc, argv);
    }
}
