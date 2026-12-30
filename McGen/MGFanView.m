//
//  MGFanView.m
//  McGen
//

#import "MGFanView.h"
#import "MGPersonAccessibilityElement.h"
#import "MGPersonColors.h"
#import <QuartzCore/QuartzCore.h>

@interface MGFanView ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) MGFanLayout *layoutEngine;
@property (nonatomic, readwrite, nullable) NSString *rootHandle;
@property (nonatomic, readwrite, nullable) MGFanLayoutResult *currentLayout;
@property (nonatomic, weak, nullable) MGFanSector *hovered;
@property (nonatomic) NSSize laidOutSize;
@end

@implementation MGFanView

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithFrame:NSMakeRect(0, 0, 400, 400)];
    if (self) {
        _session = session;
        _layoutEngine = [[MGFanLayout alloc] initWithGraph:session.familyGraph metrics:[MGFanMetrics defaultMetrics]];
        self.wantsLayer = YES;
        self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                           options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
                                                                   NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
                                                             owner:self userInfo:nil]];
    }
    return self;
}

- (BOOL)isFlipped { return YES; }   // y vers le bas, comme MGFanLayout
- (BOOL)isDark { return [MGPersonColors isDarkAppearance:self.effectiveAppearance]; }
- (CGFloat)radius { return MAX(20, MIN(self.bounds.size.width, self.bounds.size.height) / 2 - 10); }
- (NSPoint)center { return NSMakePoint(NSMidX(self.bounds), NSMidY(self.bounds)); }

#pragma mark Disposition

- (void)showPerson:(NSString *)handle animated:(BOOL)animated
{
    NSString *previous = self.rootHandle;
    MGFanLayoutResult *old = self.currentLayout;
    self.rootHandle = handle;
    BOOL changed = ![handle isEqualToString:previous ?: @""];
    if (animated && changed && old && self.window && ![NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceMotion) {
        [self animateTransitionFrom:old toHandle:handle];
    }
    [self relayout];
}

- (void)setShowsDescendants:(BOOL)showsDescendants
{
    if (_showsDescendants == showsDescendants) return;
    _showsDescendants = showsDescendants;
    if (self.window && ![NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceMotion && self.currentLayout)
        [self animateTransitionFrom:self.currentLayout toHandle:self.rootHandle];
    [self relayout];
}

- (void)reloadData
{
    self.layoutEngine = [[MGFanLayout alloc] initWithGraph:self.session.familyGraph metrics:self.layoutEngine.metrics];
    [self relayout];
}

- (void)relayout
{
    self.laidOutSize = self.bounds.size;
    if (!self.rootHandle) self.currentLayout = nil;
    else if (self.showsDescendants) self.currentLayout = [self.layoutEngine descendantLayoutForRoot:self.rootHandle fittingRadius:self.radius];
    else self.currentLayout = [self.layoutEngine layoutForRoot:self.rootHandle fittingRadius:self.radius];
    self.hovered = nil;
    self.needsDisplay = YES;
}

- (void)setFrameSize:(NSSize)newSize
{
    [super setFrameSize:newSize];
    if (self.rootHandle && (fabs(newSize.width - self.laidOutSize.width) > 2 || fabs(newSize.height - self.laidOutSize.height) > 2)) [self relayout];
}

- (void)viewDidChangeEffectiveAppearance
{
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}

/// Fondu enchaîné entre l'ancienne et la nouvelle roue.
- (void)animateTransitionFrom:(MGFanLayoutResult *)old toHandle:(NSString *)handle
{
    CATransition *fade = [CATransition animation];
    fade.type = kCATransitionFade;
    fade.duration = 0.35;
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.layer addAnimation:fade forKey:@"fade"];
}

#pragma mark Dessin

- (NSBezierPath *)wedgeFrom:(CGFloat)a0 to:(CGFloat)a1 inner:(CGFloat)r0 outer:(CGFloat)r1
{
    // Angles de MGFanLayout (depuis le haut, sens horaire) → angles de NSBezierPath en vue retournée.
    NSPoint c = self.center;
    CGFloat d0 = (a0 - M_PI_2) * 180 / M_PI, d1 = (a1 - M_PI_2) * 180 / M_PI;
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p appendBezierPathWithArcWithCenter:c radius:r1 startAngle:d0 endAngle:d1 clockwise:NO];
    [p appendBezierPathWithArcWithCenter:c radius:r0 startAngle:d1 endAngle:d0 clockwise:YES];
    [p closePath];
    return p;
}

- (void)drawRect:(NSRect)dirtyRect
{
    [[NSColor textBackgroundColor] setFill];
    NSRectFill(dirtyRect);
    MGFanLayoutResult *r = self.currentLayout;
    if (!r) return;
    BOOL dark = self.isDark;
    NSPoint c = self.center;
    NSString *home = self.session.database.defaultPersonHandle ?: @"";

    // Anneaux vides (ancêtres inconnus).
    for (NSInteger g = 1; g <= r.generations; g++) {
        NSBezierPath *ring = [self wedgeFrom:-M_PI to:M_PI inner:[r innerRadiusOfGeneration:g] outer:[r outerRadiusOfGeneration:g]];
        [[NSColor colorWithWhite:dark ? 1 : 0 alpha:0.035] setFill];
        [ring fill];
    }
    NSColor *separator = [NSColor textBackgroundColor];
    for (MGFanSector *s in r.sectors) {
        MGPersonSummary *p = [self.session summaryForHandle:s.handle];
        NSBezierPath *w = [self wedgeFrom:s.startAngle to:s.endAngle inner:s.innerRadius outer:s.outerRadius];
        BOOL tiny = s.arcLength < 6;
        NSColor *fill = tiny ? [MGPersonColors accentForPerson:p dark:dark]
                             : [MGPersonColors fillForPerson:p home:[s.handle isEqualToString:home] dark:dark];
        if (s == self.hovered) fill = [fill blendedColorWithFraction:0.35 ofColor:[NSColor controlAccentColor]] ?: fill;
        [fill setFill];
        [w fill];
        if (!tiny) {
            w.lineWidth = s.arcLength > 30 ? 1.2 : 0.6;
            [separator setStroke];
            [w stroke];
        }
        [self drawTextForSector:s person:p dark:dark];
        if (s.hasHiddenAncestors && s.arcLength >= 4) {
            // Générations au-delà : petit trait à l'extérieur.
            CGFloat mid = (s.startAngle + s.endAngle) / 2;
            NSBezierPath *tick = [NSBezierPath bezierPath];
            [tick moveToPoint:NSMakePoint(c.x + sin(mid) * (s.outerRadius + 1), c.y - cos(mid) * (s.outerRadius + 1))];
            [tick lineToPoint:NSMakePoint(c.x + sin(mid) * (s.outerRadius + 5), c.y - cos(mid) * (s.outerRadius + 5))];
            tick.lineWidth = 1;
            [[NSColor tertiaryLabelColor] setStroke];
            [tick stroke];
        }
    }

    // Disque central : la personne.
    MGPersonSummary *root = [self.session summaryForHandle:r.rootHandle];
    NSRect disc = NSMakeRect(c.x - r.rootRadius, c.y - r.rootRadius, 2 * r.rootRadius, 2 * r.rootRadius);
    NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(disc, 1, 1)];
    [[MGPersonColors fillForPerson:root home:[r.rootHandle isEqualToString:home] dark:dark] setFill];
    [circle fill];
    circle.lineWidth = 2.5;
    [[MGPersonColors borderForPerson:root dark:dark] setStroke];
    [circle stroke];
    [self drawCenteredLines:[self linesFor:root years:YES] inRect:NSInsetRect(disc, r.rootRadius * 0.25, r.rootRadius * 0.25)
                   fontSize:MIN(15, r.rootRadius * 0.28) color:[MGPersonColors textColorDark:dark]];
}

- (NSArray<NSString *> *)linesFor:(MGPersonSummary *)p years:(BOOL)years
{
    NSString *surname = p.surname.length ? p.surname.localizedUppercaseString : @"…";
    NSString *given = p.callName.length ? p.callName : [[p.givenName componentsSeparatedByString:@" "] firstObject];
    NSMutableArray *lines = [NSMutableArray arrayWithObjects:surname, given.length ? given : @"…", nil];
    NSString *life = [MGTreeSession lifeSpanForSummary:p];
    if (years && life.length) [lines addObject:life];
    return lines;
}

- (void)drawCenteredLines:(NSArray<NSString *> *)lines inRect:(NSRect)rect fontSize:(CGFloat)f color:(NSColor *)color
{
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    CGFloat lh = ceil(f * 1.22);
    CGFloat top = NSMidY(rect) - lh * lines.count / 2;
    [lines enumerateObjectsUsingBlock:^(NSString *line, NSUInteger i, BOOL *stop) {
        NSFont *font = i == 0 ? [NSFont systemFontOfSize:f weight:NSFontWeightSemibold]
                              : (i == 2 ? [NSFont monospacedDigitSystemFontOfSize:f * 0.82 weight:NSFontWeightRegular] : [NSFont systemFontOfSize:f * 0.93]);
        [line drawInRect:NSMakeRect(NSMinX(rect), top + i * lh, rect.size.width, lh)
          withAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: ps}];
    }];
}

/// Texte d'un secteur : le long de l'anneau (secteurs larges), selon le rayon (anneaux épais et
/// secteurs étroits), ou rien.
- (void)drawTextForSector:(MGFanSector *)s person:(MGPersonSummary *)p dark:(BOOL)dark
{
    CGFloat ring = s.outerRadius - s.innerRadius, arc = s.arcLength;
    CGFloat mid = (s.startAngle + s.endAngle) / 2, rm = (s.innerRadius + s.outerRadius) / 2;
    NSPoint c = self.center;
    NSColor *color = [MGPersonColors textColorDark:dark];
    CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
    if (arc >= 54 && ring >= 15) {
        // Tangentiel, la tête vers l'extérieur ; retourné dans la moitié basse.
        CGFloat f = MIN(13, ring * 0.3);
        NSArray *lines = [self linesFor:p years:ring >= 3.6 * f && arc >= 70];
        if (ring < 2.4 * f) lines = @[lines[0]];
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, c.x + sin(mid) * rm, c.y - cos(mid) * rm);
        BOOL bottom = fabs(mid) > M_PI_2;
        CGContextRotateCTM(ctx, bottom ? mid + M_PI : mid);
        CGFloat w = MIN(arc * 0.92, 220);
        [self drawCenteredLines:lines inRect:NSMakeRect(-w / 2, -ring / 2, w, ring) fontSize:f color:color];
        CGContextRestoreGState(ctx);
    } else if (ring >= 26 && arc >= 7) {
        // Radial : NOM prénom, de l'intérieur vers l'extérieur ; retourné à gauche.
        CGFloat f = MIN(11, arc * 0.62);
        NSArray *lines = [self linesFor:p years:NO];
        NSString *text = [NSString stringWithFormat:@"%@ %@", lines[0], lines[1]];
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, c.x + sin(mid) * rm, c.y - cos(mid) * rm);
        BOOL left = mid < 0;
        CGContextRotateCTM(ctx, left ? mid + M_PI_2 : mid - M_PI_2);
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.alignment = NSTextAlignmentCenter;
        ps.lineBreakMode = NSLineBreakByTruncatingTail;
        CGFloat lh = ceil(f * 1.25), len = ring - 6;
        [text drawInRect:NSMakeRect(-len / 2, -lh / 2, len, lh)
          withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:f weight:NSFontWeightMedium],
                           NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: ps}];
        CGContextRestoreGState(ctx);
    }
}

#pragma mark Souris

- (nullable MGFanSector *)sectorAtEvent:(NSEvent *)event
{
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSPoint c = self.center;
    return [self.currentLayout sectorAtPoint:CGPointMake(p.x - c.x, p.y - c.y)];
}

- (void)mouseMoved:(NSEvent *)event
{
    MGFanSector *s = [self sectorAtEvent:event];
    if (s == self.hovered) return;
    self.hovered = s;
    self.toolTip = (s && self.tooltipProvider) ? self.tooltipProvider(s.handle) : nil;
    self.needsDisplay = YES;
}

- (void)mouseExited:(NSEvent *)event
{
    self.hovered = nil;
    self.toolTip = nil;
    self.needsDisplay = YES;
}

- (void)mouseUp:(NSEvent *)event
{
    MGFanSector *s = [self sectorAtEvent:event];
    if (s && self.personChosen) self.personChosen(s.handle);
}

#pragma mark - Accessibilité

- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityGroupRole; }
- (NSString *)accessibilityLabel { return self.showsDescendants ? @"Roue des descendants" : @"Roue des ancêtres"; }

+ (NSString *)relationOfSector:(MGFanSector *)s descendants:(BOOL)descendants
{
    if (descendants) {
        if (s.generation == 1) return @"enfant";
        if (s.generation == 2) return @"petit-enfant";
        return [NSString stringWithFormat:@"descendant, génération %ld", (long)s.generation];
    }
    if (s.generation == 1) return [s.key isEqualToString:@"F"] ? @"père" : @"mère";
    BOOL male = [s.key hasSuffix:@"F"];
    NSString *line = [s.key hasPrefix:@"F"] ? @"paternel" : @"maternel";
    if (s.generation == 2) return [NSString stringWithFormat:@"%@ %@%@", male ? @"grand-père" : @"grand-mère", line, male ? @"" : @"le"];
    return [NSString stringWithFormat:@"ancêtre, génération %ld, côté %@", (long)s.generation, line];
}

- (NSArray *)accessibilityChildren
{
    MGFanLayoutResult *r = self.currentLayout;
    if (!r) return @[];
    NSMutableArray *children = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    void (^press)(NSString *) = ^(NSString *h) { if (weakSelf.personChosen) weakSelf.personChosen(h); };
    NSPoint c = self.center;
    // Personne au centre.
    MGPersonSummary *root = [self.session summaryForHandle:r.rootHandle];
    NSRect rootFrame = NSMakeRect(c.x - r.rootRadius, c.y - r.rootRadius, 2 * r.rootRadius, 2 * r.rootRadius);
    [children addObject:[MGPersonAccessibilityElement elementWithHandle:r.rootHandle
        label:[NSString stringWithFormat:@"%@, personne active", [MGTreeSession displayNameForSummary:root]]
        frameInView:rootFrame parent:self press:press]];
    for (MGFanSector *s in r.sectors) {
        if (s.arcLength < 4) continue;
        CGFloat mid = (s.startAngle + s.endAngle) / 2, rad = (s.innerRadius + s.outerRadius) / 2;
        CGFloat w = MAX(8, MIN(s.arcLength, s.outerRadius - s.innerRadius));
        NSRect f = NSMakeRect(c.x + sin(mid) * rad - w / 2, c.y - cos(mid) * rad - w / 2, w, w);
        MGPersonSummary *p = [self.session summaryForHandle:s.handle];
        NSString *life = [MGTreeSession lifeSpanForSummary:p];
        NSMutableArray *parts = [NSMutableArray arrayWithObject:[MGTreeSession displayNameForSummary:p]];
        if (life.length) [parts addObject:life];
        [parts addObject:[MGFanView relationOfSector:s descendants:self.showsDescendants]];
        [children addObject:[MGPersonAccessibilityElement elementWithHandle:s.handle label:[parts componentsJoinedByString:@", "]
                                                                frameInView:f parent:self press:press]];
    }
    return children;
}

@end

