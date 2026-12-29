//
//  MGMapRegions.m
//  McGenCore
//

#import "MGMapRegions.h"
#import "MGGrampsDatabase.h"
#import "MGPlaceLocator.h"

const MGGeoBox MGGeoBoxWorld = {-60, 75, -180, 180};

BOOL MGGeoBoxContains(MGGeoBox b, CLLocationCoordinate2D c)
{
    return c.latitude >= b.minLatitude && c.latitude <= b.maxLatitude && c.longitude >= b.minLongitude && c.longitude <= b.maxLongitude;
}

BOOL MGGeoBoxEqual(MGGeoBox a, MGGeoBox b)
{
    return a.minLatitude == b.minLatitude && a.maxLatitude == b.maxLatitude && a.minLongitude == b.minLongitude && a.maxLongitude == b.maxLongitude;
}

static BOOL BoxIsEmpty(MGGeoBox b) { return b.maxLatitude <= b.minLatitude || b.maxLongitude <= b.minLongitude; }

static MGGeoBox BoxUnion(MGGeoBox a, MGGeoBox b)
{
    return (MGGeoBox){MIN(a.minLatitude, b.minLatitude), MAX(a.maxLatitude, b.maxLatitude),
                      MIN(a.minLongitude, b.minLongitude), MAX(a.maxLongitude, b.maxLongitude)};
}

/// Surface approchée (degrés², longitude corrigée de la latitude moyenne).
static double BoxArea(MGGeoBox b)
{
    double midLat = (b.minLatitude + b.maxLatitude) / 2 * M_PI / 180;
    return (b.maxLatitude - b.minLatitude) * (b.maxLongitude - b.minLongitude) * MAX(cos(midLat), 0.1);
}

/// Marge de 12 %, étendue minimale de 1,5°, puis proportions de la carte (largeur / hauteur,
/// longitude corrigée de la latitude) ; bornée au monde.
static MGGeoBox Fit(MGGeoBox b, CGFloat aspect)
{
    double lat0 = b.minLatitude, lat1 = b.maxLatitude, lon0 = b.minLongitude, lon1 = b.maxLongitude;
    double dLat = MAX(lat1 - lat0, 1.5), dLon = MAX(lon1 - lon0, 1.5);
    double cLat = (lat0 + lat1) / 2, cLon = (lon0 + lon1) / 2;
    dLat *= 1.24; dLon *= 1.24;
    double k = MAX(cos(cLat * M_PI / 180), 0.2);   // 1° de longitude = k × 1° de latitude
    if (aspect > 0) {
        if (dLon * k / dLat < aspect) dLon = dLat * aspect / k;
        else dLat = dLon * k / aspect;
    }
    MGGeoBox r = {cLat - dLat / 2, cLat + dLat / 2, cLon - dLon / 2, cLon + dLon / 2};
    r.minLatitude = MAX(r.minLatitude, -85); r.maxLatitude = MIN(r.maxLatitude, 85);
    r.minLongitude = MAX(r.minLongitude, -180); r.maxLongitude = MIN(r.maxLongitude, 180);
    return r;
}

@implementation MGMapRegions {
    __weak MGGrampsDatabase *_database;
    MGPlaceLocator *_locator;
    NSArray<NSValue *> *_points;      // CLLocationCoordinate2D, un par événement
    NSMutableArray<NSValue *> *_regions;   // MGGeoBox
}

- (instancetype)initWithCoordinates:(NSArray<NSValue *> *)coordinates
{
    self = [super init];
    if (self) {
        _points = [coordinates copy];
        [self computeRegions];
    }
    return self;
}

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database locator:(MGPlaceLocator *)locator
{
    self = [self initWithCoordinates:@[]];
    if (self) {
        _database = database;
        _locator = locator;
        [self rebuild];
    }
    return self;
}

- (void)rebuild
{
    if (_database) {
        NSMutableArray *points = [NSMutableArray array];
        [_database enumerateObjectsOfKind:MGObjectKindEvent usingBlock:^(MGEvent *e, BOOL *stop) {
            MGPlaceLocation *loc = e.placeHandle ? [self->_locator locationOfPlace:e.placeHandle] : nil;
            if (!loc) return;
            CLLocationCoordinate2D c = loc.coordinate;
            [points addObject:[NSValue valueWithBytes:&c objCType:@encode(CLLocationCoordinate2D)]];
        }];
        _points = points;
    }
    [self computeRegions];
}

static CLLocationCoordinate2D Coord(NSValue *v)
{
    CLLocationCoordinate2D c;
    [v getValue:&c];
    return c;
}

static NSString *CellKey(long i, long j) { return [NSString stringWithFormat:@"%ld,%ld", i, j]; }

- (void)computeRegions
{
    _regions = [NSMutableArray array];
    if (!_points.count) return;
    // 1. Grille de 2° : points par case.
    NSMutableDictionary<NSString *, NSMutableArray<NSValue *> *> *cells = [NSMutableDictionary dictionary];
    for (NSValue *v in _points) {
        CLLocationCoordinate2D c = Coord(v);
        NSString *k = CellKey((long)floor(c.latitude / 2), (long)floor(c.longitude / 2));
        if (!cells[k]) cells[k] = [NSMutableArray array];
        [cells[k] addObject:v];
    }
    // 2. Régions : cases voisines (8-connexité) assez peuplées.
    NSUInteger threshold = MAX(3, _points.count / 100);
    NSMutableSet *visited = [NSMutableSet set];
    NSMutableArray<NSArray<NSValue *> *> *clusters = [NSMutableArray array];
    for (NSString *start in cells) {
        if ([visited containsObject:start] || cells[start].count < threshold) continue;
        NSMutableArray *stack = [NSMutableArray arrayWithObject:start], *members = [NSMutableArray array];
        [visited addObject:start];
        while (stack.count) {
            NSString *k = stack.lastObject;
            [stack removeLastObject];
            [members addObjectsFromArray:cells[k]];
            NSArray *ij = [k componentsSeparatedByString:@","];
            long i = [ij[0] integerValue], j = [ij[1] integerValue];
            for (long di = -1; di <= 1; di++) for (long dj = -1; dj <= 1; dj++) {
                NSString *n = CellKey(i + di, j + dj);
                if ([visited containsObject:n] || cells[n].count < threshold) continue;
                [visited addObject:n];
                [stack addObject:n];
            }
        }
        [clusters addObject:members];
    }
    [clusters sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [@(b.count) compare:@(a.count)]; }];
    // 3. Cadre robuste de chaque région : 5 % des points extrêmes écartés de chaque côté.
    for (NSArray<NSValue *> *members in clusters) {
        NSMutableArray *lats = [NSMutableArray array], *lons = [NSMutableArray array];
        for (NSValue *v in members) {
            CLLocationCoordinate2D c = Coord(v);
            [lats addObject:@(c.latitude)];
            [lons addObject:@(c.longitude)];
        }
        [lats sortUsingSelector:@selector(compare:)];
        [lons sortUsingSelector:@selector(compare:)];
        NSUInteger n = lats.count, lo = (NSUInteger)floor(n * 0.05), hi = n - 1 - lo;
        MGGeoBox b = {[lats[lo] doubleValue], [lats[hi] doubleValue], [lons[lo] doubleValue], [lons[hi] doubleValue]};
        [_regions addObject:[NSValue valueWithBytes:&b objCType:@encode(MGGeoBox)]];
    }
}

- (NSUInteger)regionCount { return _regions.count; }

- (MGGeoBox)boxOfRegion:(NSUInteger)index
{
    MGGeoBox b;
    [_regions[index] getValue:&b];
    return b;
}

/// Zones possibles : (masque des régions, cadre ajusté), triées par surface.
- (NSArray<NSArray *> *)candidatesWithAspect:(CGFloat)aspect
{
    NSUInteger n = MIN(_regions.count, 6);
    NSMutableArray *list = [NSMutableArray array];
    for (NSUInteger mask = 1; mask < (1u << n); mask++) {
        MGGeoBox u = {0, 0, 0, 0};
        BOOL first = YES;
        for (NSUInteger i = 0; i < n; i++) {
            if (!(mask & (1u << i))) continue;
            MGGeoBox b = [self boxOfRegion:i];
            u = first ? b : BoxUnion(u, b);
            first = NO;
        }
        MGGeoBox fitted = Fit(u, aspect);
        [list addObject:@[@(mask), [NSValue valueWithBytes:&fitted objCType:@encode(MGGeoBox)]]];
    }
    [list sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
        MGGeoBox x, y;
        [a[1] getValue:&x];
        [b[1] getValue:&y];
        return [@(BoxArea(x)) compare:@(BoxArea(y))];
    }];
    return list;
}

- (NSArray<NSValue *> *)candidateBoxesWithAspect:(CGFloat)aspect
{
    NSMutableArray *boxes = [NSMutableArray array];
    for (NSArray *c in [self candidatesWithAspect:aspect]) [boxes addObject:c[1]];
    return boxes;
}

- (MGGeoBox)boxForCoordinates:(NSArray<NSValue *> *)coordinates current:(MGGeoBox)current aspect:(CGFloat)aspect
{
    BOOL (^containsAll)(MGGeoBox) = ^BOOL(MGGeoBox b) {
        for (NSValue *v in coordinates) if (!MGGeoBoxContains(b, Coord(v))) return NO;
        return YES;
    };
    NSArray<NSArray *> *candidates = [self candidatesWithAspect:aspect];
    if (!coordinates.count) {
        if (!BoxIsEmpty(current)) return current;
        MGGeoBox b = MGGeoBoxWorld;
        if (candidates.count) [candidates.firstObject[1] getValue:&b];
        return b;
    }
    if (!BoxIsEmpty(current) && containsAll(current)) return current;   // pas de saut inutile
    // Régions où la personne a au moins un lieu : une union n'est retenue que si chacune de ses
    // régions est ainsi « visitée » (sinon l'union d'une région lointaine pourrait couvrir par
    // hasard un lieu isolé).
    NSUInteger visited = 0;
    for (NSUInteger i = 0; i < MIN(_regions.count, 6); i++) {
        MGGeoBox r = Fit([self boxOfRegion:i], aspect);
        for (NSValue *v in coordinates) if (MGGeoBoxContains(r, Coord(v))) { visited |= (1u << i); break; }
    }
    for (NSArray *c in candidates) {
        NSUInteger mask = [c[0] unsignedIntegerValue];
        if ((mask & visited) != mask) continue;
        MGGeoBox b;
        [c[1] getValue:&b];
        if (containsAll(b)) return b;
    }
    // Aucune région ne contient tous les lieux (lieu isolé) : la région qui en contient le plus,
    // élargie juste assez pour les contenir tous.
    double lat0 = 90, lat1 = -90, lon0 = 180, lon1 = -180;
    for (NSValue *v in coordinates) {
        CLLocationCoordinate2D c = Coord(v);
        lat0 = MIN(lat0, c.latitude); lat1 = MAX(lat1, c.latitude);
        lon0 = MIN(lon0, c.longitude); lon1 = MAX(lon1, c.longitude);
    }
    MGGeoBox own = {lat0, lat1, lon0, lon1};
    NSUInteger bestCount = 0;
    MGGeoBox bestRegion = own;
    for (NSUInteger i = 0; i < _regions.count; i++) {
        MGGeoBox r = Fit([self boxOfRegion:i], aspect);
        NSUInteger count = 0;
        for (NSValue *v in coordinates) if (MGGeoBoxContains(r, Coord(v))) count++;
        if (count > bestCount) { bestCount = count; bestRegion = [self boxOfRegion:i]; }
    }
    return Fit(BoxUnion(bestRegion, own), aspect);
}

@end
