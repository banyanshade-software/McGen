//
//  MGGrampsType.m
//  McGenCore
//

#import "MGGrampsType.h"
#import "MGGrampsEnums.h"

@implementation MGGrampsType

- (NSInteger)value
{
    return [self integerForKey:@"value"];
}

- (NSString *)customString
{
    return [self stringForKey:@"string"] ?: @"";
}

- (BOOL)isCustom
{
    return self.value == 0 && self.customString.length > 0;
}

+ (NSArray<NSString *> *)namesForValue:(NSInteger)value grampsClass:(NSString *)grampsClass
{
    if (!grampsClass) return nil;
    return MGGrampsEnumTables()[grampsClass][@(value)];
}

+ (NSString *)localizedNameForValue:(NSInteger)value grampsClass:(NSString *)grampsClass
{
    return [self namesForValue:value grampsClass:grampsClass][1];
}

+ (NSString *)englishNameForValue:(NSInteger)value grampsClass:(NSString *)grampsClass
{
    return [self namesForValue:value grampsClass:grampsClass][0];
}

- (NSString *)localizedName
{
    if (self.customString.length > 0) return self.customString;
    return [MGGrampsType localizedNameForValue:self.value grampsClass:self.grampsClass]
        ?: [NSString stringWithFormat:@"%ld", (long)self.value];
}

- (NSString *)englishName
{
    if (self.customString.length > 0) return self.customString;
    return [MGGrampsType englishNameForValue:self.value grampsClass:self.grampsClass]
        ?: [NSString stringWithFormat:@"%ld", (long)self.value];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %ld %@>", self.grampsClass, (long)self.value, self.localizedName];
}

@end
