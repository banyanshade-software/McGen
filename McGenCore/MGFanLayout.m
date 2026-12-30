//
//  MGFanLayout.m
//  McGenCore
//

#import "MGFanLayout.h"

@implementation MGFanMetrics
+ (instancetype)defaultMetrics
{
    MGFanMetrics *m = [[MGFanMetrics alloc] init];
    m.ringRatio = 0.86;
    m.rootRatio = 0.9;
    m.minArc = 1.2;
    m.minRingWidth = 4;
    m.maxGenerations = 16;
    return m;
}
@end

@interface MGFanSector ()
@property (nonatomic, readwrite) NSString *handle;
@property (nonatomic, readwrite) NSInteger generation;
@property (nonatomic, readwrite) NSString *key;
@property (nonatomic, readwrite) CGFloat startAngle;
@property (nonatomic, readwrite) CGFloat endAngle;
@property (nonatomic, readwrite) CGFloat innerRadius;
@property (nonatomic, readwrite) CGFloat outerRadius;
@property (nonatomic, readwrite) BOOL hasHiddenAncestors;
@end

@implementation MGFanSector
- (CGFloat)arcLength { return (self.endAngle - self.startAngle) * (self.innerRadius + self.outerRadius) / 2; }
- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %@ g%ld %.3f…%.3f r%.1f…%.1f>", self.key, self.handle, (long)self.generation,
            self.startAngle, self.endAngle, self.innerRadius, self.outerRadius];
}
@end

@interface MGFanLayoutResult ()
@property (nonatomic, readwrite) NSString *rootHandle;
@property (nonatomic, readwrite) CGFloat rootRadius;
@property (nonatomic, readwrite) NSInteger generations;
@property (nonatomic, readwrite) NSArray<MGFanSector *> *sectors;
@property (nonatomic, strong) NSArray<NSNumber *> *radii;   // radii[g] = rayon extérieur de l'anneau g ; radii[0] = disque central
@end

@implementation MGFanLayoutResult
- (CGFloat)outerRadius { return self.radii.lastObject.doubleValue; }
- (CGFloat)innerRadiusOfGeneration:(NSInteger)g { return g >= 1 && g <= self.generations ? self.radii[g - 1].doubleValue : 0; }
- (CGFloat)outerRadiusOfGeneration:(NSInteger)g { return g >= 1 && g <= self.generations ? self.radii[g].doubleValue : 0; }
- (MGFanSector *)sectorWithKey:(NSString *)key
{
    for (MGFanSector *s in self.sectors) if ([s.key isEqualToString:key]) return s;
    return nil;
}
- (MGFanSector *)sectorAtPoint:(CGPoint)p
{
    CGFloat r = hypot(p.x, p.y);
    if (r <= self.rootRadius) return nil;
    // Angle depuis le haut, sens horaire (y vers le bas : le haut est y négatif).
    CGFloat a = atan2(p.x, -p.y);
    for (MGFanSector *s in self.sectors) {
        if (r >= s.innerRadius && r < s.outerRadius && a >= s.startAngle && a < s.endAngle) return s;
    }
    return nil;
}
@end

@implementation MGFanLayout {
    MGFamilyGraph *_graph;
}

- (instancetype)initWithGraph:(MGFamilyGraph *)graph metrics:(MGFanMetrics *)metrics
{
    self = [super init];
    if (self) {
        _graph = graph;
        _metrics = metrics;
    }
    return self;
}

- (NSInteger)knownDepthOf:(NSString *)handle
{
    NSArray *level = @[handle];
    NSInteger d = 0;
    while (level.count && d < self.metrics.maxGenerations) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSString *h in level) {
            NSString *f = [_graph fatherOf:h], *m = [_graph motherOf:h];
            if (f) [next addObject:f];
            if (m) [next addObject:m];
        }
        if (!next.count) break;
        d++;
        level = next;
    }
    return d;
}

/// Rayons des anneaux : disque central = rootRatio × w, anneau g de largeur w × q^(g−1), le tout
/// dans `radius`.
- (NSArray<NSNumber *> *)radiiForGenerations:(NSInteger)G radius:(CGFloat)radius
{
    CGFloat q = self.metrics.ringRatio;
    CGFloat sum = 0;
    for (NSInteger g = 0; g < G; g++) sum += pow(q, g);
    CGFloat w = radius / (self.metrics.rootRatio + sum);
    NSMutableArray *radii = [NSMutableArray arrayWithObject:@(self.metrics.rootRatio * w)];
    CGFloat r = self.metrics.rootRatio * w;
    for (NSInteger g = 0; g < G; g++) {
        r += w * pow(q, g);
        [radii addObject:@(r)];
    }
    return radii;
}

- (MGFanLayoutResult *)layoutForRoot:(NSString *)handle generations:(NSInteger)generations radius:(CGFloat)radius
{
    NSInteger G = MAX(0, MIN(generations, self.metrics.maxGenerations));
    MGFanLayoutResult *result = [[MGFanLayoutResult alloc] init];
    result.rootHandle = handle;
    result.generations = G;
    NSArray<NSNumber *> *radii = G ? [self radiiForGenerations:G radius:radius] : @[@(radius)];
    result.radii = radii;
    result.rootRadius = radii[0].doubleValue;
    NSMutableArray *sectors = [NSMutableArray array];
    // Parcours en largeur : (personne, clé, angle de début, angle de fin).
    NSMutableArray *level = [NSMutableArray arrayWithObject:@[handle, @"", @(-M_PI), @(M_PI)]];
    for (NSInteger g = 1; g <= G; g++) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSArray *item in level) {
            NSString *child = item[0], *key = item[1];
            CGFloat a0 = [item[2] doubleValue], a1 = [item[3] doubleValue], mid = (a0 + a1) / 2;
            NSString *f = [_graph fatherOf:child], *m = [_graph motherOf:child];
            for (int i = 0; i < 2; i++) {
                NSString *p = i == 0 ? f : m;
                if (!p) continue;
                MGFanSector *s = [[MGFanSector alloc] init];
                s.handle = p;
                s.generation = g;
                s.key = [key stringByAppendingString:i == 0 ? @"F" : @"M"];
                s.startAngle = i == 0 ? a0 : mid;
                s.endAngle = i == 0 ? mid : a1;
                s.innerRadius = radii[g - 1].doubleValue;
                s.outerRadius = radii[g].doubleValue;
                s.hasHiddenAncestors = g == G && [_graph hasParents:p];
                [sectors addObject:s];
                [next addObject:@[p, s.key, @(s.startAngle), @(s.endAngle)]];
            }
        }
        level = next;
    }
    result.sectors = sectors;
    return result;
}

#pragma mark Descendants

static NSInteger WeightOf(NSString *key, NSDictionary<NSString *, NSArray *> *kids, NSMutableDictionary<NSString *, NSNumber *> *weight)
{
    if (weight[key]) return weight[key].integerValue;
    NSInteger sum = 0;
    for (NSString *k in kids[key]) sum += WeightOf(k, kids, weight);
    weight[key] = @(MAX(1, sum));
    return MAX(1, sum);
}

- (NSArray<NSString *> *)childrenOf:(NSString *)handle
{
    NSMutableArray *children = [NSMutableArray array];
    for (MGGraphUnion *u in [_graph unionsOf:handle])
        for (NSString *c in u.childHandles) if (![children containsObject:c]) [children addObject:c];
    return children;
}

- (NSInteger)knownDescendantDepthOf:(NSString *)handle
{
    NSMutableSet *seen = [NSMutableSet setWithObject:handle];
    NSArray *level = @[handle];
    NSInteger d = 0;
    while (level.count && d < self.metrics.maxGenerations) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSString *h in level)
            for (NSString *c in [self childrenOf:h]) if (![seen containsObject:c]) { [seen addObject:c]; [next addObject:c]; }
        if (!next.count) break;
        d++;
        level = next;
    }
    return d;
}

- (MGFanLayoutResult *)descendantLayoutForRoot:(NSString *)handle generations:(NSInteger)generations radius:(CGFloat)radius
{
    NSInteger G = MAX(0, MIN(generations, self.metrics.maxGenerations));
    MGFanLayoutResult *result = [[MGFanLayoutResult alloc] init];
    result.rootHandle = handle;
    result.generations = G;
    NSArray<NSNumber *> *radii = G ? [self radiiForGenerations:G radius:radius] : @[@(radius)];
    result.radii = radii;
    result.rootRadius = radii[0].doubleValue;

    // Arbre des descendants affichés (chaque personne une seule fois, au premier passage en largeur).
    NSMutableSet *placed = [NSMutableSet setWithObject:handle];
    NSMutableDictionary<NSString *, NSArray *> *kids = [NSMutableDictionary dictionary];   // clé → @[clé enfant…]
    NSMutableDictionary<NSString *, NSString *> *who = [NSMutableDictionary dictionaryWithObject:handle forKey:@"D"];
    NSMutableArray *level = [NSMutableArray arrayWithObject:@"D"];
    for (NSInteger g = 1; g <= G; g++) {
        NSMutableArray *next = [NSMutableArray array];
        for (NSString *key in level) {
            NSMutableArray *ck = [NSMutableArray array];
            NSInteger i = 0;
            for (NSString *c in [self childrenOf:who[key]]) {
                if ([placed containsObject:c]) continue;
                [placed addObject:c];
                NSString *k = [key isEqualToString:@"D"] ? [NSString stringWithFormat:@"D%ld", (long)i] : [NSString stringWithFormat:@"%@.%ld", key, (long)i];
                i++;
                who[k] = c;
                [ck addObject:k];
                [next addObject:k];
            }
            kids[key] = ck;
        }
        level = next;
    }
    // Poids : nombre de feuilles affichées (1 pour une personne sans enfant affiché).
    NSMutableDictionary<NSString *, NSNumber *> *weight = [NSMutableDictionary dictionary];
    WeightOf(@"D", kids, weight);
    NSMutableArray *sectors = [NSMutableArray array];
    NSMutableArray *queue = [NSMutableArray arrayWithObject:@[@"D", @(-M_PI), @(M_PI), @0]];
    for (NSUInteger qi = 0; qi < queue.count; qi++) {
        NSArray *item = queue[qi];
        NSString *key = item[0];
        CGFloat a0 = [item[1] doubleValue], a1 = [item[2] doubleValue];
        NSInteger g = [item[3] integerValue];
        NSInteger total = 0;
        for (NSString *k in kids[key]) total += weight[k].integerValue;
        CGFloat a = a0;
        for (NSString *k in kids[key]) {
            CGFloat span = (a1 - a0) * weight[k].doubleValue / MAX(1, total);
            MGFanSector *s = [[MGFanSector alloc] init];
            s.handle = who[k];
            s.generation = g + 1;
            s.key = k;
            s.startAngle = a;
            s.endAngle = a + span;
            s.innerRadius = radii[g].doubleValue;
            s.outerRadius = radii[g + 1].doubleValue;
            BOOL more = NO;
            if (g + 1 == G) for (NSString *c in [self childrenOf:s.handle]) if (![placed containsObject:c]) { more = YES; break; }
            s.hasHiddenAncestors = more;
            [sectors addObject:s];
            [queue addObject:@[k, @(s.startAngle), @(s.endAngle), @(g + 1)]];
            a += span;
        }
    }
    result.sectors = sectors;
    return result;
}

- (MGFanLayoutResult *)descendantLayoutForRoot:(NSString *)handle fittingRadius:(CGFloat)radius
{
    NSInteger depth = [self knownDescendantDepthOf:handle];
    MGFanLayoutResult *best = [self descendantLayoutForRoot:handle generations:MIN(depth, 1) radius:radius];
    for (NSInteger g = 2; g <= depth; g++) {
        MGFanLayoutResult *cand = [self descendantLayoutForRoot:handle generations:g radius:radius];
        CGFloat inner = [cand innerRadiusOfGeneration:g], outer = [cand outerRadiusOfGeneration:g];
        BOOL ok = outer - inner >= self.metrics.minRingWidth - 0.01;
        for (MGFanSector *s in cand.sectors) if (s.generation == g && s.arcLength < self.metrics.minArc - 0.01) { ok = NO; break; }
        if (!ok) break;
        best = cand;
    }
    return best;
}

/// Tous les secteurs de la dernière génération sont visibles (arc et épaisseur minimales).
- (BOOL)isVisible:(MGFanLayoutResult *)r
{
    if (r.generations == 0) return YES;
    CGFloat inner = [r innerRadiusOfGeneration:r.generations], outer = [r outerRadiusOfGeneration:r.generations];
    if (outer - inner < self.metrics.minRingWidth - 0.01) return NO;
    CGFloat arc = 2 * M_PI / pow(2, r.generations) * (inner + outer) / 2;
    return arc >= self.metrics.minArc - 0.01;
}

- (MGFanLayoutResult *)layoutForRoot:(NSString *)handle fittingRadius:(CGFloat)radius
{
    NSInteger depth = [self knownDepthOf:handle];
    MGFanLayoutResult *best = [self layoutForRoot:handle generations:MIN(depth, 1) radius:radius];
    for (NSInteger g = 2; g <= depth; g++) {
        MGFanLayoutResult *cand = [self layoutForRoot:handle generations:g radius:radius];
        if (![self isVisible:cand]) break;
        best = cand;
    }
    return best;
}

@end
