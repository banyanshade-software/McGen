//
//  MGGrampsConfig.m
//  McGenCore
//

#import "MGGrampsConfig.h"

static void SkipWhitespace(NSScanner *scanner);

@implementation MGGrampsConfig {
    NSDictionary<NSString *, id> *_userValues;      // lignes non commentées
    NSDictionary<NSString *, id> *_fileDefaults;    // lignes « ;; »
    NSDate *_loadedDate;                            // date du fichier à la lecture
}

+ (NSURL *)grampsUserDataURL
{
    NSString *grampsHome = [[NSProcessInfo processInfo] environment][@"GRAMPSHOME"];
    if (grampsHome.length) {
        return [NSURL fileURLWithPath:[grampsHome stringByAppendingPathComponent:@"gramps"] isDirectory:YES];
    }
    NSURL *appSupport = [[[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory
                                                                inDomains:NSUserDomainMask] firstObject];
    return [appSupport URLByAppendingPathComponent:@"gramps" isDirectory:YES];
}

+ (NSURL *)defaultConfigURL
{
    NSURL *dataURL = [self grampsUserDataURL];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *preferred = [dataURL URLByAppendingPathComponent:@"gramps60/gramps.ini"];
    if ([fm fileExistsAtPath:preferred.path]) return preferred;
    NSArray<NSString *> *dirs = [[fm contentsOfDirectoryAtPath:dataURL.path error:NULL]
                                 sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    for (NSString *dir in dirs.reverseObjectEnumerator) {
        if (![dir hasPrefix:@"gramps6"]) continue;
        NSURL *candidate = [dataURL URLByAppendingPathComponent:[dir stringByAppendingPathComponent:@"gramps.ini"]];
        if ([fm fileExistsAtPath:candidate.path]) return candidate;
    }
    return nil;
}

+ (instancetype)defaultConfig
{
    return [[self alloc] initWithContentsOfURL:[self defaultConfigURL]];
}

- (instancetype)initWithContentsOfURL:(NSURL *)url
{
    NSString *text = url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL] : nil;
    self = [self initWithString:text ?: @""];
    if (self) {
        _URL = url;
        _loadedDate = [self fileDate];
    }
    return self;
}

- (instancetype)initWithString:(NSString *)iniText
{
    self = [super init];
    if (self) [self parseText:iniText];
    return self;
}

- (void)parseText:(NSString *)iniText
{
    {
        NSMutableDictionary *user = [NSMutableDictionary dictionary];
        NSMutableDictionary *defaults = [NSMutableDictionary dictionary];
        NSString *section = @"";
        for (NSString *rawLine in [iniText componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (line.length == 0) continue;
            if ([line hasPrefix:@"["] && [line hasSuffix:@"]"]) {
                section = [line substringWithRange:NSMakeRange(1, line.length - 2)];
                continue;
            }
            BOOL isDefault = [line hasPrefix:@";;"];
            if (isDefault) {
                line = [line substringFromIndex:2];
            } else if ([line hasPrefix:@";"] || [line hasPrefix:@"#"]) {
                continue;
            }
            NSRange eq = [line rangeOfString:@"="];
            if (eq.location == NSNotFound || eq.location == 0) continue;
            NSString *name = [[line substringToIndex:eq.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSString *literal = [[line substringFromIndex:NSMaxRange(eq)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            id value = [MGGrampsConfig parsePythonLiteral:literal];
            if (!value) continue;
            NSString *key = [NSString stringWithFormat:@"%@.%@", section, name];
            (isDefault ? defaults : user)[key] = value;
        }
        _userValues = user;
        _fileDefaults = defaults;
    }
}

#pragma mark - Écriture

- (NSDate *)fileDate
{
    if (!_URL) return nil;
    NSDate *date = nil;
    [_URL removeCachedResourceValueForKey:NSURLContentModificationDateKey];
    [_URL getResourceValue:&date forKey:NSURLContentModificationDateKey error:NULL];
    return date;
}

- (BOOL)reloadIfChanged
{
    NSDate *date = [self fileDate];
    if (!_URL || (date && _loadedDate && [date isEqualToDate:_loadedDate])) return NO;
    NSDictionary *before = _userValues, *beforeDefaults = _fileDefaults;
    NSString *text = [NSString stringWithContentsOfURL:_URL encoding:NSUTF8StringEncoding error:NULL] ?: @"";
    [self parseText:text];
    _loadedDate = date;
    return ![before isEqualToDictionary:_userValues] || ![beforeDefaults isEqualToDictionary:_fileDefaults];
}

static BOOL IsBool(id v) { return [v isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID(); }

+ (NSString *)pythonLiteralForValue:(id)value
{
    if (IsBool(value)) return [value boolValue] ? @"True" : @"False";
    if ([value isKindOfClass:[NSNumber class]]) {
        const char *t = [value objCType];
        if (strcmp(t, "d") == 0 || strcmp(t, "f") == 0) return [NSString stringWithFormat:@"%g", [value doubleValue]];
        return [NSString stringWithFormat:@"%lld", [value longLongValue]];
    }
    if ([value isKindOfClass:[NSString class]]) {
        // repr() de Python : guillemets simples, sauf si le texte en contient et pas de doubles.
        NSString *s = value;
        unichar quote = ([s containsString:@"'"] && ![s containsString:@"\""]) ? '"' : '\'';
        NSMutableString *out = [NSMutableString stringWithCharacters:&quote length:1];
        for (NSUInteger i = 0; i < s.length; i++) {
            unichar c = [s characterAtIndex:i];
            if (c == '\\') [out appendString:@"\\\\"];
            else if (c == quote) [out appendFormat:@"\\%C", c];
            else if (c == '\n') [out appendString:@"\\n"];
            else if (c == '\r') [out appendString:@"\\r"];
            else if (c == '\t') [out appendString:@"\\t"];
            else if (c < 0x20 || c == 0x7f) [out appendFormat:@"\\x%02x", c];
            else [out appendFormat:@"%C", c];
        }
        [out appendFormat:@"%C", quote];
        return out;
    }
    if ([value isKindOfClass:[NSArray class]]) {
        NSMutableArray *parts = [NSMutableArray array];
        for (id v in value) {
            NSString *p = [self pythonLiteralForValue:v];
            if (!p) return nil;
            [parts addObject:p];
        }
        return [NSString stringWithFormat:@"[%@]", [parts componentsJoinedByString:@", "]];
    }
    if (!value || value == [NSNull null]) return @"None";
    return nil;
}

/// Nom de la clé d'une ligne « clé=… » ou « ;;clé=… » (nil sinon).
static NSString *KeyOfLine(NSString *line)
{
    NSString *t = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if ([t hasPrefix:@";;"]) t = [t substringFromIndex:2];
    else if ([t hasPrefix:@";"] || [t hasPrefix:@"#"] || [t hasPrefix:@"["]) return nil;
    NSRange eq = [t rangeOfString:@"="];
    if (eq.location == NSNotFound || eq.location == 0) return nil;
    return [[t substringToIndex:eq.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

static NSString *SectionOfLine(NSString *line)
{
    NSString *t = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (t.length > 2 && [t hasPrefix:@"["] && [t hasSuffix:@"]"]) return [t substringWithRange:NSMakeRange(1, t.length - 2)];
    return nil;
}

+ (NSString *)INIText:(NSString *)text bySettingKey:(NSString *)key literal:(NSString *)literal isDefault:(BOOL)isDefault
{
    NSRange dot = [key rangeOfString:@"."];
    NSString *section = [key substringToIndex:dot.location], *name = [key substringFromIndex:NSMaxRange(dot)];
    NSString *newLine = [NSString stringWithFormat:@"%@%@=%@", isDefault ? @";;" : @"", name, literal];
    NSMutableArray<NSString *> *lines = [[text componentsSeparatedByString:@"\n"] mutableCopy];
    if (lines.count && [lines.lastObject isEqualToString:@""]) [lines removeLastObject];

    NSInteger start = -1, end = (NSInteger)lines.count;   // lignes de la section : ]start, end[
    for (NSInteger i = 0; i < (NSInteger)lines.count; i++) {
        NSString *s = SectionOfLine(lines[i]);
        if (!s) continue;
        if (start >= 0) { end = i; break; }
        if ([s isEqualToString:section]) start = i;
    }
    if (start < 0) {
        // Section absente : insérée à sa place alphabétique (Gramps trie les sections).
        NSInteger at = (NSInteger)lines.count;
        for (NSInteger i = 0; i < (NSInteger)lines.count; i++) {
            NSString *s = SectionOfLine(lines[i]);
            if (s && [s compare:section] == NSOrderedDescending) { at = i; break; }
        }
        NSMutableArray *block = [NSMutableArray arrayWithObjects:[NSString stringWithFormat:@"[%@]", section], newLine, @"", nil];
        if (at == (NSInteger)lines.count && lines.count && [lines.lastObject length]) [block insertObject:@"" atIndex:0];
        [lines insertObjects:block atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(at, block.count)]];
    } else {
        NSInteger found = -1, insertAt = -1, lastKey = start;
        for (NSInteger i = start + 1; i < end; i++) {
            NSString *k = KeyOfLine(lines[i]);
            if (!k) continue;
            if ([k isEqualToString:name]) { found = i; break; }
            if (insertAt < 0 && [k compare:name] == NSOrderedDescending) insertAt = i;
            lastKey = i;
        }
        if (found >= 0) lines[found] = newLine;
        else [lines insertObject:newLine atIndex:insertAt >= 0 ? insertAt : lastKey + 1];
    }
    return [[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
}

- (BOOL)setConfigValue:(id)value forKey:(NSString *)key error:(NSError **)error
{
    NSString *literal = [MGGrampsConfig pythonLiteralForValue:value];
    if (!_URL || !literal || [key rangeOfString:@"."].location == NSNotFound) {
        if (error) *error = [NSError errorWithDomain:@"MGGrampsConfig" code:1 userInfo:@{NSLocalizedDescriptionKey:
            _URL ? @"Valeur ou clé incorrecte." : @"Fichier de préférences de Gramps introuvable."}];
        return NO;
    }
    NSString *text = [NSString stringWithContentsOfURL:_URL encoding:NSUTF8StringEncoding error:NULL];
    if (!text && [[NSFileManager defaultManager] fileExistsAtPath:_URL.path]) {
        if (error) *error = [NSError errorWithDomain:@"MGGrampsConfig" code:2 userInfo:@{NSLocalizedDescriptionKey: @"Fichier de préférences de Gramps illisible."}];
        return NO;
    }
    [self parseText:text ?: @""];
    id def = _fileDefaults[key] ?: [MGGrampsConfig builtInDefaults][key];
    BOOL isDefault = def && [[MGGrampsConfig pythonLiteralForValue:def] isEqualToString:literal];
    NSString *updated = [MGGrampsConfig INIText:text ?: @"" bySettingKey:key literal:literal isDefault:isDefault];
    if ([updated isEqualToString:text]) return YES;
    [[NSFileManager defaultManager] createDirectoryAtURL:_URL.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    if (![updated writeToURL:_URL atomically:YES encoding:NSUTF8StringEncoding error:error]) return NO;
    [self parseText:updated];
    _loadedDate = [self fileDate];
    return YES;
}

/// Valeurs par défaut de Gramps 6.0 (gramps/gen/config.py) pour les clés partagées.
+ (NSDictionary<NSString *, id> *)builtInDefaults
{
    return @{
        @"preferences.iprefix": @"I%04d",
        @"preferences.fprefix": @"F%04d",
        @"preferences.eprefix": @"E%04d",
        @"preferences.pprefix": @"P%04d",
        @"preferences.sprefix": @"S%04d",
        @"preferences.cprefix": @"C%04d",
        @"preferences.oprefix": @"O%04d",
        @"preferences.rprefix": @"R%04d",
        @"preferences.nprefix": @"N%04d",
        @"preferences.name-format": @1,
        @"preferences.date-format": @0,
        @"preferences.place-format": @0,
        @"preferences.place-auto": @YES,
        @"preferences.patronimic-surname": @NO,
        // Couleurs des arbres (gramps/gen/config.py) : [thème clair, thème sombre].
        @"colors.male-alive": @[@"#b8cee6", @"#1f344a"],
        @"colors.male-dead": @[@"#b8cee6", @"#2d3039"],
        @"colors.female-alive": @[@"#feccf0", @"#62242D"],
        @"colors.female-dead": @[@"#feccf0", @"#3a292b"],
        @"colors.other-alive": @[@"#94ef9e", @"#285b27"],
        @"colors.other-dead": @[@"#94ef9e", @"#062304"],
        @"colors.unknown-alive": @[@"#f3dbb6", @"#75507B"],
        @"colors.unknown-dead": @[@"#f3dbb6", @"#35103b"],
        @"colors.home-person": @[@"#bbe68a", @"#304918"],
        @"colors.border-male-alive": @[@"#1f4986", @"#171d26"],
        @"colors.border-male-dead": @[@"#000000", @"#000000"],
        @"colors.border-female-alive": @[@"#861f69", @"#261111"],
        @"colors.border-female-dead": @[@"#000000", @"#000000"],
        @"colors.border-other-alive": @[@"#2a5f16", @"#26a269"],
        @"colors.border-other-dead": @[@"#000000", @"#000000"],
        @"colors.border-unknown-alive": @[@"#8e5801", @"#8e5801"],
        @"colors.border-unknown-dead": @[@"#000000", @"#000000"],
        @"behavior.addmedia-image-dir": @"",
        @"behavior.addmedia-relative-path": @NO,
        @"database.backend": @"sqlite",
    };
}

- (id)valueForConfigKey:(NSString *)key
{
    return _userValues[key] ?: _fileDefaults[key] ?: [MGGrampsConfig builtInDefaults][key];
}

- (NSString *)stringForConfigKey:(NSString *)key
{
    id v = [self valueForConfigKey:key];
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

- (NSInteger)integerForConfigKey:(NSString *)key
{
    id v = [self valueForConfigKey:key];
    return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0;
}

- (BOOL)boolForConfigKey:(NSString *)key
{
    id v = [self valueForConfigKey:key];
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO;
}

- (BOOL)isUserSetConfigKey:(NSString *)key
{
    return _userValues[key] != nil;
}

- (NSURL *)databaseDirectoryURL
{
    NSString *path = [self stringForConfigKey:@"database.path"];
    if (path.length) return [NSURL fileURLWithPath:path.stringByExpandingTildeInPath isDirectory:YES];
    return [[MGGrampsConfig grampsUserDataURL] URLByAppendingPathComponent:@"grampsdb" isDirectory:YES];
}

- (NSString *)personIDPrefix { return [self stringForConfigKey:@"preferences.iprefix"] ?: @"I%04d"; }
- (NSInteger)nameFormat { return [self integerForConfigKey:@"preferences.name-format"]; }
- (NSInteger)dateFormat { return [self integerForConfigKey:@"preferences.date-format"]; }

#pragma mark - Littéraux Python

+ (id)parsePythonLiteral:(NSString *)literal
{
    NSScanner *scanner = [NSScanner scannerWithString:literal];
    scanner.charactersToBeSkipped = nil;
    id value = [self scanValue:scanner];
    SkipWhitespace(scanner);
    return (value && scanner.isAtEnd) ? value : nil;
}

static void SkipWhitespace(NSScanner *scanner)
{
    NSString *s = scanner.string;
    NSUInteger i = scanner.scanLocation;
    while (i < s.length && [[NSCharacterSet whitespaceCharacterSet] characterIsMember:[s characterAtIndex:i]]) i++;
    scanner.scanLocation = i;
}

+ (id)scanValue:(NSScanner *)scanner
{
    NSString *s = scanner.string;
    SkipWhitespace(scanner);
    if (scanner.isAtEnd) return nil;
    unichar c = [s characterAtIndex:scanner.scanLocation];

    if (c == '\'' || c == '"') {
        return [self scanString:scanner quote:c];
    }
    if (c == '[' || c == '(') {
        unichar close = (c == '[') ? ']' : ')';
        scanner.scanLocation += 1;
        NSMutableArray *items = [NSMutableArray array];
        while (YES) {
            SkipWhitespace(scanner);
            if (scanner.isAtEnd) return nil;
            if ([s characterAtIndex:scanner.scanLocation] == close) {
                scanner.scanLocation += 1;
                return items;
            }
            id item = [self scanValue:scanner];
            if (!item) return nil;
            [items addObject:item];
            SkipWhitespace(scanner);
            if (scanner.isAtEnd) return nil;
            unichar sep = [s characterAtIndex:scanner.scanLocation];
            if (sep == ',') {
                scanner.scanLocation += 1;
            } else if (sep != close) {
                return nil;
            }
        }
    }
    for (NSString *word in @[@"True", @"False", @"None"]) {
        if ([scanner scanString:word intoString:NULL]) {
            if ([word isEqualToString:@"None"]) return [NSNull null];
            return @([word isEqualToString:@"True"]);
        }
    }
    double d;
    NSUInteger start = scanner.scanLocation;
    if ([scanner scanDouble:&d]) {
        NSString *token = [s substringWithRange:NSMakeRange(start, scanner.scanLocation - start)];
        if ([token rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@".eE"]].location == NSNotFound) {
            return @((long long)[token longLongValue]);
        }
        return @(d);
    }
    return nil;
}

+ (NSString *)scanString:(NSScanner *)scanner quote:(unichar)quote
{
    NSString *s = scanner.string;
    NSUInteger i = scanner.scanLocation + 1;
    NSMutableString *result = [NSMutableString string];
    while (i < s.length) {
        unichar c = [s characterAtIndex:i];
        if (c == quote) {
            scanner.scanLocation = i + 1;
            return result;
        }
        if (c == '\\' && i + 1 < s.length) {
            unichar n = [s characterAtIndex:i + 1];
            switch (n) {
                case 'n': [result appendString:@"\n"]; break;
                case 't': [result appendString:@"\t"]; break;
                case 'r': [result appendString:@"\r"]; break;
                case '\\': [result appendString:@"\\"]; break;
                case '\'': [result appendString:@"'"]; break;
                case '"': [result appendString:@"\""]; break;
                case 'x': case 'u': case 'U': {
                    NSUInteger len = (n == 'x') ? 2 : (n == 'u') ? 4 : 8;
                    if (i + 2 + len <= s.length) {
                        unsigned int code = 0;
                        NSScanner *hex = [NSScanner scannerWithString:[s substringWithRange:NSMakeRange(i + 2, len)]];
                        if ([hex scanHexInt:&code]) {
                            UTF32Char ch = code;
                            NSString *str = [[NSString alloc] initWithBytes:&ch length:4 encoding:NSUTF32LittleEndianStringEncoding];
                            if (str) [result appendString:str];
                            i += 2 + len;
                            continue;
                        }
                    }
                    [result appendFormat:@"\\%C", n];
                    break;
                }
                default: [result appendFormat:@"\\%C", n]; break;
            }
            i += 2;
            continue;
        }
        [result appendFormat:@"%C", c];
        i++;
    }
    return nil;   // chaîne non terminée
}

@end
