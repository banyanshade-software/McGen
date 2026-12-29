//
//  MGPlaceLocator.m
//  McGenCore
//

#import "MGPlaceLocator.h"
#import "MGGrampsDatabase.h"

@interface MGPlaceLocation ()
@property (nonatomic, readwrite) NSString *placeHandle;
@property (nonatomic, readwrite) CLLocationCoordinate2D coordinate;
@property (nonatomic, readwrite) BOOL approximate;
@end

@implementation MGPlaceLocation
@end

#pragma mark - Conversion (port de gramps/gen/utils/place.py)

/// float() de Python : nombre décimal entouré d'espaces éventuels (pas de virgule décimale).
static BOOL PyFloat(NSString *s, double *out)
{
    NSString *t = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!t.length) return NO;
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:@"^[+-]?(\\d+(\\.\\d*)?|\\.\\d+)([eE][+-]?\\d+)?$" options:0 error:NULL];
    });
    if (![re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)]) return NO;
    *out = t.doubleValue;
    return YES;
}

/// int() de Python : entier entouré d'espaces éventuels.
static BOOL PyInt(NSString *s, long *out)
{
    NSString *t = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ re = [NSRegularExpression regularExpressionWithPattern:@"^[+-]?\\d+$" options:0 error:NULL]; });
    if (!t.length || ![re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)]) return NO;
    *out = t.integerValue;
    return YES;
}

static double Structure(BOOL negative, long degs, long mins, double secs)
{
    double v = degs + mins / 60.0 + secs / 3600.0;
    return negative ? -v : v;
}

static BOOL ColonRepr(NSString *value, double *out)
{
    if ([value rangeOfString:@":"].location == NSNotFound) return NO;
    NSMutableArray *l = [[value componentsSeparatedByString:@":"] mutableCopy];
    if (l.count < 2 || l.count > 3) return NO;
    NSString *first = [l[0] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!first.length) return NO;
    BOOL negative = NO;
    unichar c = [first characterAtIndex:0];
    if (c == '+' || c == '-') {
        negative = c == '-';
        first = [[first substringFromIndex:1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (!first.length || [first characterAtIndex:0] == '+' || [first characterAtIndex:0] == '-') return NO;
    }
    long degs, mins;
    if (!PyInt(first, &degs) || degs < 0) return NO;
    if (!PyInt(l[1], &mins) || mins < 0 || mins >= 60) return NO;
    double secs = 0;
    if (l.count == 3 && (!PyFloat(l[2], &secs) || secs < 0 || secs >= 60)) return NO;
    *out = Structure(negative, degs, mins, secs);
    return YES;
}

static BOOL ClassicRepr(NSString *value, BOOL latitude, double *out)
{
    if ([value rangeOfString:@"_"].location != NSNotFound) return NO;
    NSMutableString *s = [value mutableCopy];
    NSDictionary *rep = @{@"°": @"_", @"º": @"_", @"#": @"_", @"''": @"\"", @"\u2033": @"\"", @"\u2032": @"'", @" ": @"", @"\\t": @""};
    for (NSString *k in @[@"°", @"º", @"#", @"''", @"\u2033", @"\u2032", @" ", @"\\t"])
        [s replaceOccurrencesOfString:k withString:rep[k] options:0 range:NSMakeRange(0, s.length)];
    NSArray *l = [s componentsSeparatedByString:@"_"];
    if (l.count != 2) return NO;
    long degs;
    if (!PyInt(l[0], &degs) || degs < 0) return NO;
    NSMutableArray *l2 = [[l[1] componentsSeparatedByString:@"'"] mutableCopy];
    NSArray *l3 = l2;
    long mins = 0;
    if ([l2[0] rangeOfString:@"."].location != NSNotFound && [l2[0] rangeOfString:@"."].location > 0) {
        // Minutes décimales : la partie décimale devient des secondes.
        NSArray *l4 = [l2[0] componentsSeparatedByString:@"."];
        if (l4.count < 2 || l2.count < 2) return NO;
        double frac;
        if (!PyFloat([@"0." stringByAppendingString:l4[1]], &frac)) return NO;
        l2[0] = l4[0];
        l2[1] = [NSString stringWithFormat:@"%.15g\"%@", frac * 60.0, l2[1]];
    }
    if (l2.count > 2) return NO;
    if (l2.count == 2) {
        l3 = @[l2[1]];
        if (!PyInt(l2[0], &mins) || mins < 0 || mins >= 60) return NO;
    }
    NSArray *l5 = [l3[0] componentsSeparatedByString:@"\""];
    NSString *last = l5[0];
    double secs = 0;
    if (l5.count > 2) return NO;
    if (l5.count == 2) {
        last = l5[1];
        if (!PyFloat(l5[0], &secs) || secs < 0 || secs >= 60) return NO;
    }
    BOOL negative;
    if (latitude) {
        if ([last isEqualToString:@"N"]) negative = NO;
        else if ([last isEqualToString:@"S"]) negative = YES;
        else return NO;
    } else {
        if ([last isEqualToString:@"E"]) negative = NO;
        else if ([last isEqualToString:@"W"]) negative = YES;
        else return NO;
    }
    *out = Structure(negative, degs, mins, secs);
    return YES;
}

static BOOL ModGedcomRepr(NSString *value, BOOL latitude, double *out)
{
    NSString *pos = latitude ? @"N" : @"E", *neg = latitude ? @"S" : @"W";
    NSRange r = [value rangeOfString:pos];
    NSString *s;
    if (r.location != NSNotFound) s = [value substringToIndex:r.location];
    else {
        r = [value rangeOfString:neg];
        if (r.location == NSNotFound) return NO;
        s = [@"-" stringByAppendingString:[value substringToIndex:r.location]];
    }
    return PyFloat(s, out);
}

static BOOL ConvertFloat(NSString *value, BOOL latitude, double *out)
{
    return PyFloat(value, out) || ColonRepr(value, out) || ClassicRepr(value, latitude, out) || ModGedcomRepr(value, latitude, out);
}

@implementation MGPlaceLocator {
    __weak MGGrampsDatabase *_database;
    NSMutableDictionary<NSString *, id> *_cache;   // lieu → MGPlaceLocation ou NSNull
}

+ (BOOL)parseLatitude:(NSString *)latitude longitude:(NSString *)longitude coordinate:(CLLocationCoordinate2D *)coordinate
{
    if (!latitude.length || !longitude.length) return NO;
    NSString *lat = latitude, *lon = longitude;
    // Directions en français (O pour ouest), comme translate_en_loc de Gramps.
    // (N et S sont identiques en français ; seul O doit être converti.)
    if ([lon rangeOfString:@"E"].location == NSNotFound && [lon rangeOfString:@"W"].location == NSNotFound) {
        lon = [lon stringByReplacingOccurrencesOfString:@"O" withString:@"W"];
    }
    NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
    while (lat.length && [ws characterIsMember:[lat characterAtIndex:0]]) lat = [lat substringFromIndex:1];
    while (lon.length && [ws characterIsMember:[lon characterAtIndex:0]]) lon = [lon substringFromIndex:1];
    // Direction en tête : passée à la fin (« N50º52' » → « 50º52'N »).
    if (lat.length > 1 && [[NSCharacterSet letterCharacterSet] characterIsMember:[lat characterAtIndex:0]])
        lat = [[lat substringFromIndex:1] stringByAppendingString:[lat substringToIndex:1]];
    if (lon.length > 1 && [[NSCharacterSet letterCharacterSet] characterIsMember:[lon characterAtIndex:0]])
        lon = [[lon substringFromIndex:1] stringByAppendingString:[lon substringToIndex:1]];
    double la, lo;
    if (!ConvertFloat(lat, YES, &la) || !ConvertFloat(lon, NO, &lo)) return NO;
    if (la > 90 || la < -90 || lo >= 180 || lo < -180 || isnan(la) || isnan(lo)) return NO;
    if (coordinate) *coordinate = CLLocationCoordinate2DMake(la, lo);
    return YES;
}

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database
{
    self = [super init];
    if (self) {
        _database = database;
        _cache = [NSMutableDictionary dictionary];
    }
    return self;
}

- (MGPlaceLocation *)locationOfPlace:(NSString *)placeHandle
{
    if (!placeHandle.length) return nil;
    id cached = _cache[placeHandle];
    if (cached) return cached == [NSNull null] ? nil : cached;
    MGPlaceLocation *result = nil;
    NSString *h = placeHandle;
    NSMutableSet *seen = [NSMutableSet set];
    BOOL first = YES;
    while (h.length && ![seen containsObject:h]) {
        [seen addObject:h];
        MGPlace *place = [_database placeWithHandle:h];
        if (!place) break;
        CLLocationCoordinate2D c;
        if ([MGPlaceLocator parseLatitude:place.latitudeString longitude:place.longitudeString coordinate:&c]) {
            result = [[MGPlaceLocation alloc] init];
            result.placeHandle = placeHandle;
            result.coordinate = c;
            result.approximate = !first;
            break;
        }
        first = NO;
        h = place.enclosingPlaceHandle;
    }
    _cache[placeHandle] = result ?: [NSNull null];
    return result;
}

@end
