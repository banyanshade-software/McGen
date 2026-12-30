//
//  MGGrampsJSON.m
//  McGenCore
//

#import "MGGrampsJSON.h"

extern NSString *const MGGrampsTemplatesJSON;

@implementation MGGrampsJSON

+ (NSDictionary *)templates
{
    static NSDictionary *templates;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        templates = [NSJSONSerialization JSONObjectWithData:[MGGrampsTemplatesJSON dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL] ?: @{};
    });
    return templates;
}

+ (NSArray<NSString *> *)keysForClass:(NSString *)className
{
    return self.templates[className][@"keys"];
}

+ (NSMutableDictionary *)templateForClass:(NSString *)className
{
    NSString *json = self.templates[className][@"json"];
    if (!json) return [NSMutableDictionary dictionaryWithObject:className forKey:@"_class"];
    return [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding]
                                           options:NSJSONReadingMutableContainers error:NULL];
}

+ (NSInteger)defaultValueForType:(NSString *)typeClass
{
    NSNumber *v = self.templates[typeClass][@"default"];
    return v ? v.integerValue : -1;
}

+ (id)objectWithString:(NSString *)string
{
    return [NSJSONSerialization JSONObjectWithData:[string dataUsingEncoding:NSUTF8StringEncoding]
                                           options:NSJSONReadingMutableContainers error:NULL];
}

static void AppendString(NSMutableString *out, NSString *s)
{
    [out appendString:@"\""];
    NSUInteger n = s.length;
    unichar buffer[256];
    NSUInteger start = 0;
    while (start < n) {
        NSUInteger len = MIN(256, n - start);
        [s getCharacters:buffer range:NSMakeRange(start, len)];
        for (NSUInteger i = 0; i < len; i++) {
            unichar c = buffer[i];
            switch (c) {
                case '"': [out appendString:@"\\\""]; break;
                case '\\': [out appendString:@"\\\\"]; break;
                case '\n': [out appendString:@"\\n"]; break;
                case '\r': [out appendString:@"\\r"]; break;
                case '\t': [out appendString:@"\\t"]; break;
                case '\b': [out appendString:@"\\b"]; break;
                case '\f': [out appendString:@"\\f"]; break;
                default:
                    if (c < 0x20) [out appendFormat:@"\\u%04x", c];
                    else [out appendFormat:@"%C", c];
            }
        }
        start += len;
    }
    [out appendString:@"\""];
}

/// Réel au plus court qui se relit à l'identique (repr de Python, comme orjson).
static NSString *FloatString(double d)
{
    if (d == floor(d) && fabs(d) < 1e16) return [NSString stringWithFormat:@"%.1f", d];
    for (int p = 1; p <= 17; p++) {
        NSString *s = [NSString stringWithFormat:@"%.*g", p, d];
        if (s.doubleValue == d) {
            // Python écrit 1e-05 / 1e+16 ; orjson suit le même style.
            return s;
        }
    }
    return [NSString stringWithFormat:@"%.17g", d];
}

static void Append(NSMutableString *out, id obj)
{
    if (!obj || obj == [NSNull null]) { [out appendString:@"null"]; return; }
    if ([obj isKindOfClass:[NSString class]]) { AppendString(out, obj); return; }
    if ([obj isKindOfClass:[NSNumber class]]) {
        if (CFGetTypeID((__bridge CFTypeRef)obj) == CFBooleanGetTypeID()) { [out appendString:[obj boolValue] ? @"true" : @"false"]; return; }
        const char *t = [obj objCType];
        if (strcmp(t, "d") == 0 || strcmp(t, "f") == 0) [out appendString:FloatString([obj doubleValue])];
        else [out appendFormat:@"%lld", [obj longLongValue]];
        return;
    }
    if ([obj isKindOfClass:[NSArray class]]) {
        [out appendString:@"["];
        BOOL first = YES;
        for (id item in obj) {
            if (!first) [out appendString:@","];
            first = NO;
            Append(out, item);
        }
        [out appendString:@"]"];
        return;
    }
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *d = obj;
        NSString *cls = [d[@"_class"] isKindOfClass:[NSString class]] ? d[@"_class"] : nil;
        NSArray *order = cls ? [MGGrampsJSON keysForClass:cls] : nil;
        NSMutableArray *keys = [NSMutableArray array];
        for (NSString *k in order) if (d[k]) [keys addObject:k];
        NSMutableArray *rest = [NSMutableArray array];
        for (NSString *k in d) if (![keys containsObject:k]) [rest addObject:k];
        [rest sortUsingSelector:@selector(compare:)];
        [keys addObjectsFromArray:rest];
        [out appendString:@"{"];
        BOOL first = YES;
        for (NSString *k in keys) {
            if (!first) [out appendString:@","];
            first = NO;
            AppendString(out, k);
            [out appendString:@":"];
            Append(out, d[k]);
        }
        [out appendString:@"}"];
        return;
    }
    AppendString(out, [obj description]);
}

+ (NSString *)stringWithObject:(id)object
{
    NSMutableString *out = [NSMutableString string];
    Append(out, object);
    return out;
}

@end
