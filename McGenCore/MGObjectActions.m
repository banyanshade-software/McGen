//
//  MGObjectActions.m
//  McGenCore
//

#import "MGObjectActions.h"
#import "MGFactActions.h"
#import "MGGrampsJSON.h"

static NSError *ObjectError(NSString *message)
{
    return [NSError errorWithDomain:@"MGObjectActions" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static NSMutableDictionary *TypeValue(NSString *cls, NSInteger value)
{
    return [@{@"_class": cls, @"value": @(value), @"string": @""} mutableCopy];
}

static NSMutableArray *MutableList(NSMutableDictionary *obj, NSString *key)
{
    if (![obj[key] isKindOfClass:[NSMutableArray class]]) obj[key] = [NSMutableArray arrayWithArray:obj[key] ?: @[]];
    return obj[key];
}

static BOOL Required(NSString *value, NSString *message, NSError **error)
{
    if (value.length) return YES;
    if (error) *error = ObjectError(message);
    return NO;
}

@implementation MGWriteTransaction (Objects)

- (NSMutableDictionary *)existing:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error
{
    NSMutableDictionary *o = handle.length ? [self objectWithHandle:handle kind:kind] : nil;
    if (!o && error) *error = ObjectError(@"Objet introuvable.");
    return o;
}

#pragma mark Lieux

- (BOOL)updatePlace:(NSString *)place name:(NSString *)name type:(NSInteger)type enclosedBy:(NSString *)parent
           latitude:(NSString *)latitude longitude:(NSString *)longitude code:(NSString *)code error:(NSError **)error
{
    if (!Required(name, @"Indiquez le nom du lieu.", error)) return NO;
    NSMutableDictionary *p = [self existing:place kind:MGObjectKindPlace error:error];
    if (!p) return NO;
    if (parent.length) {
        // Un lieu ne peut pas être englobé par lui-même ou par un lieu qu'il englobe.
        NSMutableSet *seen = [NSMutableSet set];
        for (NSString *up = parent; up.length && ![seen containsObject:up];) {
            if ([up isEqualToString:place]) {
                if (error) *error = ObjectError(@"Un lieu ne peut pas être englobé par lui-même ou par un de ses sous-lieux.");
                return NO;
            }
            [seen addObject:up];
            NSDictionary *u = [self objectWithHandle:up kind:MGObjectKindPlace];
            if (!u) {
                if (error) *error = ObjectError(@"Lieu englobant introuvable.");
                return NO;
            }
            up = [[u[@"placeref_list"] firstObject] objectForKey:@"ref"];
        }
    }
    p[@"name"][@"value"] = name;
    p[@"place_type"] = TypeValue(@"PlaceType", type);
    p[@"lat"] = latitude ?: @"";
    p[@"long"] = longitude ?: @"";
    p[@"code"] = code ?: @"";
    NSMutableArray *refs = MutableList(p, @"placeref_list");
    if (parent.length) {
        if (refs.count) {
            NSMutableDictionary *first = [refs[0] mutableCopy];
            first[@"ref"] = parent;
            refs[0] = first;
        } else {
            NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"PlaceRef"];
            ref[@"ref"] = parent;
            [refs addObject:ref];
        }
    } else if (refs.count) {
        [refs removeObjectAtIndex:0];
    }
    return [self commitObject:p kind:MGObjectKindPlace error:error];
}

#pragma mark Sources et dépôts

- (BOOL)updateSource:(NSString *)source title:(NSString *)title author:(NSString *)author pubInfo:(NSString *)pubInfo
        abbreviation:(NSString *)abbreviation error:(NSError **)error
{
    if (!Required(title, @"Indiquez le titre de la source.", error)) return NO;
    NSMutableDictionary *s = [self existing:source kind:MGObjectKindSource error:error];
    if (!s) return NO;
    s[@"title"] = title;
    s[@"author"] = author ?: @"";
    s[@"pubinfo"] = pubInfo ?: @"";
    s[@"abbrev"] = abbreviation ?: @"";
    return [self commitObject:s kind:MGObjectKindSource error:error];
}

- (BOOL)setRepositoryRefs:(NSArray<NSArray<NSString *> *> *)refs ofSource:(NSString *)source error:(NSError **)error
{
    NSMutableDictionary *s = [self existing:source kind:MGObjectKindSource error:error];
    if (!s) return NO;
    NSMutableDictionary *previous = [NSMutableDictionary dictionary];
    for (NSDictionary *r in s[@"reporef_list"]) if (r[@"ref"] && !previous[r[@"ref"]]) previous[r[@"ref"]] = r;
    NSMutableArray *list = [NSMutableArray array];
    for (NSArray *pair in refs) {
        NSString *repo = pair.firstObject;
        if (![self existing:repo kind:MGObjectKindRepository error:error]) return NO;
        NSMutableDictionary *ref = previous[repo] ? [previous[repo] mutableCopy] : [MGGrampsJSON templateForClass:@"RepoRef"];
        ref[@"ref"] = repo;
        ref[@"call_number"] = pair.count > 1 ? pair[1] : @"";
        [list addObject:ref];
    }
    s[@"reporef_list"] = list;
    return [self commitObject:s kind:MGObjectKindSource error:error];
}

- (BOOL)updateRepository:(NSString *)repository name:(NSString *)name type:(NSInteger)type error:(NSError **)error
{
    if (!Required(name, @"Indiquez le nom du dépôt.", error)) return NO;
    NSMutableDictionary *r = [self existing:repository kind:MGObjectKindRepository error:error];
    if (!r) return NO;
    r[@"name"] = name;
    r[@"type"] = TypeValue(@"RepositoryType", type);
    return [self commitObject:r kind:MGObjectKindRepository error:error];
}

#pragma mark Médias

- (BOOL)updateMedia:(NSString *)media path:(NSString *)path description:(NSString *)description date:(NSDictionary *)date
            fileURL:(NSURL *)fileURL error:(NSError **)error
{
    if (!Required(path, @"Indiquez le chemin du fichier.", error)) return NO;
    NSMutableDictionary *m = [self existing:media kind:MGObjectKindMedia error:error];
    if (!m) return NO;
    m[@"path"] = path;
    m[@"desc"] = description ?: @"";
    m[@"date"] = date ? [date mutableCopy] : [MGGrampsJSON templateForClass:@"Date"];
    if (fileURL && [[NSFileManager defaultManager] isReadableFileAtPath:fileURL.path]) {
        NSString *mime = [MGWriteTransaction MIMETypeOfFile:fileURL];
        if (mime.length) m[@"mime"] = mime;
        m[@"checksum"] = [MGWriteTransaction checksumOfFile:fileURL];
    }
    return [self commitObject:m kind:MGObjectKindMedia error:error];
}

#pragma mark Notes

- (NSString *)addNoteWithText:(NSString *)text type:(NSInteger)type toObject:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error
{
    if (!Required(text, @"La note est vide.", error)) return nil;
    NSMutableDictionary *o = [self existing:handle kind:kind error:error];
    if (!o) return nil;
    NSMutableDictionary *n = [self newObjectOfKind:MGObjectKindNote];
    n[@"text"][@"string"] = text;
    n[@"type"] = TypeValue(@"NoteType", type);
    if (![self commitObject:n kind:MGObjectKindNote error:error]) return nil;
    [MutableList(o, @"note_list") addObject:n[@"handle"]];
    return [self commitObject:o kind:kind error:error] ? n[@"handle"] : nil;
}

- (BOOL)updateNote:(NSString *)note text:(NSString *)text type:(NSInteger)type error:(NSError **)error
{
    if (!Required(text, @"La note est vide.", error)) return NO;
    NSMutableDictionary *n = [self existing:note kind:MGObjectKindNote error:error];
    if (!n) return NO;
    if (![n[@"text"][@"string"] isEqualToString:text]) {
        n[@"text"][@"string"] = text;
        n[@"text"][@"tags"] = [NSMutableArray array];   // mise en forme abandonnée si le texte change
    }
    n[@"type"] = TypeValue(@"NoteType", type);
    return [self commitObject:n kind:MGObjectKindNote error:error];
}

#pragma mark Étiquettes

- (NSString *)createTagWithName:(NSString *)name color:(NSString *)color error:(NSError **)error
{
    if (!Required(name, @"Indiquez le nom de l'étiquette.", error)) return nil;
    NSMutableDictionary *t = [MGGrampsJSON templateForClass:@"Tag"];
    t[@"handle"] = [self newHandle];
    t[@"name"] = name;
    if (color.length) t[@"color"] = color;
    t[@"priority"] = @([self countOfKind:MGObjectKindTag]);
    return [self commitObject:t kind:MGObjectKindTag error:error] ? t[@"handle"] : nil;
}

- (BOOL)updateTag:(NSString *)tag name:(NSString *)name color:(NSString *)color error:(NSError **)error
{
    if (!Required(name, @"Indiquez le nom de l'étiquette.", error)) return NO;
    NSMutableDictionary *t = [self existing:tag kind:MGObjectKindTag error:error];
    if (!t) return NO;
    t[@"name"] = name;
    if (color.length) t[@"color"] = color;
    return [self commitObject:t kind:MGObjectKindTag error:error];
}

- (BOOL)setTags:(NSArray<NSString *> *)tags ofObject:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error
{
    NSMutableDictionary *o = [self existing:handle kind:kind error:error];
    if (!o) return NO;
    NSMutableArray *list = [NSMutableArray array];
    for (NSString *t in tags) {
        if (![self existing:t kind:MGObjectKindTag error:error]) return NO;
        if (![list containsObject:t]) [list addObject:t];
    }
    o[@"tag_list"] = list;
    return [self commitObject:o kind:kind error:error];
}

@end
