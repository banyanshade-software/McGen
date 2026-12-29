//
//  MGPersonColors.m
//  McGen
//

#import "MGPersonColors.h"
#import "MGGrampsConfig.h"

NSColor *MGConfigColor(NSString *key, BOOL dark)
{
    id v = [[MGGrampsConfig defaultConfig] valueForConfigKey:key];
    NSString *hex = nil;
    if ([v isKindOfClass:[NSArray class]] && [v count] >= 2) hex = v[dark ? 1 : 0];
    else if ([v isKindOfClass:[NSString class]]) hex = v;
    if (![hex hasPrefix:@"#"] || hex.length < 7) return [NSColor grayColor];
    unsigned int rgb = 0;
    [[NSScanner scannerWithString:[hex substringWithRange:NSMakeRange(1, 6)]] scanHexInt:&rgb];
    return [NSColor colorWithSRGBRed:((rgb >> 16) & 0xff) / 255.0 green:((rgb >> 8) & 0xff) / 255.0 blue:(rgb & 0xff) / 255.0 alpha:1];
}

static NSString *GenderKey(MGGender g)
{
    switch (g) {
        case MGGenderMale: return @"male";
        case MGGenderFemale: return @"female";
        case MGGenderOther: return @"other";
        default: return @"unknown";
    }
}

@implementation MGPersonColors

+ (NSColor *)fillForPerson:(MGPersonSummary *)p home:(BOOL)home dark:(BOOL)dark
{
    if (home) return MGConfigColor(@"colors.home-person", dark);
    return MGConfigColor([NSString stringWithFormat:@"colors.%@-%@", GenderKey(p.gender), p.deathDate ? @"dead" : @"alive"], dark);
}

+ (NSColor *)borderForPerson:(MGPersonSummary *)p dark:(BOOL)dark
{
    NSColor *c = MGConfigColor([NSString stringWithFormat:@"colors.border-%@-%@", GenderKey(p.gender), p.deathDate ? @"dead" : @"alive"], dark);
    // Bordure noire (décédé) invisible sur fond sombre.
    if (dark && [c isEqual:[NSColor colorWithSRGBRed:0 green:0 blue:0 alpha:1]]) c = [NSColor colorWithWhite:0.55 alpha:1];
    return c;
}

+ (NSColor *)accentForPerson:(MGPersonSummary *)p dark:(BOOL)dark
{
    NSColor *accent = MGConfigColor([NSString stringWithFormat:@"colors.border-%@-alive", GenderKey(p.gender)], NO);
    NSColor *fill = [self fillForPerson:p home:NO dark:dark];
    return [accent blendedColorWithFraction:dark ? 0.25 : 0.15 ofColor:dark ? NSColor.whiteColor : fill] ?: accent;
}

+ (NSColor *)textColorDark:(BOOL)dark
{
    return dark ? [NSColor colorWithWhite:0.95 alpha:1] : [NSColor colorWithWhite:0.1 alpha:1];
}

+ (BOOL)isDarkAppearance:(NSAppearance *)appearance
{
    return [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
}

@end
