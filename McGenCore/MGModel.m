//
//  MGModel.m
//  McGenCore
//

#import "MGModel.h"
#import "MGGrampsEnums.h"

NSString *MGTableNameForKind(MGObjectKind kind)
{
    return [MGClassNameForKind(kind) lowercaseString];
}

NSString *MGClassNameForKind(MGObjectKind kind)
{
    switch (kind) {
        case MGObjectKindPerson: return @"Person";
        case MGObjectKindFamily: return @"Family";
        case MGObjectKindEvent: return @"Event";
        case MGObjectKindPlace: return @"Place";
        case MGObjectKindSource: return @"Source";
        case MGObjectKindCitation: return @"Citation";
        case MGObjectKindMedia: return @"Media";
        case MGObjectKindNote: return @"Note";
        case MGObjectKindRepository: return @"Repository";
        case MGObjectKindTag: return @"Tag";
    }
    return @"";
}

NSArray<NSNumber *> *MGAllObjectKinds(void)
{
    return @[@(MGObjectKindPerson), @(MGObjectKindFamily), @(MGObjectKindEvent), @(MGObjectKindPlace),
             @(MGObjectKindSource), @(MGObjectKindCitation), @(MGObjectKindMedia), @(MGObjectKindNote),
             @(MGObjectKindRepository), @(MGObjectKindTag)];
}

Class MGClassForKind(MGObjectKind kind)
{
    switch (kind) {
        case MGObjectKindPerson: return [MGPerson class];
        case MGObjectKindFamily: return [MGFamily class];
        case MGObjectKindEvent: return [MGEvent class];
        case MGObjectKindPlace: return [MGPlace class];
        case MGObjectKindSource: return [MGSource class];
        case MGObjectKindCitation: return [MGCitation class];
        case MGObjectKindMedia: return [MGMedia class];
        case MGObjectKindNote: return [MGNote class];
        case MGObjectKindRepository: return [MGRepository class];
        case MGObjectKindTag: return [MGTag class];
    }
    return [MGGrampsObject class];
}

#define STR(key) ([self stringForKey:key] ?: @"")

#pragma mark - Objets secondaires

@implementation MGAttribute
- (MGGrampsType *)type { return [self objectOfClass:[MGGrampsType class] forKey:@"type"]; }
- (NSString *)value { return STR(@"value"); }
@end

@implementation MGSurname
- (NSString *)surname { return STR(@"surname"); }
- (NSString *)prefix { return STR(@"prefix"); }
- (NSString *)connector { return STR(@"connector"); }
- (BOOL)isPrimary { return [self boolForKey:@"primary"]; }
- (MGGrampsType *)originType { return [self objectOfClass:[MGGrampsType class] forKey:@"origintype"]; }
@end

@implementation MGName
- (NSString *)firstName { return STR(@"first_name"); }
- (NSString *)call { return STR(@"call"); }
- (NSString *)nick { return STR(@"nick"); }
- (NSString *)title { return STR(@"title"); }
- (NSString *)suffix { return STR(@"suffix"); }
- (NSArray<MGSurname *> *)surnames { return [self objectsOfClass:[MGSurname class] forKey:@"surname_list"]; }
- (MGGrampsType *)type { return [self objectOfClass:[MGGrampsType class] forKey:@"type"]; }
- (MGDate *)date { return [self objectOfClass:[MGDate class] forKey:@"date"]; }

- (NSString *)primarySurname
{
    NSArray<MGSurname *> *surnames = self.surnames;
    for (MGSurname *s in surnames) {
        if (s.isPrimary) return s.surname;
    }
    return surnames.firstObject.surname ?: @"";
}

- (NSString *)fullSurname
{
    NSMutableArray *parts = [NSMutableArray array];
    for (MGSurname *s in self.surnames) {
        if (s.prefix.length) [parts addObject:s.prefix];
        if (s.surname.length) [parts addObject:s.surname];
        if (s.connector.length) [parts addObject:s.connector];
    }
    return [parts componentsJoinedByString:@" "];
}
@end

@implementation MGEventRef
- (NSString *)ref { return STR(@"ref"); }
- (MGGrampsType *)role { return [self objectOfClass:[MGGrampsType class] forKey:@"role"]; }
- (NSArray<NSString *> *)citationHandles { return [self stringArrayForKey:@"citation_list"]; }
- (NSArray<NSString *> *)noteHandles { return [self stringArrayForKey:@"note_list"]; }
- (NSArray<MGAttribute *> *)attributes { return [self objectsOfClass:[MGAttribute class] forKey:@"attribute_list"]; }
@end

@implementation MGChildRef
- (NSString *)ref { return STR(@"ref"); }
- (MGGrampsType *)fatherRelation { return [self objectOfClass:[MGGrampsType class] forKey:@"frel"]; }
- (MGGrampsType *)motherRelation { return [self objectOfClass:[MGGrampsType class] forKey:@"mrel"]; }
@end

@implementation MGPersonRef
- (NSString *)ref { return STR(@"ref"); }
- (NSString *)relation { return STR(@"rel"); }
@end

@implementation MGMediaRef
- (NSString *)ref { return STR(@"ref"); }

- (NSArray<NSNumber *> *)rectValues
{
    NSArray *rect = [self arrayForKey:@"rect"];
    if (rect.count != 4) return nil;
    for (id v in rect) {
        if (![v isKindOfClass:[NSNumber class]]) return nil;
    }
    return rect;
}

- (BOOL)hasRegion
{
    NSArray<NSNumber *> *r = [self rectValues];
    if (!r) return NO;
    // Gramps considère (0, 0, 100, 100) comme l'image entière.
    return !(r[0].doubleValue == 0 && r[1].doubleValue == 0 && r[2].doubleValue == 100 && r[3].doubleValue == 100);
}

- (CGRect)normalizedRegion
{
    NSArray<NSNumber *> *r = [self rectValues];
    if (!r) return CGRectMake(0, 0, 1, 1);
    double x1 = r[0].doubleValue / 100.0, y1 = r[1].doubleValue / 100.0;
    double x2 = r[2].doubleValue / 100.0, y2 = r[3].doubleValue / 100.0;
    return CGRectStandardize(CGRectMake(x1, y1, x2 - x1, y2 - y1));
}
@end

@implementation MGPlaceRef
- (NSString *)ref { return STR(@"ref"); }
- (MGDate *)date { return [self objectOfClass:[MGDate class] forKey:@"date"]; }
@end

@implementation MGRepoRef
- (NSString *)ref { return STR(@"ref"); }
- (NSString *)callNumber { return STR(@"call_number"); }
- (MGGrampsType *)mediaType { return [self objectOfClass:[MGGrampsType class] forKey:@"media_type"]; }
@end

#pragma mark - Objets primaires

@implementation MGGrampsObject
+ (MGObjectKind)kind { return MGObjectKindPerson; }
- (NSString *)handle { return STR(@"handle"); }
- (NSString *)grampsID { return STR(@"gramps_id"); }
- (NSInteger)change { return [self integerForKey:@"change"]; }
- (BOOL)isPrivate { return [self boolForKey:@"private"]; }
- (NSArray<NSString *> *)tagHandles { return [self stringArrayForKey:@"tag_list"]; }

- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %@ %@>", NSStringFromClass([self class]), self.grampsID, self.handle];
}
@end

@implementation MGPerson
+ (MGObjectKind)kind { return MGObjectKindPerson; }
- (MGGender)gender { return (MGGender)[self integerForKey:@"gender"]; }
- (MGName *)primaryName { return [self objectOfClass:[MGName class] forKey:@"primary_name"]; }
- (NSArray<MGName *> *)alternateNames { return [self objectsOfClass:[MGName class] forKey:@"alternate_names"]; }
- (NSArray<MGEventRef *> *)eventRefs { return [self objectsOfClass:[MGEventRef class] forKey:@"event_ref_list"]; }

- (NSInteger)birthRefIndex
{
    return self.json[@"birth_ref_index"] ? [self integerForKey:@"birth_ref_index"] : -1;
}

- (NSInteger)deathRefIndex
{
    return self.json[@"death_ref_index"] ? [self integerForKey:@"death_ref_index"] : -1;
}

- (MGEventRef *)eventRefAtIndex:(NSInteger)index
{
    NSArray *refs = self.eventRefs;
    return (index >= 0 && index < (NSInteger)refs.count) ? refs[index] : nil;
}

- (MGEventRef *)birthRef { return [self eventRefAtIndex:self.birthRefIndex]; }
- (MGEventRef *)deathRef { return [self eventRefAtIndex:self.deathRefIndex]; }
- (NSArray<NSString *> *)familyHandles { return [self stringArrayForKey:@"family_list"]; }
- (NSArray<NSString *> *)parentFamilyHandles { return [self stringArrayForKey:@"parent_family_list"]; }
- (NSArray<MGPersonRef *> *)personRefs { return [self objectsOfClass:[MGPersonRef class] forKey:@"person_ref_list"]; }
- (NSArray<MGAttribute *> *)attributes { return [self objectsOfClass:[MGAttribute class] forKey:@"attribute_list"]; }
- (NSArray<MGMediaRef *> *)mediaRefs { return [self objectsOfClass:[MGMediaRef class] forKey:@"media_list"]; }
- (NSArray<NSString *> *)citationHandles { return [self stringArrayForKey:@"citation_list"]; }
- (NSArray<NSString *> *)noteHandles { return [self stringArrayForKey:@"note_list"]; }
@end

@implementation MGFamily
+ (MGObjectKind)kind { return MGObjectKindFamily; }
- (NSString *)fatherHandle { NSString *h = [self stringForKey:@"father_handle"]; return h.length ? h : nil; }
- (NSString *)motherHandle { NSString *h = [self stringForKey:@"mother_handle"]; return h.length ? h : nil; }
- (NSArray<MGChildRef *> *)childRefs { return [self objectsOfClass:[MGChildRef class] forKey:@"child_ref_list"]; }

- (NSArray<NSString *> *)childHandles
{
    return [self.childRefs valueForKey:@"ref"];
}

- (MGGrampsType *)relationType { return [self objectOfClass:[MGGrampsType class] forKey:@"type"]; }
- (NSArray<MGEventRef *> *)eventRefs { return [self objectsOfClass:[MGEventRef class] forKey:@"event_ref_list"]; }
- (NSArray<MGAttribute *> *)attributes { return [self objectsOfClass:[MGAttribute class] forKey:@"attribute_list"]; }
- (NSArray<MGMediaRef *> *)mediaRefs { return [self objectsOfClass:[MGMediaRef class] forKey:@"media_list"]; }
- (NSArray<NSString *> *)citationHandles { return [self stringArrayForKey:@"citation_list"]; }
- (NSArray<NSString *> *)noteHandles { return [self stringArrayForKey:@"note_list"]; }

- (NSString *)spouseHandleOf:(NSString *)personHandle
{
    if ([personHandle isEqualToString:self.fatherHandle]) return self.motherHandle;
    if ([personHandle isEqualToString:self.motherHandle]) return self.fatherHandle;
    return nil;
}
@end

@implementation MGEvent
+ (MGObjectKind)kind { return MGObjectKindEvent; }
- (MGGrampsType *)type { return [self objectOfClass:[MGGrampsType class] forKey:@"type"]; }
- (MGDate *)date { return [self objectOfClass:[MGDate class] forKey:@"date"]; }
- (NSString *)placeHandle { NSString *h = [self stringForKey:@"place"]; return h.length ? h : nil; }
- (NSString *)eventDescription { return STR(@"description"); }
- (NSArray<NSString *> *)citationHandles { return [self stringArrayForKey:@"citation_list"]; }
- (NSArray<NSString *> *)noteHandles { return [self stringArrayForKey:@"note_list"]; }
- (NSArray<MGMediaRef *> *)mediaRefs { return [self objectsOfClass:[MGMediaRef class] forKey:@"media_list"]; }
- (NSArray<MGAttribute *> *)attributes { return [self objectsOfClass:[MGAttribute class] forKey:@"attribute_list"]; }
@end

@implementation MGPlace
+ (MGObjectKind)kind { return MGObjectKindPlace; }
- (NSString *)name { return [[self dictionaryForKey:@"name"][@"value"] isKindOfClass:[NSString class]] ? [self dictionaryForKey:@"name"][@"value"] : @""; }

- (NSArray<NSString *> *)alternateNames
{
    NSMutableArray *names = [NSMutableArray array];
    for (id n in [self arrayForKey:@"alt_names"]) {
        id v = [n isKindOfClass:[NSDictionary class]] ? n[@"value"] : nil;
        if ([v isKindOfClass:[NSString class]]) [names addObject:v];
    }
    return names;
}

- (NSString *)title { return STR(@"title"); }
- (MGGrampsType *)placeType { return [self objectOfClass:[MGGrampsType class] forKey:@"place_type"]; }
- (NSArray<MGPlaceRef *> *)placeRefs { return [self objectsOfClass:[MGPlaceRef class] forKey:@"placeref_list"]; }

- (NSString *)enclosingPlaceHandle
{
    NSString *h = self.placeRefs.firstObject.ref;
    return h.length ? h : nil;
}

- (NSString *)latitudeString { return STR(@"lat"); }
- (NSString *)longitudeString { return STR(@"long"); }
- (NSString *)code { return STR(@"code"); }
- (NSArray<NSString *> *)citationHandles { return [self stringArrayForKey:@"citation_list"]; }
- (NSArray<NSString *> *)noteHandles { return [self stringArrayForKey:@"note_list"]; }
- (NSArray<MGMediaRef *> *)mediaRefs { return [self objectsOfClass:[MGMediaRef class] forKey:@"media_list"]; }
@end

@implementation MGSource
+ (MGObjectKind)kind { return MGObjectKindSource; }
- (NSString *)title { return STR(@"title"); }
- (NSString *)author { return STR(@"author"); }
- (NSString *)pubInfo { return STR(@"pubinfo"); }
- (NSString *)abbreviation { return STR(@"abbrev"); }
- (NSArray<MGRepoRef *> *)repoRefs { return [self objectsOfClass:[MGRepoRef class] forKey:@"reporef_list"]; }
- (NSArray<NSString *> *)noteHandles { return [self stringArrayForKey:@"note_list"]; }
- (NSArray<MGMediaRef *> *)mediaRefs { return [self objectsOfClass:[MGMediaRef class] forKey:@"media_list"]; }
@end

@implementation MGCitation
+ (MGObjectKind)kind { return MGObjectKindCitation; }
- (NSString *)sourceHandle { NSString *h = [self stringForKey:@"source_handle"]; return h.length ? h : nil; }
- (NSString *)page { return STR(@"page"); }
- (NSInteger)confidence { return [self integerForKey:@"confidence"]; }
- (MGDate *)date { return [self objectOfClass:[MGDate class] forKey:@"date"]; }
- (NSArray<NSString *> *)noteHandles { return [self stringArrayForKey:@"note_list"]; }
- (NSArray<MGMediaRef *> *)mediaRefs { return [self objectsOfClass:[MGMediaRef class] forKey:@"media_list"]; }
@end

@implementation MGMedia
+ (MGObjectKind)kind { return MGObjectKindMedia; }
- (NSString *)path { return STR(@"path"); }
- (NSString *)mimeType { return STR(@"mime"); }
- (NSString *)mediaDescription { return STR(@"desc"); }
- (NSString *)checksum { return STR(@"checksum"); }
- (MGDate *)date { return [self objectOfClass:[MGDate class] forKey:@"date"]; }
- (BOOL)isImage { return [self.mimeType hasPrefix:@"image/"]; }
@end

@implementation MGNote
+ (MGObjectKind)kind { return MGObjectKindNote; }

- (NSString *)text
{
    NSDictionary *t = [self dictionaryForKey:@"text"];
    id s = t[@"string"];
    return [s isKindOfClass:[NSString class]] ? s : @"";
}

- (MGGrampsType *)noteType { return [self objectOfClass:[MGGrampsType class] forKey:@"type"]; }
- (NSInteger)format { return [self integerForKey:@"format"]; }
- (BOOL)isTranscript { return self.noteType.value == MGNoteTypeTranscript; }
@end

@implementation MGRepository
+ (MGObjectKind)kind { return MGObjectKindRepository; }
- (NSString *)name { return STR(@"name"); }
- (MGGrampsType *)type { return [self objectOfClass:[MGGrampsType class] forKey:@"type"]; }
@end

@implementation MGTag
+ (MGObjectKind)kind { return MGObjectKindTag; }
- (NSString *)name { return STR(@"name"); }
- (NSString *)color { return STR(@"color"); }
- (NSInteger)priority { return [self integerForKey:@"priority"]; }
@end
