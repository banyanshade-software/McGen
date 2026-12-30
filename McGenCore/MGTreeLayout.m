//
//  MGTreeLayout.m
//  McGenCore
//

#import "MGTreeLayout.h"

@implementation MGTreeMetrics

+ (instancetype)defaultMetrics
{
    MGTreeMetrics *m = [[MGTreeMetrics alloc] init];
    // r et s_min plus doux que ceux de la spec initiale (0,75 / 0,35) : avec une police de 15 pt,
    // le texte reste lisible (0,75 donnait 7,9 pt dès les grands-parents).
    m.boxSize = CGSizeMake(176, 62);
    m.horizontalGap = 14;
    m.verticalGap = 34;
    m.ratio = 0.82;
    m.minScale = 0.5;        // police jamais sous 7,5 pt : le nombre de générations dépend de la place
    m.maxGenerations = 24;
    m.fontSize = 15;
    m.minFontSize = 7.5;
    m.minBoxWidth = 1;
    m.minBoxHeight = 6;
    m.minRowGap = 4;
    m.minLabelFontSize = 5.5;
    return m;
}

- (CGFloat)scaleForGeneration:(NSInteger)generation
{
    return MAX(self.minScale, pow(self.ratio, labs(generation)));
}

@end

#pragma mark -

@interface MGTreeNode ()
@property (nonatomic, readwrite) NSString *handle;
@property (nonatomic, readwrite) MGTreeNodeRole role;
@property (nonatomic, readwrite) NSInteger generation;
@property (nonatomic, readwrite) CGRect frame;
@property (nonatomic, readwrite) CGFloat scale;
@property (nonatomic, readwrite) NSString *key;
@property (nonatomic, readwrite) BOOL hasHiddenAncestors;
@property (nonatomic, readwrite) BOOL hasHiddenDescendants;
@property (nonatomic, readwrite) BOOL hasOtherUnions;
@property (nonatomic, readwrite) BOOL textHidden;
@property (nonatomic, readwrite) BOOL labelOnly;
@end

@implementation MGTreeNode
- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %@ g%ld %@>", self.key, self.handle, (long)self.generation, NSStringFromRect(NSRectFromCGRect(self.frame))];
}
@end

@interface MGTreeEdge ()
@property (nonatomic, readwrite) NSArray<NSValue *> *points;
@property (nonatomic, readwrite) CGFloat scale;
@end

@interface MGTreeEdge ()
@property (nonatomic, readwrite, getter=isShared) BOOL shared;
@end

@implementation MGTreeEdge
- (CGPoint)pointAtIndex:(NSUInteger)index
{
    CGPoint p = CGPointZero;
    [self.points[index] getValue:&p];
    return p;
}
@end

@interface MGTreeLayoutResult ()
@property (nonatomic, readwrite) NSArray<MGTreeNode *> *nodes;
@property (nonatomic, readwrite) NSArray<MGTreeEdge *> *edges;
@property (nonatomic, readwrite) CGRect bounds;
@property (nonatomic, readwrite) NSInteger ancestorGenerations;
@property (nonatomic, readwrite) NSInteger descendantGenerations;
@property (nonatomic, readwrite) CGFloat fitScale;
@end

@implementation MGTreeLayoutResult
- (MGTreeNode *)nodeWithKey:(NSString *)key
{
    for (MGTreeNode *n in self.nodes) if ([n.key isEqualToString:key]) return n;
    return nil;
}
- (NSArray<MGTreeNode *> *)nodesWithHandle:(NSString *)handle
{
    NSMutableArray *r = [NSMutableArray array];
    for (MGTreeNode *n in self.nodes) if ([n.handle isEqualToString:handle]) [r addObject:n];
    return r;
}
@end

#pragma mark -

static NSValue *Pt(CGFloat x, CGFloat y)
{
    CGPoint p = CGPointMake(x, y);
    return [NSValue valueWithBytes:&p objCType:@encode(CGPoint)];
}

@implementation MGTreeLayout {
    NSMutableDictionary<NSString *, NSString *> *_owner;   // descendant → parent sous lequel il est dessiné
    NSMutableArray<NSArray *> *_sharedLinks;                // (case du second parent, enfant)
    MGFamilyGraph *_graph;
    CGFloat _wrapWidth;   // largeur disponible : repli des fratries, réduction des ancêtres (0 : aucune)
    CGFloat _ancestorScale[32];   // échelle de chaque génération d'ancêtres (réduite pour tenir en largeur)
    CGFloat _descendantScale[32]; // idem pour les descendants (quand plus d'une génération est affichée)
    // État d'une disposition en cours.
    NSInteger _G, _D;
    NSMutableArray<MGTreeNode *> *_nodes;
    NSMutableArray<MGTreeEdge *> *_edges;
    NSMutableDictionary<NSNumber *, NSNumber *> *_rowY;   // génération → centre vertical
}

- (instancetype)initWithGraph:(MGFamilyGraph *)graph metrics:(MGTreeMetrics *)metrics
{
    self = [super init];
    if (self) {
        _graph = graph;
        _metrics = metrics;
    }
    return self;
}

- (CGFloat)s:(NSInteger)g
{
    if (g < 0 && _wrapWidth > 0 && -g <= _G) return _ancestorScale[-g];
    if (g > 0 && [self shrinksDescendants] && g <= _D) return _descendantScale[g];
    return [self.metrics scaleForGeneration:g];
}
- (CGFloat)boxW:(NSInteger)g { return self.metrics.boxSize.width * [self s:g]; }
- (CGFloat)boxH:(NSInteger)g
{
    CGFloat h = self.metrics.boxSize.height * [self s:g];
    // Les petites cases d'ancêtres gardent une hauteur visible, sans devenir verticales.
    return g != 0 ? MAX(h, MIN(self.metrics.minBoxHeight, [self boxW:g] * 0.6)) : h;
}
- (CGFloat)gap:(NSInteger)g { return self.metrics.horizontalGap * [self s:g]; }

/// Échelle de chaque génération d'ancêtres : r^k, réduite si la rangée (toutes les cases de
/// cette génération) dépasserait la largeur disponible, et jamais plus grande que la précédente.
- (void)computeAncestorScalesFor:(NSString *)root
{
    if (_wrapWidth <= 0) return;
    NSArray *level = @[root];
    CGFloat previous = 1;
    CGFloat unit = self.metrics.boxSize.width + self.metrics.horizontalGap;
    for (NSInteger k = 1; k <= _G && k < 32; k++) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSString *h in level) {
            NSString *f = [_graph fatherOf:h], *m = [_graph motherOf:h];
            if (f) [next addObject:f];
            if (m) [next addObject:m];
        }
        CGFloat s = MIN(pow(self.metrics.ratio, k), previous);
        if (next.count) s = MIN(s, (_wrapWidth + self.metrics.horizontalGap * s) / (next.count * unit));
        _ancestorScale[k] = s;
        previous = s;
        level = next;
    }
    // Les écarts entre blocs de parents s'ajoutent d'un niveau à l'autre : on mesure la largeur
    // réelle et on réduit les générations déjà réduites jusqu'à ce que tout tienne.
    NSInteger firstReduced = 0;
    for (NSInteger k = 1; k <= _G && k < 32; k++) {
        if (_ancestorScale[k] < pow(self.metrics.ratio, k) - 1e-9) { firstReduced = k; break; }
    }
    if (!firstReduced) return;
    for (int pass = 0; pass < 6; pass++) {
        CGFloat width = [self parentsWidth:root k:1];
        if (width <= _wrapWidth + 0.5) break;
        CGFloat f = _wrapWidth / width;
        for (NSInteger k = firstReduced; k <= _G && k < 32; k++) _ancestorScale[k] *= f;
    }
}

/// Plusieurs générations de descendants : elles rapetissent pour tenir en largeur (comme les
/// ancêtres). Les enfants seuls gardent leurs grandes cases, repliées sur plusieurs lignes.
- (BOOL)shrinksDescendants { return _wrapWidth > 0 && _D >= 2; }

- (void)computeDescendantScalesFor:(NSString *)root
{
    if (![self shrinksDescendants]) return;
    NSArray *level = @[root];
    CGFloat previous = 1;
    CGFloat unit = self.metrics.boxSize.width + self.metrics.horizontalGap;
    for (NSInteger k = 1; k <= _D && k < 32; k++) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSString *h in level) [next addObjectsFromArray:[self childrenOf:h]];
        CGFloat s = MIN(MAX(self.metrics.minScale, pow(self.metrics.ratio, k)), previous);
        if (next.count) s = MIN(s, (_wrapWidth + self.metrics.horizontalGap * s) / (next.count * unit));
        _descendantScale[k] = s;
        previous = s;
        level = next;
    }
    // Les écarts entre fratries s'ajoutent : mesure de la largeur réelle, puis réduction des
    // petits-enfants et au-delà d'abord ; les enfants seulement si cela ne suffit pas.
    for (int pass = 0; pass < 12; pass++) {
        CGFloat width = [self descendantsBlockWidthOf:root];
        if (width <= _wrapWidth + 0.5) break;
        CGFloat f = _wrapWidth / width;
        NSInteger from = (pass < 8 && _descendantScale[_D] > 0.02) ? 2 : 1;
        for (NSInteger k = from; k <= _D && k < 32; k++) _descendantScale[k] *= f;
    }
}

/// Largeur de la rangée des enfants de la personne (toutes unions), avec leurs descendants.
- (CGFloat)descendantsBlockWidthOf:(NSString *)root
{
    CGFloat total = 0;
    NSUInteger blocks = 0;
    for (MGGraphUnion *u in [_graph unionsOf:root]) {
        if (!u.childHandles.count) continue;
        NSArray *kids = [self ownChildren:u.childHandles of:root];
        if (!kids.count) continue;
        total += [self childrenWidth:kids k:1];
        blocks++;
    }
    if (blocks > 1) total += [self gap:1] * 2.5 * (blocks - 1);
    return total;
}

/// Centre vertical de chaque rangée : la rangée 0 en y = 0, écart proportionnel à la génération.
- (void)computeRows
{
    _rowY = [NSMutableDictionary dictionary];
    _rowY[@0] = @0;
    CGFloat y = 0;
    for (NSInteger k = 1; k <= _G; k++) {
        y -= [self boxH:-(k - 1)] / 2 + MAX(self.metrics.verticalGap * [self s:-k], self.metrics.minRowGap) + [self boxH:-k] / 2;
        _rowY[@(-k)] = @(y);
    }
    y = 0;
    for (NSInteger k = 1; k <= _D; k++) {
        y += [self boxH:k - 1] / 2 + MAX(self.metrics.verticalGap * [self s:k], self.metrics.minRowGap) + [self boxH:k] / 2;
        _rowY[@(k)] = @(y);
    }
}

- (CGFloat)rowY:(NSInteger)g { return _rowY[@(g)].doubleValue; }

/// Texte complet, NOM seul ou rien, selon la taille de la police à l'écran.
- (void)setTextFlags:(MGTreeNode *)n fit:(CGFloat)fit
{
    // Le NOM seul occupe toute la hauteur de la case : il reste lisible plus longtemps.
    CGFloat font = self.metrics.fontSize * n.scale * fit;
    CGFloat label = MIN(n.frame.size.height * 0.55, self.metrics.fontSize * n.scale * 1.4) * fit;
    BOOL full = font >= self.metrics.minFontSize - 0.01;
    n.labelOnly = !full && label >= self.metrics.minLabelFontSize - 0.01;
    n.textHidden = !full && !n.labelOnly;
}

- (MGTreeNode *)addNode:(NSString *)handle role:(MGTreeNodeRole)role generation:(NSInteger)g
                centerX:(CGFloat)cx scale:(CGFloat)scale key:(NSString *)key
{
    MGTreeNode *n = [[MGTreeNode alloc] init];
    n.handle = handle;
    n.role = role;
    n.generation = g;
    n.scale = scale;
    n.key = key;
    CGFloat w = self.metrics.boxSize.width * scale, h = self.metrics.boxSize.height * scale;
    if (g != 0) h = MAX(h, MIN(self.metrics.minBoxHeight, w * 0.6));
    [self setTextFlags:n fit:1];
    n.frame = CGRectMake(cx - w / 2, [self rowY:g] - h / 2, w, h);
    [_nodes addObject:n];
    return n;
}

- (void)addEdge:(NSArray<NSValue *> *)points scale:(CGFloat)scale
{
    MGTreeEdge *e = [[MGTreeEdge alloc] init];
    e.points = points;
    e.scale = scale;
    [_edges addObject:e];
}

#pragma mark Ancêtres

/// Largeur du sous-arbre des ancêtres d'une personne placée à la génération k (k ≥ 1).
- (CGFloat)ancestorWidth:(NSString *)handle k:(NSInteger)k
{
    CGFloat box = [self boxW:-k];
    if (k >= _G) return box;
    CGFloat parents = [self parentsWidth:handle k:k + 1];
    return MAX(box, parents);
}

/// Largeur du bloc des parents (placés à la génération k).
- (CGFloat)parentsWidth:(NSString *)child k:(NSInteger)k
{
    NSString *f = [_graph fatherOf:child], *m = [_graph motherOf:child];
    CGFloat wf = f ? [self ancestorWidth:f k:k] : 0, wm = m ? [self ancestorWidth:m k:k] : 0;
    return (f && m) ? wf + [self gap:-k] + wm : wf + wm;
}

/// Place les parents de `child` (génération k) dans [left, left + width] ; renvoie les centres.
- (void)placeParentsOf:(NSString *)child k:(NSInteger)k left:(CGFloat)left width:(CGFloat)width
                childTop:(CGPoint)childTop key:(NSString *)key
{
    NSString *f = [_graph fatherOf:child], *m = [_graph motherOf:child];
    if (!f && !m) return;
    CGFloat wf = f ? [self ancestorWidth:f k:k] : 0, wm = m ? [self ancestorWidth:m k:k] : 0;
    CGFloat block = (f && m) ? wf + [self gap:-k] + wm : wf + wm;
    CGFloat x = left + (width - block) / 2;
    NSMutableArray<NSNumber *> *centers = [NSMutableArray array];
    if (f) {
        [centers addObject:@([self placeAncestor:f k:k left:x width:wf key:[key stringByAppendingString:@"F"]])];
        x += wf + [self gap:-k];
    }
    if (m) [centers addObject:@([self placeAncestor:m k:k left:x width:wm key:[key stringByAppendingString:@"M"]])];

    // Liaison : haut de l'enfant → barre → bas de chaque parent.
    CGFloat parentBottom = [self rowY:-k] + [self boxH:-k] / 2;
    CGFloat busY = (childTop.y + parentBottom) / 2;
    CGFloat s = [self s:-k];
    [self addEdge:@[Pt(childTop.x, childTop.y), Pt(childTop.x, busY)] scale:s];
    CGFloat minX = MIN(childTop.x, centers.firstObject.doubleValue), maxX = MAX(childTop.x, centers.lastObject.doubleValue);
    if (maxX - minX > 0.5) [self addEdge:@[Pt(minX, busY), Pt(maxX, busY)] scale:s];
    for (NSNumber *c in centers) [self addEdge:@[Pt(c.doubleValue, busY), Pt(c.doubleValue, parentBottom)] scale:s];
}

- (CGFloat)placeAncestor:(NSString *)handle k:(NSInteger)k left:(CGFloat)left width:(CGFloat)width key:(NSString *)key
{
    CGFloat cx = left + width / 2;
    BOOL hasParents = [_graph hasParents:handle];
    if (k < _G && hasParents) {
        // Centré au-dessus de l'enfant, le bloc des parents centré dans la largeur allouée.
        CGFloat block = [self parentsWidth:handle k:k + 1];
        CGFloat x = left + (width - block) / 2;
        NSString *f = [_graph fatherOf:handle], *m = [_graph motherOf:handle];
        CGFloat wf = f ? [self ancestorWidth:f k:k + 1] : 0, wm = m ? [self ancestorWidth:m k:k + 1] : 0;
        CGFloat fc = x + wf / 2, mc = x + (f ? wf + [self gap:-(k + 1)] : 0) + wm / 2;
        cx = (f && m) ? (fc + mc) / 2 : (f ? fc : mc);
        // La case reste dans sa largeur allouée (ancêtres réduits déséquilibrés).
        CGFloat half = [self boxW:-k] / 2;
        cx = MIN(MAX(cx, left + half), left + width - half);
    }
    MGTreeNode *n = [self addNode:handle role:MGTreeNodeAncestor generation:-k centerX:cx scale:[self s:-k] key:key];
    n.hasOtherUnions = [_graph unionsOf:handle].count > 1;
    if (k < _G) {
        [self placeParentsOf:handle k:k + 1 left:left width:width
                    childTop:CGPointMake(cx, CGRectGetMinY(n.frame)) key:key];
    } else {
        n.hasHiddenAncestors = hasParents;
    }
    return cx;
}

#pragma mark Descendants

- (NSArray<NSString *> *)allChildrenOf:(NSString *)handle
{
    NSMutableArray *kids = [NSMutableArray array];
    for (MGGraphUnion *u in [_graph unionsOf:handle]) {
        for (NSString *c in u.childHandles) if (![kids containsObject:c]) [kids addObject:c];
    }
    return kids;
}

/// Enfants dessinés sous `handle` : un descendant atteint par deux chemins (deux descendants
/// mariés ensemble) n'est dessiné qu'une fois, sous le premier parent rencontré.
- (NSArray<NSString *> *)childrenOf:(NSString *)handle
{
    NSMutableArray *kids = [NSMutableArray array];
    for (NSString *c in [self allChildrenOf:handle]) if ([_owner[c] isEqualToString:handle]) [kids addObject:c];
    return kids;
}

- (NSArray<NSString *> *)ownChildren:(NSArray<NSString *> *)children of:(NSString *)handle
{
    NSMutableArray *kids = [NSMutableArray array];
    for (NSString *c in children) if ([_owner[c] isEqualToString:handle]) [kids addObject:c];
    return kids;
}

/// Parcours dans l'ordre de placement : le premier parent qui atteint un descendant le dessine.
- (void)assignOwnersFrom:(NSString *)handle k:(NSInteger)k seen:(NSMutableSet *)seen
{
    if (k >= _D) return;
    for (NSString *c in [self allChildrenOf:handle]) {
        if ([seen containsObject:c]) continue;
        [seen addObject:c];
        _owner[c] = handle;
        [self assignOwnersFrom:c k:k + 1 seen:seen];
    }
}

- (CGFloat)descendantWidth:(NSString *)handle k:(NSInteger)k
{
    CGFloat box = [self boxW:k];
    if (k >= _D) return box;
    return MAX(box, [self childrenWidth:[self childrenOf:handle] k:k + 1]);
}

/// Colonnes d'une rangée d'enfants : à la dernière génération affichée, la rangée passe à la
/// ligne pour tenir dans la largeur disponible (familles nombreuses).
- (NSUInteger)columnsFor:(NSUInteger)n k:(NSInteger)k
{
    if (k < _D || _wrapWidth <= 0 || n == 0 || [self shrinksDescendants]) return n;
    CGFloat w = [self boxW:k], g = [self gap:k];
    NSUInteger cols = (NSUInteger)MAX(1, floor((_wrapWidth + g) / (w + g)));
    return MIN(n, cols);
}

/// Pas vertical entre deux lignes d'une rangée repliée.
- (CGFloat)wrapStep:(NSInteger)k { return [self boxH:k] + self.metrics.verticalGap * [self s:k] * 0.95; }

- (CGFloat)childrenWidth:(NSArray<NSString *> *)children k:(NSInteger)k
{
    if (!children.count) return 0;
    NSUInteger cols = [self columnsFor:children.count k:k];
    if (cols < children.count) return cols * [self boxW:k] + (cols - 1) * [self gap:k];
    CGFloat w = 0;
    for (NSString *c in children) w += [self descendantWidth:c k:k];
    return w + [self gap:k] * (children.count - 1);
}

/// Place les enfants à partir de `left` ; renvoie les lignes (centres horizontaux de chaque ligne).
- (NSArray<NSArray<NSNumber *> *> *)placeChildren:(NSArray<NSString *> *)children k:(NSInteger)k left:(CGFloat)left key:(NSString *)key
{
    NSUInteger n = children.count, cols = [self columnsFor:n k:k];
    if (cols < n) {
        CGFloat w = [self boxW:k], g = [self gap:k];
        CGFloat blockW = cols * w + (cols - 1) * g;
        NSMutableArray *rows = [NSMutableArray array];
        for (NSUInteger i = 0; i < n; i++) {
            NSUInteger r = i / cols, c = i % cols;
            if (c == 0) [rows addObject:[NSMutableArray array]];
            NSUInteger inRow = MIN(cols, n - r * cols);
            CGFloat rowLeft = left + (blockW - (inRow * w + (inRow - 1) * g)) / 2;
            CGFloat cx = rowLeft + c * (w + g) + w / 2;
            [self placeDescendant:children[i] k:k left:cx - w / 2 width:w key:[NSString stringWithFormat:@"%@.%lu", key, (unsigned long)i]];
            MGTreeNode *node = _nodes.lastObject;   // feuille : aucune case ajoutée après elle
            node.frame = CGRectOffset(node.frame, 0, r * [self wrapStep:k]);
            [rows.lastObject addObject:@(cx)];
        }
        return rows;
    }
    NSMutableArray *centers = [NSMutableArray array];
    CGFloat x = left;
    NSUInteger i = 0;
    for (NSString *c in children) {
        CGFloat w = [self descendantWidth:c k:k];
        [centers addObject:@([self placeDescendant:c k:k left:x width:w key:[NSString stringWithFormat:@"%@.%lu", key, (unsigned long)i]])];
        x += w + [self gap:k];
        i++;
    }
    return @[centers];
}

/// Liaison : point d'attache (bas du parent ou du couple) → barre → haut de chaque enfant ;
/// pour une rangée repliée, un tronc à gauche dessert les lignes suivantes.
- (void)linkFrom:(CGPoint)anchor toChildren:(NSArray<NSArray<NSNumber *> *> *)rows k:(NSInteger)k
{
    [self linkFrom:anchor below:anchor.y toChildren:rows k:k];
}

/// `parentsBottom` : bas des cases des parents ; la barre passe à mi-chemin entre ce bas et le
/// haut des enfants (et non le long des cases quand le trait part du milieu du couple).
- (void)linkFrom:(CGPoint)anchor below:(CGFloat)parentsBottom toChildren:(NSArray<NSArray<NSNumber *> *> *)rows k:(NSInteger)k
{
    NSArray<NSNumber *> *centers = rows.firstObject;
    if (!centers.count) return;
    CGFloat childTop = [self rowY:k] - [self boxH:k] / 2;
    CGFloat busY = (MAX(anchor.y, parentsBottom) + childTop) / 2;
    CGFloat s = [self s:k];
    [self addEdge:@[Pt(anchor.x, anchor.y), Pt(anchor.x, busY)] scale:s];
    CGFloat minX = MIN(anchor.x, centers.firstObject.doubleValue), maxX = MAX(anchor.x, centers.lastObject.doubleValue);
    if (rows.count > 1) {
        CGFloat trunkX = INFINITY;
        for (NSArray<NSNumber *> *row in rows) trunkX = MIN(trunkX, row.firstObject.doubleValue);
        trunkX -= [self boxW:k] / 2 + [self gap:k] / 2;
        minX = MIN(minX, trunkX);
        CGFloat step = [self wrapStep:k];
        CGFloat lastBus = childTop + (rows.count - 1) * step - (step - [self boxH:k]) / 2;
        [self addEdge:@[Pt(trunkX, busY), Pt(trunkX, lastBus)] scale:s];
        for (NSUInteger r = 1; r < rows.count; r++) {
            CGFloat top = childTop + r * step, bus = top - (step - [self boxH:k]) / 2;
            [self addEdge:@[Pt(trunkX, bus), Pt(rows[r].lastObject.doubleValue, bus)] scale:s];
            for (NSNumber *c in rows[r]) [self addEdge:@[Pt(c.doubleValue, bus), Pt(c.doubleValue, top)] scale:s];
        }
    }
    if (maxX - minX > 0.5) [self addEdge:@[Pt(minX, busY), Pt(maxX, busY)] scale:s];
    for (NSNumber *c in centers) [self addEdge:@[Pt(c.doubleValue, busY), Pt(c.doubleValue, childTop)] scale:s];
}

- (CGFloat)placeDescendant:(NSString *)handle k:(NSInteger)k left:(CGFloat)left width:(CGFloat)width key:(NSString *)key
{
    CGFloat cx = left + width / 2;
    MGTreeNode *n = [self addNode:handle role:MGTreeNodeDescendant generation:k centerX:cx scale:[self s:k] key:key];
    n.hasOtherUnions = [_graph unionsOf:handle].count > 1;
    NSArray *kids = [self childrenOf:handle];
    if (k < _D) {
        for (NSString *c in [self allChildrenOf:handle]) {
            if (_owner[c] && ![_owner[c] isEqualToString:handle]) [_sharedLinks addObject:@[n, c]];
        }
    }
    if (k < _D && kids.count) {
        CGFloat cw = [self childrenWidth:kids k:k + 1];
        NSArray *centers = [self placeChildren:kids k:k + 1 left:cx - cw / 2 key:key];
        [self linkFrom:CGPointMake(cx, CGRectGetMaxY(n.frame)) toChildren:centers k:k + 1];
    } else {
        n.hasHiddenDescendants = [self allChildrenOf:handle].count > 0 && k >= _D;
    }
    return cx;
}

#pragma mark Disposition

- (MGTreeLayoutResult *)layoutForRoot:(NSString *)handle ancestors:(NSInteger)ancestors descendants:(NSInteger)descendants
{
    _G = MAX(0, MIN(ancestors, self.metrics.maxGenerations));
    _D = MAX(0, MIN(descendants, self.metrics.maxGenerations));
    _nodes = [NSMutableArray array];
    _edges = [NSMutableArray array];
    _owner = [NSMutableDictionary dictionary];
    _sharedLinks = [NSMutableArray array];
    [self assignOwnersFrom:handle k:0 seen:[NSMutableSet setWithObject:handle]];
    [self computeAncestorScalesFor:handle];
    [self computeDescendantScalesFor:handle];
    [self computeRows];

    MGTreeLayoutResult *result = [[MGTreeLayoutResult alloc] init];
    result.ancestorGenerations = _G;
    result.descendantGenerations = _D;
    if (![_graph personWithHandle:handle]) {
        result.nodes = @[];
        result.edges = @[];
        result.bounds = CGRectZero;
        result.fitScale = 1;
        return result;
    }

    // Rangée 0 : la personne, ses conjoints alternativement à droite et à gauche.
    MGTreeNode *root = [self addNode:handle role:MGTreeNodeRoot generation:0 centerX:0 scale:1 key:@"R"];
    NSArray<MGGraphUnion *> *unions = [_graph unionsOf:handle];
    root.hasOtherUnions = NO;
    CGFloat spouseScale = MIN(1, self.metrics.ratio + 0.15);
    CGFloat spouseW = self.metrics.boxSize.width * spouseScale;
    CGFloat gap0 = self.metrics.horizontalGap * 1.6;
    CGFloat rightEdge = CGRectGetMaxX(root.frame), leftEdge = CGRectGetMinX(root.frame);
    NSMutableArray<NSDictionary *> *anchors = [NSMutableArray array];   // union → point d'attache des enfants
    // Ordre père / mère : le conjoint d'une femme se place à sa gauche, celui d'un homme à sa droite ;
    // les unions suivantes alternent de l'autre côté.
    BOOL firstRight = [_graph personWithHandle:handle].gender != MGGenderFemale;
    NSUInteger side = 0;
    for (NSUInteger i = 0; i < unions.count; i++) {
        MGGraphUnion *u = unions[i];
        CGFloat anchorX = 0;
        if (u.spouseHandle) {
            BOOL right = ((side++ % 2) == 0) == firstRight;
            CGFloat cx = right ? rightEdge + gap0 + spouseW / 2 : leftEdge - gap0 - spouseW / 2;
            MGTreeNode *sp = [self addNode:u.spouseHandle role:MGTreeNodeSpouse generation:0 centerX:cx scale:spouseScale
                                       key:[NSString stringWithFormat:@"S%lu", (unsigned long)i]];
            sp.hasOtherUnions = [_graph unionsOf:u.spouseHandle].count > 1;
            // Trait d'union entre les conjoints (au milieu des cases).
            CGFloat from = right ? rightEdge : CGRectGetMaxX(sp.frame), to = right ? CGRectGetMinX(sp.frame) : leftEdge;
            [self addEdge:@[Pt(from, 0), Pt(to, 0)] scale:1];
            anchorX = (from + to) / 2;
            if (right) rightEdge = CGRectGetMaxX(sp.frame); else leftEdge = CGRectGetMinX(sp.frame);
        }
        [anchors addObject:@{@"x": @(anchorX), @"union": u, @"index": @(i), @"spouse": @(u.spouseHandle != nil)}];
    }

    // Enfants, regroupés par union, de gauche à droite selon la position des conjoints.
    if (_D >= 1) {
        NSArray *sorted = [anchors sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"x"] compare:b[@"x"]];
        }];
        CGFloat unionGap = [self gap:1] * 2.5;
        NSMutableArray *blocks = [NSMutableArray array];
        CGFloat total = 0;
        for (NSDictionary *a in sorted) {
            MGGraphUnion *u = a[@"union"];
            NSArray *kids = [self ownChildren:u.childHandles of:handle];
            if (!kids.count) continue;
            CGFloat w = [self childrenWidth:kids k:1];
            [blocks addObject:@{@"a": a, @"w": @(w), @"kids": kids}];
            total += w;
        }
        if (blocks.count) {
            total += unionGap * (blocks.count - 1);
            CGFloat first = [blocks.firstObject[@"a"][@"x"] doubleValue], last = [blocks.lastObject[@"a"][@"x"] doubleValue];
            CGFloat x = (first + last) / 2 - total / 2;
            for (NSDictionary *b in blocks) {
                NSDictionary *a = b[@"a"];
                MGGraphUnion *u = a[@"union"];
                NSString *key = [NSString stringWithFormat:@"D%@", a[@"index"]];
                NSArray *centers = [self placeChildren:b[@"kids"] k:1 left:x key:key];
                CGFloat anchorY = [a[@"spouse"] boolValue] ? 0 : CGRectGetMaxY(root.frame);
                [self linkFrom:CGPointMake([a[@"x"] doubleValue], anchorY) below:CGRectGetMaxY(root.frame) toChildren:centers k:1];
                x += [b[@"w"] doubleValue] + unionGap;
            }
        }
    } else {
        root.hasHiddenDescendants = [_graph hasChildren:handle];
    }

    // Enfants communs de deux descendants : liaison en pointillé depuis le second parent.
    for (NSArray *link in _sharedLinks) {
        MGTreeNode *parent = link[0], *child = nil;
        for (MGTreeNode *m in _nodes) if (m.role == MGTreeNodeDescendant && [m.handle isEqualToString:link[1]]) { child = m; break; }
        if (!child) continue;
        CGFloat px = CGRectGetMidX(parent.frame), py = CGRectGetMaxY(parent.frame);
        CGFloat cx = CGRectGetMidX(child.frame), cy = CGRectGetMinY(child.frame);
        CGFloat busY = py + (cy - py) * 0.62;
        if (cy <= py) busY = py + self.metrics.verticalGap * parent.scale * 0.3;
        [self addEdge:@[Pt(px, py), Pt(px, busY), Pt(cx, busY), Pt(cx, cy)] scale:child.scale];
        _edges.lastObject.shared = YES;
    }

    // Ancêtres : bloc des parents centré au-dessus de la personne.
    if (_G >= 1) {
        CGFloat block = [self parentsWidth:handle k:1];
        [self placeParentsOf:handle k:1 left:-block / 2 width:block childTop:CGPointMake(0, CGRectGetMinY(root.frame)) key:@"A"];
    } else {
        root.hasHiddenAncestors = [_graph hasParents:handle];
    }

    CGRect bounds = CGRectNull;
    for (MGTreeNode *n in _nodes) {
        CGRect r = n.frame;
        // Place des repères « … » au-dessus / au-dessous.
        CGFloat marker = 14 * n.scale;
        if (n.hasHiddenAncestors) {
            r.origin.y -= marker;
            r.size.height += marker;
        }
        if (n.hasHiddenDescendants) r.size.height += marker;
        bounds = CGRectUnion(bounds, r);
    }
    result.nodes = _nodes;
    result.edges = _edges;
    result.bounds = bounds;
    result.fitScale = 1;
    return result;
}

- (CGFloat)fitScaleOf:(MGTreeLayoutResult *)r inSize:(CGSize)size
{
    if (r.bounds.size.width <= 0 || r.bounds.size.height <= 0) return 1;
    return MIN(1, MIN(size.width / r.bounds.size.width, size.height / r.bounds.size.height));
}

- (BOOL)isReadable:(MGTreeLayoutResult *)r
{
    CGFloat fit = r.fitScale ?: 1;
    for (MGTreeNode *n in r.nodes) {
        // Les enfants gardent leur texte complet : on ne les sacrifie pas aux petits-enfants.
        BOOL boxOnly = n.role == MGTreeNodeAncestor
            || (n.role == MGTreeNodeDescendant && r.descendantGenerations >= 2 && n.generation >= 2);
        if (boxOnly) {
            if (n.frame.size.width * fit < self.metrics.minBoxWidth - 0.01) return NO;
        } else if (self.metrics.fontSize * n.scale * fit < self.metrics.minFontSize - 0.01) {
            return NO;
        }
    }
    return YES;
}

- (MGTreeLayoutResult *)layoutForRoot:(NSString *)handle ancestors:(NSInteger)ancestors descendants:(NSInteger)descendants
                          fittingSize:(CGSize)available
{
    _wrapWidth = available.width;
    MGTreeLayoutResult *r = [self layoutForRoot:handle ancestors:ancestors descendants:descendants];
    _wrapWidth = 0;
    r.fitScale = [self fitScaleOf:r inSize:available];
    // Texte seulement s'il reste lisible à l'écran.
    for (MGTreeNode *n in r.nodes) [self setTextFlags:n fit:r.fitScale];
    return r;
}

static BOOL AnyNode(MGTreeLayoutResult *r, BOOL ancestors)
{
    for (MGTreeNode *n in r.nodes) if (ancestors ? n.hasHiddenAncestors : n.hasHiddenDescendants) return YES;
    return NO;
}

- (MGTreeLayoutResult *)layoutForRoot:(NSString *)handle fittingSize:(CGSize)available
{
    NSInteger G = 0, D = 0;
    MGTreeLayoutResult *best = [self layoutForRoot:handle ancestors:0 descendants:0 fittingSize:available];
    NSInteger max = self.metrics.maxGenerations;
    BOOL changed = YES;
    while (changed) {
        changed = NO;
        // Une génération de plus du côté qui en a, ancêtres d'abord.
        for (int side = 0; side < 2; side++) {
            BOOL up = side == 0;
            NSInteger current = up ? G : D;
            if (current >= max || !AnyNode(best, up)) continue;
            MGTreeLayoutResult *cand = [self layoutForRoot:handle ancestors:G + (up ? 1 : 0) descendants:D + (up ? 0 : 1)
                                               fittingSize:available];
            // Parents et enfants toujours montrés s'ils existent.
            if (current == 0 || [self isReadable:cand]) {
                best = cand;
                if (up) G++; else D++;
                changed = YES;
            }
        }
    }
    return best;
}

@end
