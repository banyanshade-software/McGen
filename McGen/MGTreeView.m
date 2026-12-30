//
//  MGTreeView.m
//  McGen
//

#import "MGTreeView.h"
#import "MGPersonAccessibilityElement.h"
#import "MGPersonColors.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat MGMarkerMargin = 16;       // place des repères « … » au-dessus et au-dessous de la case
static const NSTimeInterval MGTreeAnimationDuration = 0.35;

#pragma mark - Case

@interface MGTreeNodeLayer : CALayer
@property (nonatomic, copy) NSString *handle;
@property (nonatomic, copy) NSString *surname;
@property (nonatomic, copy) NSString *given;
@property (nonatomic, copy) NSString *years;
@property (nonatomic, strong) NSColor *fill;
@property (nonatomic, strong) NSColor *border;
@property (nonatomic, strong) NSColor *textColor;
@property (nonatomic) BOOL isRoot;
@property (nonatomic) BOOL highlighted;
@property (nonatomic) BOOL hiddenAbove;
@property (nonatomic) BOOL hiddenBelow;
@property (nonatomic) BOOL otherUnions;
@property (nonatomic) CGSize boxSize;
@property (nonatomic) CGFloat fontSize;
/// Case sans texte (ancêtre lointain, trop petite) : dessinée à sa taille réelle, sans marge.
@property (nonatomic) BOOL plain;
/// Case sans texte complet mais assez grande pour le NOM.
@property (nonatomic) BOOL labelOnly;
/// Couleur franche du sexe, pour les toutes petites cases (sans bordure).
@property (nonatomic, strong) NSColor *accent;
@end

@implementation MGTreeNodeLayer

- (CGFloat)margin { return self.plain ? 0 : MGMarkerMargin; }

- (CGRect)boxRect
{
    return CGRectMake(0, self.margin, self.boxSize.width, self.boxSize.height);
}

/// Case sans texte : la couleur suffit à se repérer ; le nom est dans l'infobulle.
- (void)drawPlain
{
    if (self.boxSize.width < 7) {
        // Trop petite pour une bordure : une touche de couleur suffit.
        [(self.highlighted ? [NSColor controlAccentColor] : self.accent) setFill];
        NSRectFill(NSRectFromCGRect(self.boxRect));
        return;
    }
    NSRect box = NSInsetRect(NSRectFromCGRect(self.boxRect), 0.5, 0.5);
    CGFloat r = MIN(3, box.size.height / 3);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:box xRadius:r yRadius:r];
    [self.fill setFill];
    [path fill];
    path.lineWidth = self.highlighted ? 1.5 : 0.75;
    [(self.highlighted ? [NSColor controlAccentColor] : self.border) setStroke];
    [path stroke];
    if (self.labelOnly) {
        CGFloat f = MIN(box.size.height * 0.55, self.fontSize * 1.4);   // pas plus gros que l'échelle de la génération
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.alignment = NSTextAlignmentCenter;
        ps.lineBreakMode = NSLineBreakByTruncatingTail;
        NSDictionary *a = @{NSFontAttributeName: [NSFont systemFontOfSize:f weight:NSFontWeightSemibold],
                            NSForegroundColorAttributeName: self.textColor, NSParagraphStyleAttributeName: ps};
        CGFloat h = ceil(f * 1.25);
        [self.surname drawInRect:NSMakeRect(NSMinX(box) + 1, NSMidY(box) - h / 2, box.size.width - 2, h) withAttributes:a];
    }
}

- (void)drawInContext:(CGContextRef)ctx
{
    if (self.plain) {
        NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:gc];
        [self drawPlain];
        [NSGraphicsContext restoreGraphicsState];
        return;
    }
    NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:gc];

    NSRect box = NSInsetRect(NSRectFromCGRect(self.boxRect), 1.5, 1.5);
    CGFloat radius = 7;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:box xRadius:radius yRadius:radius];
    [self.fill setFill];
    [path fill];
    path.lineWidth = self.isRoot ? 3 : (self.highlighted ? 2.5 : 1.2);
    [(self.highlighted ? [NSColor controlAccentColor] : self.border) setStroke];
    [path stroke];

    // Texte : NOM, prénom usuel, années.
    CGFloat f = self.fontSize;
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *a1 = @{NSFontAttributeName: [NSFont systemFontOfSize:f weight:NSFontWeightSemibold],
                         NSForegroundColorAttributeName: self.textColor, NSParagraphStyleAttributeName: ps};
    NSDictionary *a2 = @{NSFontAttributeName: [NSFont systemFontOfSize:f * 0.93],
                         NSForegroundColorAttributeName: self.textColor, NSParagraphStyleAttributeName: ps};
    NSDictionary *a3 = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:f * 0.8 weight:NSFontWeightRegular],
                         NSForegroundColorAttributeName: [self.textColor colorWithAlphaComponent:0.75], NSParagraphStyleAttributeName: ps};
    CGFloat w = box.size.width - 10;
    CGFloat h1 = ceil(f * 1.22), h2 = ceil(f * 0.93 * 1.22), h3 = ceil(f * 0.8 * 1.22);
    CGFloat total = h1 + h2 + (self.years.length ? h3 : 0);
    CGFloat top = NSMidY(box) + total / 2;
    [self.surname drawInRect:NSMakeRect(NSMinX(box) + 5, top - h1, w, h1) withAttributes:a1];
    [self.given drawInRect:NSMakeRect(NSMinX(box) + 5, top - h1 - h2, w, h2) withAttributes:a2];
    if (self.years.length) [self.years drawInRect:NSMakeRect(NSMinX(box) + 5, top - total, w, h3) withAttributes:a3];

    // Autres unions : petit anneau double en haut à droite.
    if (self.otherUnions) {
        NSDictionary *am = @{NSFontAttributeName: [NSFont systemFontOfSize:f * 0.8 weight:NSFontWeightBold],
                             NSForegroundColorAttributeName: [self.border colorWithAlphaComponent:0.9]};
        NSString *mark = @"∞";
        NSSize sz = [mark sizeWithAttributes:am];
        [mark drawAtPoint:NSMakePoint(NSMaxX(box) - sz.width - 5, NSMaxY(box) - sz.height - 1) withAttributes:am];
    }
    // Générations masquées : « … » au-dessus (ancêtres) ou au-dessous (descendants).
    NSDictionary *dots = @{NSFontAttributeName: [NSFont systemFontOfSize:f * 1.1 weight:NSFontWeightBold],
                           NSForegroundColorAttributeName: [NSColor secondaryLabelColor], NSParagraphStyleAttributeName: ps};
    if (self.hiddenAbove) [@"…" drawInRect:NSMakeRect(0, NSMaxY(box) + 1, self.boxSize.width, MGMarkerMargin) withAttributes:dots];
    if (self.hiddenBelow) [@"…" drawInRect:NSMakeRect(0, -1, self.boxSize.width, MGMarkerMargin) withAttributes:dots];
    [NSGraphicsContext restoreGraphicsState];
}

@end

#pragma mark - Vue

@interface MGTreeView ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) MGTreeLayout *layoutEngine;
@property (nonatomic, readwrite, nullable) NSString *rootHandle;
@property (nonatomic, readwrite, nullable) MGTreeLayoutResult *currentLayout;
@property (nonatomic, strong) CALayer *container;
@property (nonatomic, strong, nullable) CALayer *edgesLayer;   // deux tracés : traits normaux et traits fins
@property (nonatomic, strong) NSMutableDictionary<NSString *, MGTreeNodeLayer *> *nodeLayers;   // clé de nœud → case
@property (nonatomic) CGFloat userZoom;
@property (nonatomic) CGPoint userPan;
@property (nonatomic) NSSize laidOutSize;
@property (nonatomic, weak, nullable) MGTreeNodeLayer *hovered;
@property (nonatomic) NSPoint mouseDownPoint;
@property (nonatomic) BOOL dragged;
@end

@implementation MGTreeView

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithFrame:NSMakeRect(0, 0, 400, 400)];
    if (self) {
        _session = session;
        _layoutEngine = [[MGTreeLayout alloc] initWithGraph:session.familyGraph metrics:[MGTreeMetrics defaultMetrics]];
        _nodeLayers = [NSMutableDictionary dictionary];
        _userZoom = 1;
        self.wantsLayer = YES;
        self.layer.backgroundColor = [NSColor textBackgroundColor].CGColor;
        self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawDuringViewResize;
        _container = [CALayer layer];
        _container.bounds = CGRectZero;
        _container.anchorPoint = CGPointMake(0.5, 0.5);
        [self.layer addSublayer:_container];
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                           options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
                                                                   NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
                                                             owner:self userInfo:nil]];
    }
    return self;
}

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isFlipped { return NO; }

- (BOOL)reduceMotion { return [NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceMotion; }

- (BOOL)isDark { return [MGPersonColors isDarkAppearance:self.effectiveAppearance]; }

- (CGFloat)backingScale { return self.window.backingScaleFactor ?: 2; }

#pragma mark Disposition

- (CGSize)availableSize
{
    NSSize s = self.bounds.size;
    return CGSizeMake(MAX(s.width - 32, 50), MAX(s.height - 32, 50));
}

- (void)showPerson:(NSString *)handle animated:(BOOL)animated
{
    BOOL changed = ![handle isEqualToString:self.rootHandle ?: @""];
    self.rootHandle = handle;
    if (changed) { self.userZoom = 1; self.userPan = CGPointZero; }
    [self relayoutAnimated:animated && changed && self.currentLayout != nil && !self.reduceMotion && self.window != nil];
}

- (void)relayoutAnimated:(BOOL)animated
{
    if (!self.rootHandle || self.bounds.size.width < 10) {
        self.currentLayout = nil;
        return;
    }
    self.laidOutSize = self.bounds.size;
    MGTreeLayoutResult *result = [self.layoutEngine layoutForRoot:self.rootHandle fittingSize:self.availableSize];
    self.currentLayout = result;
    [self applyLayout:result animated:animated];
}

- (void)setFrameSize:(NSSize)newSize
{
    [super setFrameSize:newSize];
    if (!self.rootHandle) return;
    // Une nouvelle taille peut changer le nombre de générations affichées.
    if (fabs(newSize.width - self.laidOutSize.width) > 24 || fabs(newSize.height - self.laidOutSize.height) > 24) {
        [self relayoutAnimated:NO];
    } else {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [self updateContainerTransform];
        [CATransaction commit];
    }
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    if (self.window && self.rootHandle && !self.currentLayout) [self relayoutAnimated:NO];
    for (MGTreeNodeLayer *l in self.nodeLayers.allValues) l.contentsScale = self.backingScale * 2;
}

- (void)viewDidChangeEffectiveAppearance
{
    [super viewDidChangeEffectiveAppearance];
    self.layer.backgroundColor = [NSColor textBackgroundColor].CGColor;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (MGTreeNodeLayer *l in self.nodeLayers.allValues) {
        [self colorLayer:l];
        [l setNeedsDisplay];
    }
    for (CAShapeLayer *l in self.edgesLayer.sublayers) l.strokeColor = self.edgeColor.CGColor;
    [CATransaction commit];
}

- (NSColor *)edgeColor
{
    __block NSColor *c;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        c = [NSColor colorWithSRGBRed:0.5 green:0.5 blue:0.5 alpha:self.isDark ? 0.8 : 0.7];
    }];
    return c;
}

- (void)colorLayer:(MGTreeNodeLayer *)layer
{
    MGPersonSummary *s = [self.session summaryForHandle:layer.handle];
    BOOL dark = self.isDark;
    BOOL home = [layer.handle isEqualToString:self.session.database.defaultPersonHandle ?: @""];
    layer.fill = [MGPersonColors fillForPerson:s home:home dark:dark];
    layer.border = [MGPersonColors borderForPerson:s dark:dark];
    layer.textColor = [MGPersonColors textColorDark:dark];
    layer.accent = [MGPersonColors accentForPerson:s dark:dark];
}

- (MGTreeNodeLayer *)makeLayerForNode:(MGTreeNode *)node
{
    MGTreeNodeLayer *l = [MGTreeNodeLayer layer];
    l.handle = node.handle;
    MGPersonSummary *s = [self.session summaryForHandle:node.handle];
    l.surname = s.surname.length ? s.surname.localizedUppercaseString : @"…";
    NSString *given = s.callName.length ? s.callName : [[s.givenName componentsSeparatedByString:@" "] firstObject];
    l.given = given.length ? given : @"…";
    l.years = [MGTreeSession lifeSpanForSummary:s];
    l.fontSize = self.layoutEngine.metrics.fontSize;
    [self sizeLayer:l forNode:node];
    l.contentsScale = self.backingScale * 2;   // net jusqu'au zoom ×2
    l.needsDisplayOnBoundsChange = YES;
    [self colorLayer:l];
    [l setNeedsDisplay];
    return l;
}

/// Case avec texte : taille de base, mise à l'échelle par transformation ; case sans texte :
/// taille réelle (sa hauteur n'est pas proportionnelle), sans transformation.
- (void)sizeLayer:(MGTreeNodeLayer *)l forNode:(MGTreeNode *)node
{
    BOOL plain = (node.textHidden || node.labelOnly) && (node.role == MGTreeNodeAncestor || node.role == MGTreeNodeDescendant);
    CGSize box = plain ? node.frame.size : self.layoutEngine.metrics.boxSize;
    BOOL labelOnly = plain && node.labelOnly;
    BOOL changed = l.plain != plain || l.labelOnly != labelOnly || !CGSizeEqualToSize(l.boxSize, box);
    l.plain = plain;
    l.labelOnly = labelOnly;
    if (plain) l.fontSize = self.layoutEngine.metrics.fontSize * node.scale;   // taille réelle de la case
    else l.fontSize = self.layoutEngine.metrics.fontSize;
    l.boxSize = box;
    l.bounds = CGRectMake(0, 0, box.width, box.height + 2 * l.margin);
    if (changed) [l setNeedsDisplay];
}

- (void)configureLayer:(MGTreeNodeLayer *)l forNode:(MGTreeNode *)node
{
    [self sizeLayer:l forNode:node];
    BOOL changed = l.isRoot != (node.role == MGTreeNodeRoot) || l.hiddenAbove != node.hasHiddenAncestors
        || l.hiddenBelow != node.hasHiddenDescendants || l.otherUnions != node.hasOtherUnions;
    l.isRoot = node.role == MGTreeNodeRoot;
    l.hiddenAbove = node.hasHiddenAncestors;
    l.hiddenBelow = node.hasHiddenDescendants;
    l.otherUnions = node.hasOtherUnions;
    l.zPosition = node.role == MGTreeNodeRoot ? 2 : 1;
    if (changed) [l setNeedsDisplay];
    // Coordonnées de la disposition (y vers le bas) → calque (y vers le haut).
    l.position = CGPointMake(CGRectGetMidX(node.frame), -CGRectGetMidY(node.frame));
    CGFloat k = l.plain ? 1 : node.scale;
    l.transform = CATransform3DMakeScale(k, k, 1);
}

/// Tracé des liaisons : 0 normales, 1 fines (générations lointaines, petites cases),
/// 2 enfants communs de deux descendants (pointillé).
- (CGPathRef)newEdgesPath:(MGTreeLayoutResult *)result kind:(int)kind CF_RETURNS_RETAINED
{
    CGMutablePathRef path = CGPathCreateMutable();
    for (MGTreeEdge *e in result.edges) {
        int k = e.isShared ? 2 : (e.scale < 0.22 ? 1 : 0);
        if (k != kind) continue;
        for (NSUInteger i = 0; i < e.points.count; i++) {
            CGPoint p = [e pointAtIndex:i];
            if (i == 0) CGPathMoveToPoint(path, NULL, p.x, -p.y);
            else CGPathAddLineToPoint(path, NULL, p.x, -p.y);
        }
    }
    return path;
}

- (CGFloat)totalScale
{
    return (self.currentLayout.fitScale ?: 1) * self.userZoom;
}

- (void)updateContainerTransform
{
    MGTreeLayoutResult *r = self.currentLayout;
    if (!r) return;
    CGFloat scale = self.totalScale;
    CGPoint center = CGPointMake(NSMidX(self.bounds), NSMidY(self.bounds));
    CGPoint mid = CGPointMake(CGRectGetMidX(r.bounds), -CGRectGetMidY(r.bounds));
    self.container.position = CGPointMake(center.x + self.userPan.x - mid.x * scale, center.y + self.userPan.y - mid.y * scale);
    self.container.transform = CATransform3DMakeScale(scale, scale, 1);
}

- (void)applyLayout:(MGTreeLayoutResult *)result animated:(BOOL)animated
{
    // Réutilisation des cases : même clé d'abord, sinon même personne (elle change de place).
    NSMutableDictionary<NSString *, MGTreeNodeLayer *> *old = [self.nodeLayers mutableCopy];
    NSMutableDictionary<NSString *, NSMutableArray<MGTreeNodeLayer *> *> *oldByHandle = [NSMutableDictionary dictionary];
    for (MGTreeNodeLayer *l in old.allValues) {
        if (!oldByHandle[l.handle]) oldByHandle[l.handle] = [NSMutableArray array];
        [oldByHandle[l.handle] addObject:l];
    }
    NSMutableDictionary<NSString *, MGTreeNodeLayer *> *next = [NSMutableDictionary dictionary];
    NSMutableArray<MGTreeNodeLayer *> *appearing = [NSMutableArray array];

    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    if (animated) {
        [CATransaction setAnimationDuration:MGTreeAnimationDuration];
        [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]];
    }
    for (MGTreeNode *node in result.nodes) {
        MGTreeNodeLayer *l = nil;
        NSMutableArray *candidates = oldByHandle[node.handle];
        if (candidates.count) {
            l = candidates.firstObject;
            [candidates removeObjectAtIndex:0];
            [old removeObjectForKey:[[old allKeysForObject:l] firstObject] ?: @""];
        }
        if (!l) {
            l = [self makeLayerForNode:node];
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            [self configureLayer:l forNode:node];
            l.opacity = animated ? 0 : 1;
            [self.container addSublayer:l];
            [CATransaction commit];
            [appearing addObject:l];
        } else {
            [self configureLayer:l forNode:node];
        }
        if ([self.hovered isEqual:l] == NO) l.highlighted = NO;
        next[node.key] = l;
    }
    for (MGTreeNodeLayer *l in appearing) l.opacity = 1;

    // Cases sortantes : estompées puis retirées.
    NSArray *leaving = old.allValues;
    for (MGTreeNodeLayer *l in leaving) l.opacity = 0;

    // Liaisons : fondu enchaîné entre l'ancien et le nouveau tracé.
    CALayer *edges = [CALayer layer];
    for (int kind = 0; kind < 3; kind++) {
        BOOL fine = kind == 1;
        CAShapeLayer *shape = [CAShapeLayer layer];
        CGPathRef path = [self newEdgesPath:result kind:kind];
        if (kind == 2) shape.lineDashPattern = @[@4, @3];
        shape.path = path;
        CGPathRelease(path);
        shape.fillColor = nil;
        shape.strokeColor = self.edgeColor.CGColor;
        shape.lineWidth = fine ? 0.45 : 1.4;
        shape.opacity = fine ? 0.7 : 1;
        shape.lineJoin = kCALineJoinRound;
        [edges addSublayer:shape];
    }
    edges.zPosition = 0;
    CALayer *oldEdges = self.edgesLayer;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    edges.opacity = animated ? 0 : 1;
    [self.container insertSublayer:edges atIndex:0];
    [CATransaction commit];
    edges.opacity = 1;
    oldEdges.opacity = 0;
    self.edgesLayer = edges;

    [CATransaction setCompletionBlock:^{
        for (MGTreeNodeLayer *l in leaving) [l removeFromSuperlayer];
        [oldEdges removeFromSuperlayer];
    }];
    self.nodeLayers = next;
    [self updateContainerTransform];
    [CATransaction commit];
}

- (void)reloadData
{
    self.layoutEngine = [[MGTreeLayout alloc] initWithGraph:self.session.familyGraph metrics:self.layoutEngine.metrics];
    // Les cases gardent leurs couleurs et textes calculés : on les reconstruit.
    for (CALayer *l in self.nodeLayers.allValues) [l removeFromSuperlayer];
    [self.nodeLayers removeAllObjects];
    [self relayoutAnimated:NO];
}

#pragma mark Souris

- (NSMenu *)menuForEvent:(NSEvent *)event
{
    MGTreeNodeLayer *l = [self nodeLayerAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (!l || !self.contextMenuProvider) return nil;
    return self.contextMenuProvider(l.handle);
}

- (nullable MGTreeNodeLayer *)nodeLayerAtPoint:(NSPoint)viewPoint
{
    CGPoint p = [self.container convertPoint:NSPointToCGPoint(viewPoint) fromLayer:self.layer];
    MGTreeNodeLayer *best = nil;
    for (MGTreeNodeLayer *l in self.nodeLayers.allValues) {
        CGPoint q = [l convertPoint:p fromLayer:self.container];
        if (CGRectContainsPoint(l.bounds, q)) {
            if (!best || l.zPosition > best.zPosition) best = l;
        }
    }
    return best;
}

- (void)setHoveredLayer:(MGTreeNodeLayer *)layer
{
    if (layer == self.hovered) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.hovered.highlighted = NO;
    [self.hovered setNeedsDisplay];
    layer.highlighted = YES;
    [layer setNeedsDisplay];
    [CATransaction commit];
    self.hovered = layer;
    self.toolTip = (layer && self.tooltipProvider) ? self.tooltipProvider(layer.handle) : nil;
}

- (void)mouseMoved:(NSEvent *)event
{
    [self setHoveredLayer:[self nodeLayerAtPoint:[self convertPoint:event.locationInWindow fromView:nil]]];
}

- (void)mouseExited:(NSEvent *)event { [self setHoveredLayer:nil]; }

- (void)mouseDown:(NSEvent *)event
{
    [self.window makeFirstResponder:self];
    self.mouseDownPoint = [self convertPoint:event.locationInWindow fromView:nil];
    self.dragged = NO;
}

- (void)mouseDragged:(NSEvent *)event
{
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (!self.dragged && hypot(p.x - self.mouseDownPoint.x, p.y - self.mouseDownPoint.y) < 4) return;
    self.dragged = YES;
    [self panBy:CGPointMake(event.deltaX, -event.deltaY)];
    [[NSCursor closedHandCursor] set];
}

- (void)mouseUp:(NSEvent *)event
{
    if (self.dragged) {
        [[NSCursor arrowCursor] set];
        return;
    }
    MGTreeNodeLayer *l = [self nodeLayerAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (l && self.personChosen) self.personChosen(l.handle);
}

- (void)panBy:(CGPoint)delta
{
    self.userPan = CGPointMake(self.userPan.x + delta.x, self.userPan.y + delta.y);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self updateContainerTransform];
    [CATransaction commit];
}

- (void)scrollWheel:(NSEvent *)event
{
    if (event.modifierFlags & NSEventModifierFlagCommand) {
        [self zoomBy:event.scrollingDeltaY > 0 ? 1.08 : 1 / 1.08 animated:NO];
        return;
    }
    CGFloat k = event.hasPreciseScrollingDeltas ? 1 : 8;
    [self panBy:CGPointMake(event.scrollingDeltaX * k, -event.scrollingDeltaY * k)];
}

- (void)magnifyWithEvent:(NSEvent *)event
{
    [self zoomBy:1 + event.magnification animated:NO];
}

- (void)zoomBy:(CGFloat)factor animated:(BOOL)animated
{
    CGFloat zoom = MIN(MAX(self.userZoom * factor, 0.2), 6);
    factor = zoom / self.userZoom;
    // Zoom autour du centre de la vue : le décalage manuel suit.
    self.userPan = CGPointMake(self.userPan.x * factor, self.userPan.y * factor);
    self.userZoom = zoom;
    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    [CATransaction setAnimationDuration:0.2];
    [self updateContainerTransform];
    [CATransaction commit];
}

- (IBAction)zoomIn:(id)sender { [self zoomBy:1.25 animated:YES]; }
- (IBAction)zoomOut:(id)sender { [self zoomBy:0.8 animated:YES]; }

- (IBAction)resetZoom:(id)sender
{
    self.userZoom = 1;
    self.userPan = CGPointZero;
    [CATransaction begin];
    [CATransaction setAnimationDuration:0.25];
    [self updateContainerTransform];
    [CATransaction commit];
}

- (void)keyDown:(NSEvent *)event
{
    NSString *c = event.charactersIgnoringModifiers;
    if (event.modifierFlags & NSEventModifierFlagCommand) {
        if ([c isEqualToString:@"+"] || [c isEqualToString:@"="]) { [self zoomIn:nil]; return; }
        if ([c isEqualToString:@"-"]) { [self zoomOut:nil]; return; }
        if ([c isEqualToString:@"0"]) { [self resetZoom:nil]; return; }
    }
    [super keyDown:event];
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
    if (self.window.firstResponder != self) return NO;
    NSString *c = event.charactersIgnoringModifiers;
    if (!(event.modifierFlags & NSEventModifierFlagCommand)) return NO;
    if ([c isEqualToString:@"+"] || [c isEqualToString:@"="]) { [self zoomIn:nil]; return YES; }
    if ([c isEqualToString:@"-"]) { [self zoomOut:nil]; return YES; }
    if ([c isEqualToString:@"0"]) { [self resetZoom:nil]; return YES; }
    return NO;
}

#pragma mark - Accessibilité

- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityGroupRole; }
- (NSString *)accessibilityLabel { return @"Arbre"; }

- (NSArray *)accessibilityChildren
{
    NSMutableArray *children = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    NSArray *nodes = [self.currentLayout.nodes sortedArrayUsingComparator:^NSComparisonResult(MGTreeNode *a, MGTreeNode *b) {
        // Personne active, conjoints, ancêtres puis descendants, génération par génération, de gauche à droite.
        NSInteger ra = a.role == MGTreeNodeRoot ? 0 : a.role == MGTreeNodeSpouse ? 1 : a.role == MGTreeNodeAncestor ? 2 : 3;
        NSInteger rb = b.role == MGTreeNodeRoot ? 0 : b.role == MGTreeNodeSpouse ? 1 : b.role == MGTreeNodeAncestor ? 2 : 3;
        if (ra != rb) return ra < rb ? NSOrderedAscending : NSOrderedDescending;
        if (labs(a.generation) != labs(b.generation)) return labs(a.generation) < labs(b.generation) ? NSOrderedAscending : NSOrderedDescending;
        if (a.frame.origin.x == b.frame.origin.x) return NSOrderedSame;
        return a.frame.origin.x < b.frame.origin.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    for (MGTreeNode *node in nodes) {
        MGTreeNodeLayer *l = self.nodeLayers[node.key];
        if (!l || l.hidden) continue;
        NSRect frame = NSRectFromCGRect([self.layer convertRect:l.bounds fromLayer:l]);
        if (!NSIntersectsRect(frame, self.bounds)) continue;
        MGPersonSummary *s = [self.session summaryForHandle:node.handle];
        NSString *role;
        switch (node.role) {
            case MGTreeNodeRoot: role = @"personne active"; break;
            case MGTreeNodeSpouse: role = @"conjoint"; break;
            case MGTreeNodeAncestor: role = node.generation == 1 ? @"parent" : [NSString stringWithFormat:@"ancêtre, génération %ld", (long)node.generation]; break;
            case MGTreeNodeDescendant: role = labs(node.generation) == 1 ? @"enfant" : [NSString stringWithFormat:@"descendant, génération %ld", labs(node.generation)]; break;
            default: role = @""; break;
        }
        NSString *life = [MGTreeSession lifeSpanForSummary:s];
        NSMutableArray *parts = [NSMutableArray arrayWithObject:[MGTreeSession displayNameForSummary:s]];
        if (life.length) [parts addObject:life];
        if (role.length) [parts addObject:role];
        [children addObject:[MGPersonAccessibilityElement elementWithHandle:node.handle label:[parts componentsJoinedByString:@", "]
                                                                frameInView:frame parent:self press:^(NSString *h) {
            if (weakSelf.personChosen) weakSelf.personChosen(h);
        }]];
    }
    return children;
}

@end

