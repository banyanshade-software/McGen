//
//  MGJSONObject.m
//  McGenCore
//

#import "MGJSONObject.h"

@implementation MGJSONObject {
    NSMutableDictionary *_json;
}

- (instancetype)initWithJSON:(NSDictionary<NSString *, id> *)json
{
    self = [super init];
    if (self) {
        if ([json isKindOfClass:[NSMutableDictionary class]]) {
            _json = (NSMutableDictionary *)json;
        } else {
            _json = [MGJSONObject mutableDeepCopyOfJSON:json ?: @{}];
        }
    }
    return self;
}

- (NSMutableDictionary *)json
{
    return _json;
}

+ (id)mutableDeepCopyOfJSON:(id)json
{
    if ([json isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity:[json count]];
        [json enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
            d[key] = [self mutableDeepCopyOfJSON:obj];
        }];
        return d;
    }
    if ([json isKindOfClass:[NSArray class]]) {
        NSMutableArray *a = [NSMutableArray arrayWithCapacity:[json count]];
        for (id obj in json) {
            [a addObject:[self mutableDeepCopyOfJSON:obj]];
        }
        return a;
    }
    return json;
}

- (NSString *)grampsClass
{
    return [self stringForKey:@"_class"];
}

- (NSString *)stringForKey:(NSString *)key
{
    id v = _json[key];
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

- (NSInteger)integerForKey:(NSString *)key
{
    id v = _json[key];
    return [v isKindOfClass:[NSNumber class]] ? [v integerValue] : 0;
}

- (BOOL)boolForKey:(NSString *)key
{
    id v = _json[key];
    return [v isKindOfClass:[NSNumber class]] ? [v boolValue] : NO;
}

- (NSDictionary *)dictionaryForKey:(NSString *)key
{
    id v = _json[key];
    return [v isKindOfClass:[NSDictionary class]] ? v : nil;
}

- (NSArray *)arrayForKey:(NSString *)key
{
    id v = _json[key];
    return [v isKindOfClass:[NSArray class]] ? v : @[];
}

- (NSArray<NSString *> *)stringArrayForKey:(NSString *)key
{
    NSMutableArray *result = [NSMutableArray array];
    for (id v in [self arrayForKey:key]) {
        if ([v isKindOfClass:[NSString class]]) [result addObject:v];
    }
    return result;
}

- (NSArray *)objectsOfClass:(Class)cls forKey:(NSString *)key
{
    NSMutableArray *result = [NSMutableArray array];
    for (id v in [self arrayForKey:key]) {
        if ([v isKindOfClass:[NSDictionary class]]) {
            [result addObject:[[cls alloc] initWithJSON:v]];
        }
    }
    return result;
}

- (id)objectOfClass:(Class)cls forKey:(NSString *)key
{
    NSDictionary *d = [self dictionaryForKey:key];
    return d ? [[cls alloc] initWithJSON:d] : nil;
}

- (NSData *)JSONDataWithError:(NSError **)error
{
    return [NSJSONSerialization dataWithJSONObject:_json options:NSJSONWritingWithoutEscapingSlashes error:error];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %@>", NSStringFromClass([self class]), self.grampsClass];
}

@end
