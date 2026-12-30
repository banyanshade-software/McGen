//
//  make-icon.m — génère l'icône de McGen (AppIcon.appiconset) : la vue Arbre stylisée
//  (personne en vert, parents, grands-parents, rangée d'ancêtres) sur bleu nuit, dans le
//  gabarit des icônes macOS (carré arrondi de 824/1024, ombre portée).
//  Dessin vectoriel à chaque taille ; version simplifiée en dessous de 64 px.
//
//  Usage : clang -fobjc-arc -framework Cocoa tools/icon/make-icon.m -o /tmp/make-icon
//          /tmp/make-icon McGen/Resources/Assets.xcassets/AppIcon.appiconset
//

#import <Cocoa/Cocoa.h>

static NSColor *H(unsigned v) { return [NSColor colorWithSRGBRed:((v >> 16) & 255) / 255.0 green:((v >> 8) & 255) / 255.0 blue:(v & 255) / 255.0 alpha:1]; }

static void DrawIcon(CGFloat px)
{
    CGFloat k = px / 1024.0;   // tout est dessiné dans un repère de 1024
    NSAffineTransform *t = [NSAffineTransform transform];
    [t scaleBy:k];
    [t concat];
    BOOL simple = px < 64;
    NSRect tile = NSMakeRect(100, 100, 824, 824);
    NSBezierPath *squircle = [NSBezierPath bezierPathWithRoundedRect:tile xRadius:185 yRadius:185];
    if (!simple) {
        NSShadow *sh = [[NSShadow alloc] init];
        sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.32];
        sh.shadowBlurRadius = 28 * k;
        sh.shadowOffset = NSMakeSize(0, -12 * k);
        [NSGraphicsContext saveGraphicsState];
        [sh set];
        [H(0x13263f) setFill];
        [squircle fill];
        [NSGraphicsContext restoreGraphicsState];
    }
    [NSGraphicsContext saveGraphicsState];
    [squircle addClip];
    [[[NSGradient alloc] initWithStartingColor:H(0x2a4f7c) endingColor:H(0x12233a)] drawInRect:tile angle:-90];

    NSColor *blue = H(0x8fb3dc), *pink = H(0xf2aed9), *blueD = H(0x2f5f9e), *pinkD = H(0xa8357f);
    CGFloat x0 = NSMidX(tile);
    CGFloat line = simple ? 26 : 14;
    void (^box)(CGFloat, CGFloat, CGFloat, CGFloat, NSColor *, NSColor *) = ^(CGFloat cx, CGFloat cy, CGFloat w, CGFloat h, NSColor *f, NSColor *b) {
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(cx - w / 2, cy - h / 2, w, h) xRadius:h * 0.22 yRadius:h * 0.22];
        [f setFill];
        [p fill];
        if (!simple) {
            p.lineWidth = h * 0.07;
            [b setStroke];
            [p stroke];
        }
    };
    NSBezierPath *e = [NSBezierPath bezierPath];
    e.lineWidth = line;
    e.lineCapStyle = NSLineCapStyleRound;
    e.lineJoinStyle = NSLineJoinStyleRound;
    [e moveToPoint:NSMakePoint(x0, 330)]; [e lineToPoint:NSMakePoint(x0, 420)];
    [e moveToPoint:NSMakePoint(x0 - 200, 420)]; [e lineToPoint:NSMakePoint(x0 + 200, 420)];
    [e moveToPoint:NSMakePoint(x0 - 200, 420)]; [e lineToPoint:NSMakePoint(x0 - 200, 480)];
    [e moveToPoint:NSMakePoint(x0 + 200, 420)]; [e lineToPoint:NSMakePoint(x0 + 200, 480)];
    for (int s = -1; s <= 1; s += 2) {
        CGFloat px0 = x0 + s * 200;
        [e moveToPoint:NSMakePoint(px0, 590)]; [e lineToPoint:NSMakePoint(px0, 650)];
        [e moveToPoint:NSMakePoint(px0 - 100, 650)]; [e lineToPoint:NSMakePoint(px0 + 100, 650)];
        [e moveToPoint:NSMakePoint(px0 - 100, 650)]; [e lineToPoint:NSMakePoint(px0 - 100, 690)];
        [e moveToPoint:NSMakePoint(px0 + 100, 650)]; [e lineToPoint:NSMakePoint(px0 + 100, 690)];
    }
    [[H(0xc9d6e6) colorWithAlphaComponent:0.9] setStroke];
    [e stroke];
    box(x0, 260, 300, 140, H(0xc8e6a0), H(0x3d6b3a));
    box(x0 - 200, 535, 230, 110, blue, blueD);
    box(x0 + 200, 535, 230, 110, pink, pinkD);
    CGFloat gx[] = {-300, -100, 100, 300};
    for (int i = 0; i < 4; i++) box(x0 + gx[i], 735, 150, 80, i % 2 ? pink : blue, i % 2 ? pinkD : blueD);
    if (!simple) {
        for (int i = 0; i < 8; i++) {
            [(i % 2 ? pink : blue) setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x0 - 360 + i * 92, 800, 74, 36) xRadius:9 yRadius:9] fill];
        }
    }
    [NSGraphicsContext restoreGraphicsState];
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc < 2) { fprintf(stderr, "usage: make-icon <AppIcon.appiconset>\n"); return 1; }
        NSString *dir = @(argv[1]);
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        NSMutableArray *images = [NSMutableArray array];
        for (NSNumber *size in @[@16, @32, @128, @256, @512]) {
            for (int scale = 1; scale <= 2; scale++) {
                CGFloat px = size.doubleValue * scale;
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)px pixelsHigh:(NSInteger)px
                                                                             bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                            colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                [NSGraphicsContext saveGraphicsState];
                [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
                DrawIcon(px);
                [NSGraphicsContext restoreGraphicsState];
                NSString *name = [NSString stringWithFormat:@"icon_%@x%@%@.png", size, size, scale == 2 ? @"@2x" : @""];
                [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES];
                [images addObject:@{@"idiom": @"mac", @"size": [NSString stringWithFormat:@"%@x%@", size, size],
                                    @"scale": [NSString stringWithFormat:@"%dx", scale], @"filename": name}];
            }
        }
        NSDictionary *contents = @{@"images": images, @"info": @{@"author": @"xcode", @"version": @1}};
        NSData *json = [NSJSONSerialization dataWithJSONObject:contents options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:NULL];
        [json writeToFile:[dir stringByAppendingPathComponent:@"Contents.json"] atomically:YES];
        NSString *catalog = [dir stringByDeletingLastPathComponent];
        NSData *root = [NSJSONSerialization dataWithJSONObject:@{@"info": @{@"author": @"xcode", @"version": @1}} options:NSJSONWritingPrettyPrinted error:NULL];
        [root writeToFile:[catalog stringByAppendingPathComponent:@"Contents.json"] atomically:YES];
    }
    return 0;
}
