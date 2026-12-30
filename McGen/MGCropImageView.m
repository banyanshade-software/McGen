//
//  MGCropImageView.m
//  McGen
//

#import "MGCropImageView.h"

@implementation MGCropImageView {
    NSPoint _dragStart;
    BOOL _dragging;
    BOOL _dropTarget;
}

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _region = CGRectNull;
        _placeholder = @"Déposez ici l'image de l'acte";
        [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
        self.toolTip = @"Faites glisser pour ne garder qu'une zone de l'image ; double-cliquez pour revenir à l'image entière.";
    }
    return self;
}

- (BOOL)isFlipped { return YES; }

- (BOOL)loadFileURL:(NSURL *)url
{
    NSImage *image = [[NSImage alloc] initWithContentsOfURL:url];
    if (!image || image.size.width <= 0) return NO;
    self.fileURL = url;
    self.image = image;
    self.region = CGRectNull;
    return YES;
}

- (void)setImage:(NSImage *)image
{
    _image = image;
    [self setNeedsDisplay:YES];
}

- (void)setRegion:(CGRect)region
{
    _region = region;
    [self setNeedsDisplay:YES];
}

/// Cadre de l'image dans la vue (ajustée, centrée).
- (NSRect)imageRect
{
    NSSize s = self.image.size;
    NSRect b = NSInsetRect(self.bounds, 4, 4);
    if (s.width <= 0 || s.height <= 0) return NSZeroRect;
    CGFloat k = MIN(b.size.width / s.width, b.size.height / s.height);
    NSSize d = NSMakeSize(s.width * k, s.height * k);
    return NSMakeRect(NSMidX(b) - d.width / 2, NSMidY(b) - d.height / 2, d.width, d.height);
}

- (NSRect)viewRectForRegion:(CGRect)r
{
    NSRect ir = [self imageRect];
    return NSMakeRect(ir.origin.x + r.origin.x * ir.size.width, ir.origin.y + r.origin.y * ir.size.height,
                      r.size.width * ir.size.width, r.size.height * ir.size.height);
}

- (NSPoint)normalizedPoint:(NSPoint)p
{
    NSRect ir = [self imageRect];
    if (ir.size.width <= 0) return NSZeroPoint;
    return NSMakePoint(MIN(1, MAX(0, (p.x - ir.origin.x) / ir.size.width)), MIN(1, MAX(0, (p.y - ir.origin.y) / ir.size.height)));
}

- (void)drawRect:(NSRect)dirtyRect
{
    NSBezierPath *frame = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:6 yRadius:6];
    [[NSColor controlBackgroundColor] setFill];
    [frame fill];
    if (!self.image) {
        CGFloat dash[2] = {5, 4};
        [frame setLineDash:dash count:2 phase:0];
        [(_dropTarget ? [NSColor controlAccentColor] : [NSColor tertiaryLabelColor]) setStroke];
        [frame stroke];
        NSDictionary *attrs = @{NSFontAttributeName: [NSFont systemFontOfSize:12], NSForegroundColorAttributeName: [NSColor secondaryLabelColor]};
        NSSize ts = [self.placeholder sizeWithAttributes:attrs];
        [self.placeholder drawAtPoint:NSMakePoint(NSMidX(self.bounds) - ts.width / 2, NSMidY(self.bounds) - ts.height / 2) withAttributes:attrs];
        return;
    }
    NSRect ir = [self imageRect];
    [self.image drawInRect:ir fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    if (!CGRectIsNull(self.region)) {
        NSRect keep = [self viewRectForRegion:self.region];
        NSBezierPath *shade = [NSBezierPath bezierPathWithRect:ir];
        [shade appendBezierPathWithRect:keep];
        shade.windingRule = NSWindingRuleEvenOdd;
        [[NSColor colorWithWhite:0 alpha:0.45] setFill];
        [shade fill];
        NSBezierPath *border = [NSBezierPath bezierPathWithRect:keep];
        border.lineWidth = 1.5;
        [[NSColor controlAccentColor] setStroke];
        [border stroke];
    }
    if (_dropTarget) {
        frame.lineWidth = 2;
        [[NSColor controlAccentColor] setStroke];
        [frame stroke];
    }
}

#pragma mark Recadrage

- (void)mouseDown:(NSEvent *)event
{
    if (!self.image) return;
    if (event.clickCount == 2) {
        self.region = CGRectNull;
        if (self.changed) self.changed();
        return;
    }
    _dragStart = [self normalizedPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    _dragging = YES;
}

- (void)mouseDragged:(NSEvent *)event
{
    if (!_dragging) return;
    NSPoint p = [self normalizedPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    self.region = CGRectStandardize(CGRectMake(_dragStart.x, _dragStart.y, p.x - _dragStart.x, p.y - _dragStart.y));
}

- (void)mouseUp:(NSEvent *)event
{
    if (!_dragging) return;
    _dragging = NO;
    // Un simple clic ne recadre pas.
    if (!CGRectIsNull(self.region) && (self.region.size.width < 0.02 || self.region.size.height < 0.02)) self.region = CGRectNull;
    if (self.changed) self.changed();
}

#pragma mark Glisser-déposer

- (NSURL *)fileURLFromDrag:(id<NSDraggingInfo>)info
{
    NSArray *urls = [info.draggingPasteboard readObjectsForClasses:@[[NSURL class]] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    return urls.firstObject;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
    if (![self fileURLFromDrag:info]) return NSDragOperationNone;
    _dropTarget = YES;
    [self setNeedsDisplay:YES];
    return NSDragOperationCopy;
}

- (void)draggingExited:(id<NSDraggingInfo>)info
{
    _dropTarget = NO;
    [self setNeedsDisplay:YES];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
    _dropTarget = NO;
    NSURL *url = [self fileURLFromDrag:info];
    if (!url || ![self loadFileURL:url]) {
        NSBeep();
        [self setNeedsDisplay:YES];
        return NO;
    }
    if (self.changed) self.changed();
    return YES;
}

@end
