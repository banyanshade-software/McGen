//
//  MGFactActions.m
//  McGenCore
//

#import "MGFactActions.h"
#import "MGGrampsJSON.h"
#import <CommonCrypto/CommonDigest.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSError *FactError(NSString *message)
{
    return [NSError errorWithDomain:@"MGFactActions" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static NSMutableDictionary *TypeValue(NSString *cls, NSInteger value, NSString *custom)
{
    return [@{@"_class": cls, @"value": @(value), @"string": (value == 0 ? custom : nil) ?: @""} mutableCopy];
}

static NSMutableArray *MutableList(NSMutableDictionary *obj, NSString *key)
{
    if (![obj[key] isKindOfClass:[NSMutableArray class]]) obj[key] = [NSMutableArray arrayWithArray:obj[key] ?: @[]];
    return obj[key];
}

@implementation MGWriteTransaction (Facts)

- (NSMutableDictionary *)object:(NSString *)handle kind:(MGObjectKind)kind name:(NSString *)name error:(NSError **)error
{
    NSMutableDictionary *o = handle.length ? [self objectWithHandle:handle kind:kind] : nil;
    if (!o && error) *error = FactError([NSString stringWithFormat:@"%@ introuvable.", name]);
    return o;
}

#pragma mark Événements

- (void)fillEvent:(NSMutableDictionary *)ev type:(NSInteger)type custom:(NSString *)custom date:(NSDictionary *)date
            place:(NSString *)place description:(NSString *)description
{
    ev[@"type"] = TypeValue(@"EventType", type, custom);
    ev[@"date"] = date ? [date mutableCopy] : [MGGrampsJSON templateForClass:@"Date"];
    ev[@"place"] = place ?: @"";
    ev[@"description"] = description ?: @"";
}

- (NSString *)createEventOfType:(NSInteger)type custom:(NSString *)custom date:(NSDictionary *)date place:(NSString *)place
                    description:(NSString *)description error:(NSError **)error
{
    if (type == 0 && !custom.length) {
        if (error) *error = FactError(@"Indiquez le type de l'événement.");
        return nil;
    }
    NSMutableDictionary *ev = [self newObjectOfKind:MGObjectKindEvent];
    [self fillEvent:ev type:type custom:custom date:date place:place description:description];
    return [self commitObject:ev kind:MGObjectKindEvent error:error] ? ev[@"handle"] : nil;
}

- (BOOL)updateEvent:(NSString *)event type:(NSInteger)type custom:(NSString *)custom date:(NSDictionary *)date place:(NSString *)place
        description:(NSString *)description error:(NSError **)error
{
    NSMutableDictionary *ev = [self object:event kind:MGObjectKindEvent name:@"Événement" error:error];
    if (!ev) return NO;
    BOOL typeChanged = [ev[@"type"][@"value"] integerValue] != type;
    [self fillEvent:ev type:type custom:custom date:date place:place description:description];
    if (![self commitObject:ev kind:MGObjectKindEvent error:error]) return NO;
    if (!typeChanged) return YES;
    // Naissance ou décès devenu autre chose (ou l'inverse) : index des personnes recalculés,
    // comme à l'enregistrement de la personne dans Gramps.
    for (NSString *person in [self personsReferencingEvent:event]) {
        NSMutableDictionary *p = [self objectWithHandle:person kind:MGObjectKindPerson];
        if ([self updateBirthDeathIndex:p] && ![self commitObject:p kind:MGObjectKindPerson error:error]) return NO;
    }
    return YES;
}

- (NSArray<NSString *> *)personsReferencingEvent:(NSString *)event
{
    NSMutableArray *result = [NSMutableArray array];
    for (NSArray *link in [self backlinksTo:event]) if ([link[0] isEqualToString:@"Person"]) [result addObject:link[1]];
    return result;
}

/// DbGeneric.set_birth_death_index : premier événement naissance (décès) au rôle principal.
/// Renvoie YES si les index ont changé.
- (BOOL)updateBirthDeathIndex:(NSMutableDictionary *)person
{
    NSInteger birth = -1, death = -1, index = 0;
    for (NSDictionary *ref in person[@"event_ref_list"]) {
        NSDictionary *ev = [self objectWithHandle:ref[@"ref"] kind:MGObjectKindEvent];
        NSInteger type = [ev[@"type"][@"value"] integerValue];
        BOOL primary = [ref[@"role"][@"value"] integerValue] == MGEventRolePrimary;
        if (primary && type == 12 && birth == -1) birth = index;
        else if (primary && type == 13 && death == -1) death = index;
        index++;
    }
    BOOL changed = [person[@"birth_ref_index"] integerValue] != birth || [person[@"death_ref_index"] integerValue] != death;
    person[@"birth_ref_index"] = @(birth);
    person[@"death_ref_index"] = @(death);
    return changed;
}

- (BOOL)addEvent:(NSString *)event toPerson:(NSString *)person role:(NSInteger)role customRole:(NSString *)customRole error:(NSError **)error
{
    NSMutableDictionary *p = [self object:person kind:MGObjectKindPerson name:@"Personne" error:error];
    if (!p || ![self object:event kind:MGObjectKindEvent name:@"Événement" error:error]) return NO;
    for (NSDictionary *r in p[@"event_ref_list"]) {
        if ([r[@"ref"] isEqualToString:event]) {
            if (error) *error = FactError(@"Cette personne participe déjà à l'événement.");
            return NO;
        }
    }
    NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"EventRef"];
    ref[@"ref"] = event;
    ref[@"role"] = TypeValue(@"EventRoleType", role, customRole);
    [MutableList(p, @"event_ref_list") addObject:ref];
    [self updateBirthDeathIndex:p];
    return [self commitObject:p kind:MGObjectKindPerson error:error];
}

- (BOOL)addEvent:(NSString *)event toFamily:(NSString *)family error:(NSError **)error
{
    NSMutableDictionary *f = [self object:family kind:MGObjectKindFamily name:@"Famille" error:error];
    if (!f || ![self object:event kind:MGObjectKindEvent name:@"Événement" error:error]) return NO;
    NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"EventRef"];
    ref[@"ref"] = event;
    ref[@"role"] = TypeValue(@"EventRoleType", MGEventRoleFamily, nil);
    [MutableList(f, @"event_ref_list") addObject:ref];
    return [self commitObject:f kind:MGObjectKindFamily error:error];
}

- (BOOL)setRole:(NSInteger)role customRole:(NSString *)customRole ofPerson:(NSString *)person inEvent:(NSString *)event error:(NSError **)error
{
    NSMutableDictionary *p = [self object:person kind:MGObjectKindPerson name:@"Personne" error:error];
    if (!p) return NO;
    for (NSMutableDictionary *ref in MutableList(p, @"event_ref_list")) {
        if (![ref[@"ref"] isEqualToString:event]) continue;
        ref[@"role"] = TypeValue(@"EventRoleType", role, customRole);
        [self updateBirthDeathIndex:p];
        return [self commitObject:p kind:MGObjectKindPerson error:error];
    }
    if (error) *error = FactError(@"Cette personne ne participe pas à l'événement.");
    return NO;
}

- (BOOL)removePerson:(NSString *)person fromEvent:(NSString *)event error:(NSError **)error
{
    NSMutableDictionary *p = [self object:person kind:MGObjectKindPerson name:@"Personne" error:error];
    if (!p) return NO;
    NSMutableArray *refs = MutableList(p, @"event_ref_list");
    NSIndexSet *found = [refs indexesOfObjectsPassingTest:^BOOL(NSDictionary *r, NSUInteger i, BOOL *stop) { return [r[@"ref"] isEqualToString:event]; }];
    if (!found.count) return YES;
    [refs removeObjectsAtIndexes:found];
    [self updateBirthDeathIndex:p];
    return [self commitObject:p kind:MGObjectKindPerson error:error];
}

#pragma mark Acte

- (NSString *)createRepositoryWithName:(NSString *)name error:(NSError **)error
{
    if (!name.length) {
        if (error) *error = FactError(@"Indiquez le nom du dépôt.");
        return nil;
    }
    NSMutableDictionary *r = [self newObjectOfKind:MGObjectKindRepository];
    r[@"name"] = name;
    return [self commitObject:r kind:MGObjectKindRepository error:error] ? r[@"handle"] : nil;
}

- (NSString *)createSourceWithTitle:(NSString *)title author:(NSString *)author repository:(NSString *)repository
                         callNumber:(NSString *)callNumber error:(NSError **)error
{
    if (!title.length) {
        if (error) *error = FactError(@"Indiquez le titre de la source.");
        return nil;
    }
    NSMutableDictionary *s = [self newObjectOfKind:MGObjectKindSource];
    s[@"title"] = title;
    s[@"author"] = author ?: @"";
    if (repository.length) {
        if (![self object:repository kind:MGObjectKindRepository name:@"Dépôt" error:error]) return nil;
        NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"RepoRef"];
        ref[@"ref"] = repository;
        ref[@"call_number"] = callNumber ?: @"";
        [MutableList(s, @"reporef_list") addObject:ref];
    }
    return [self commitObject:s kind:MGObjectKindSource error:error] ? s[@"handle"] : nil;
}

- (NSString *)addCitationToEvent:(NSString *)event source:(NSString *)source page:(NSString *)page confidence:(NSInteger)confidence
                           error:(NSError **)error
{
    NSMutableDictionary *ev = [self object:event kind:MGObjectKindEvent name:@"Événement" error:error];
    if (!ev || ![self object:source kind:MGObjectKindSource name:@"Source" error:error]) return nil;
    NSMutableDictionary *c = [self newObjectOfKind:MGObjectKindCitation];
    c[@"source_handle"] = source;
    c[@"page"] = page ?: @"";
    c[@"confidence"] = @(MAX(0, MIN(4, confidence)));
    if (![self commitObject:c kind:MGObjectKindCitation error:error]) return nil;
    [MutableList(ev, @"citation_list") addObject:c[@"handle"]];
    return [self commitObject:ev kind:MGObjectKindEvent error:error] ? c[@"handle"] : nil;
}

- (BOOL)updateCitation:(NSString *)citation source:(NSString *)source page:(NSString *)page confidence:(NSInteger)confidence
                 error:(NSError **)error
{
    NSMutableDictionary *c = [self object:citation kind:MGObjectKindCitation name:@"Citation" error:error];
    if (!c) return NO;
    if (source.length) {
        if (![self object:source kind:MGObjectKindSource name:@"Source" error:error]) return NO;
        c[@"source_handle"] = source;
    }
    c[@"page"] = page ?: @"";
    c[@"confidence"] = @(MAX(0, MIN(4, confidence)));
    return [self commitObject:c kind:MGObjectKindCitation error:error];
}

- (NSString *)setTranscription:(NSString *)text note:(NSString *)note ofCitation:(NSString *)citation error:(NSError **)error
{
    NSMutableDictionary *c = [self object:citation kind:MGObjectKindCitation name:@"Citation" error:error];
    if (!c) return nil;
    if (note.length) {
        NSMutableDictionary *n = [self object:note kind:MGObjectKindNote name:@"Note" error:error];
        if (!n) return nil;
        if (!text.length) return [self removeObjectWithHandle:note kind:MGObjectKindNote error:error] ? @"" : nil;
        n[@"text"][@"string"] = text;
        n[@"text"][@"tags"] = [NSMutableArray array];
        return [self commitObject:n kind:MGObjectKindNote error:error] ? note : nil;
    }
    if (!text.length) return @"";
    NSMutableDictionary *n = [self newObjectOfKind:MGObjectKindNote];
    n[@"text"][@"string"] = text;
    n[@"type"] = TypeValue(@"NoteType", MGNoteTypeTranscript, nil);
    if (![self commitObject:n kind:MGObjectKindNote error:error]) return nil;
    [MutableList(c, @"note_list") addObject:n[@"handle"]];
    return [self commitObject:c kind:MGObjectKindCitation error:error] ? n[@"handle"] : nil;
}

- (NSString *)addMediaFile:(NSURL *)fileURL storedPath:(NSString *)storedPath toCitation:(NSString *)citation
                      rect:(NSArray<NSNumber *> *)rect error:(NSError **)error
{
    NSMutableDictionary *c = [self object:citation kind:MGObjectKindCitation name:@"Citation" error:error];
    if (!c) return nil;
    NSMutableDictionary *m = [self newObjectOfKind:MGObjectKindMedia];
    m[@"path"] = storedPath;
    m[@"mime"] = [MGWriteTransaction MIMETypeOfFile:fileURL];
    m[@"desc"] = storedPath.lastPathComponent ?: @"";   // AddMedia : os.path.basename(filename)
    m[@"checksum"] = [MGWriteTransaction checksumOfFile:fileURL];
    if (![self commitObject:m kind:MGObjectKindMedia error:error]) return nil;
    NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"MediaRef"];
    ref[@"ref"] = m[@"handle"];
    if (rect.count == 4) ref[@"rect"] = [rect mutableCopy];
    [MutableList(c, @"media_list") addObject:ref];
    return [self commitObject:c kind:MGObjectKindCitation error:error] ? m[@"handle"] : nil;
}

- (BOOL)setRect:(NSArray<NSNumber *> *)rect ofMedia:(NSString *)media inCitation:(NSString *)citation error:(NSError **)error
{
    NSMutableDictionary *c = [self object:citation kind:MGObjectKindCitation name:@"Citation" error:error];
    if (!c) return NO;
    for (NSMutableDictionary *ref in MutableList(c, @"media_list")) {
        if (![ref[@"ref"] isEqualToString:media]) continue;
        ref[@"rect"] = rect.count == 4 ? [rect mutableCopy] : [NSNull null];
        return [self commitObject:c kind:MGObjectKindCitation error:error];
    }
    if (error) *error = FactError(@"Image introuvable dans l'acte.");
    return NO;
}

#pragma mark Lieux

- (NSString *)createPlaceWithName:(NSString *)name type:(NSInteger)type enclosedBy:(NSString *)parent error:(NSError **)error
{
    if (!name.length) {
        if (error) *error = FactError(@"Indiquez le nom du lieu.");
        return nil;
    }
    NSMutableDictionary *p = [self newObjectOfKind:MGObjectKindPlace];
    p[@"name"][@"value"] = name;
    p[@"place_type"] = TypeValue(@"PlaceType", type, nil);
    if (parent.length) {
        if (![self object:parent kind:MGObjectKindPlace name:@"Lieu englobant" error:error]) return nil;
        NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"PlaceRef"];
        ref[@"ref"] = parent;
        [MutableList(p, @"placeref_list") addObject:ref];
    }
    return [self commitObject:p kind:MGObjectKindPlace error:error] ? p[@"handle"] : nil;
}

#pragma mark Outils

+ (NSString *)storedPathForFile:(NSURL *)fileURL mediaBase:(NSURL *)base
{
    NSString *path = fileURL.URLByStandardizingPath.path;
    NSString *root = base.URLByStandardizingPath.path;
    if (root.length && ![root hasSuffix:@"/"]) root = [root stringByAppendingString:@"/"];
    if (root.length && [path hasPrefix:root]) return [path substringFromIndex:root.length];
    return path;
}

+ (NSString *)relativePathForFile:(NSURL *)fileURL base:(NSURL *)base
{
    NSString *original = fileURL.URLByStandardizingPath.path;
    BOOL dir = NO;
    if (!base || ![[NSFileManager defaultManager] fileExistsAtPath:base.path isDirectory:&dir] || !dir) return original;
    NSPredicate *nonEmpty = [NSPredicate predicateWithFormat:@"length > 0"];
    NSArray *b = [[base.URLByStandardizingPath.path componentsSeparatedByString:@"/"] filteredArrayUsingPredicate:nonEmpty];
    NSArray *t = [[original componentsSeparatedByString:@"/"] filteredArrayUsingPredicate:nonEmpty];
    NSUInteger i = 0;
    while (i < MIN(b.count, t.count) && [b[i] isEqualToString:t[i]]) i++;
    NSMutableArray *rel = [NSMutableArray array];
    for (NSUInteger k = i; k < b.count; k++) [rel addObject:@".."];
    [rel addObjectsFromArray:[t subarrayWithRange:NSMakeRange(i, t.count - i)]];
    return rel.count ? [rel componentsJoinedByString:@"/"] : @".";
}

+ (NSString *)checksumOfFile:(NSURL *)fileURL
{
    NSInputStream *in = [NSInputStream inputStreamWithURL:fileURL];
    [in open];
    if (in.streamStatus == NSStreamStatusError) return @"";
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    // MD5 : c'est la somme de contrôle des médias de Gramps (create_checksum), pas un usage de sécurité.
    CC_MD5_CTX ctx;
    CC_MD5_Init(&ctx);
    uint8_t buf[65536];
    NSInteger n;
    BOOL any = NO;
    while ((n = [in read:buf maxLength:sizeof buf]) > 0) { CC_MD5_Update(&ctx, buf, (CC_LONG)n); any = YES; }
    [in close];
    if (n < 0) return @"";
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5_Final(digest, &ctx);
#pragma clang diagnostic pop
    if (!any && ![[NSFileManager defaultManager] fileExistsAtPath:fileURL.path]) return @"";
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

+ (NSString *)MIMETypeOfFile:(NSURL *)fileURL
{
    NSString *ext = fileURL.pathExtension.lowercaseString;
    if (!ext.length) return @"";
    return [UTType typeWithFilenameExtension:ext].preferredMIMEType ?: @"";
}

+ (NSArray<NSNumber *> *)rectFromNormalizedRegion:(CGRect)region
{
    CGRect r = CGRectIntersection(CGRectStandardize(region), CGRectMake(0, 0, 1, 1));
    if (CGRectIsNull(r)) r = CGRectMake(0, 0, 1, 1);
    return @[@(lround(CGRectGetMinX(r) * 100)), @(lround(CGRectGetMinY(r) * 100)),
             @(lround(CGRectGetMaxX(r) * 100)), @(lround(CGRectGetMaxY(r) * 100))];
}

@end
