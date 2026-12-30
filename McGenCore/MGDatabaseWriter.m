//
//  MGDatabaseWriter.m
//  McGenCore
//

#import "MGDatabaseWriter.h"
#import "MGGrampsDatabase+Internal.h"
#import "MGGrampsSchema.h"
#import "MGGrampsJSON.h"
#import "MGGrampsConfig.h"

static NSString *const MGWriterErrorDomain = @"MGDatabaseWriter";

static NSError *WriterError(NSString *message)
{
    return [NSError errorWithDomain:MGWriterErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

#pragma mark - Changements

@interface MGObjectChange ()
@property (nonatomic, readwrite) MGObjectKind kind;
@property (nonatomic, readwrite) NSString *handle;
@property (nonatomic, readwrite, nullable) NSString *before;
@property (nonatomic, readwrite, nullable) NSString *after;
@end

@implementation MGObjectChange
- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@ %@ %@→%@>", MGClassNameForKind(self.kind), self.handle,
            self.before ? @"…" : @"∅", self.after ? @"…" : @"∅"];
}
@end

@interface MGChangeSet ()
@property (nonatomic, readwrite) NSString *label;
@property (nonatomic, readwrite) NSArray<MGObjectChange *> *changes;
@property (nonatomic, readwrite) NSDictionary<NSString *, NSArray *> *metadataChanges;
/// Variations appliquées à gender_stats : @[prénom, colonne, delta, ligne créée].
@property (nonatomic, strong) NSArray<NSArray *> *genderDeltas;
@end

@implementation MGChangeSet
- (BOOL)isEmpty { return self.changes.count == 0 && self.metadataChanges.count == 0; }
@end

#pragma mark - Transaction

@interface MGWriteTransaction ()
@property (nonatomic, weak) MGDatabaseWriter *writer;
@property (nonatomic, strong) NSMutableArray<MGObjectChange *> *changes;
@property (nonatomic, strong) NSMutableDictionary<NSString *, MGObjectChange *> *changeByKey;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray *> *metadataChanges;
@property (nonatomic, strong) NSMutableArray<NSArray *> *genderDeltas;
@property (nonatomic) NSInteger now;
@end

@interface MGDatabaseWriter ()
@property (nonatomic, readwrite) MGGrampsDatabase *database;
@property (nonatomic, strong) MGGrampsConfig *config;
@property (nonatomic, readwrite, nullable) NSURL *backupFileURL;
@property (nonatomic) BOOL backedUp;
- (BOOL)writeState:(NSString *)json handle:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error;
- (nullable NSString *)storedJSONForHandle:(NSString *)handle kind:(MGObjectKind)kind;
- (nullable id)metadataJSONForKey:(NSString *)key;
- (BOOL)setMetadataJSON:(nullable id)doc forKey:(NSString *)key error:(NSError **)error;
- (BOOL)applyGenderDelta:(NSArray *)delta error:(NSError **)error applied:(NSInteger *)applied created:(BOOL *)created;
@end

static NSString *ChangeKey(MGObjectKind kind, NSString *handle) { return [NSString stringWithFormat:@"%ld|%@", (long)kind, handle]; }

@implementation MGWriteTransaction

- (NSString *)newHandle
{
    for (;;) {
        // "%08x%08x" % (int(time.time() * 10000), random.randint(0, sys.maxsize))
        NSDate *date = self.writer.clock ? self.writer.clock() : [NSDate date];
        unsigned long long t = (unsigned long long)(date.timeIntervalSince1970 * 10000);
        unsigned long long r = 0;
        arc4random_buf(&r, sizeof(r));
        r &= 0x7fffffffffffffffULL;
        NSString *handle = [NSString stringWithFormat:@"%08llx%08llx", t, r];
        BOOL exists = NO;
        for (MGObjectKind k = MGObjectKindPerson; k <= MGObjectKindTag && !exists; k++) {
            exists = [self.writer storedJSONForHandle:handle kind:k] != nil || self.changeByKey[ChangeKey(k, handle)];
        }
        if (!exists) return handle;
    }
}

- (NSString *)nextGrampsIDForKind:(MGObjectKind)kind
{
    NSString *key = [MGDatabaseWriter mapIndexKeyForKind:kind];
    if (!key) return @"";
    NSDictionary *prefixKeys = @{@(MGObjectKindPerson): @"preferences.iprefix", @(MGObjectKindFamily): @"preferences.fprefix",
                                 @(MGObjectKindEvent): @"preferences.eprefix", @(MGObjectKindPlace): @"preferences.pprefix",
                                 @(MGObjectKindSource): @"preferences.sprefix", @(MGObjectKindCitation): @"preferences.cprefix",
                                 @(MGObjectKindMedia): @"preferences.oprefix", @(MGObjectKindRepository): @"preferences.rprefix",
                                 @(MGObjectKindNote): @"preferences.nprefix"};
    NSString *prefix = [self.writer.config stringForConfigKey:prefixKeys[@(kind)]] ?: @"X%04d";
    NSDictionary *doc = [self.writer metadataJSONForKey:key];
    NSInteger index = [doc[@"value"] integerValue];
    NSString *gid = [MGDatabaseWriter formatGrampsID:prefix index:index];
    // _find_next_gramps_id : avancer tant que l'identifiant existe.
    while ([self grampsIDExists:gid kind:kind]) {
        index++;
        gid = [MGDatabaseWriter formatGrampsID:prefix index:index];
    }
    index++;
    [self.writer setMetadataJSON:@{@"type": @"int", @"value": @(index)} forKey:key error:NULL];
    return gid;
}

- (BOOL)grampsIDExists:(NSString *)gid kind:(MGObjectKind)kind
{
    __block BOOL exists = NO;
    [self.writer.database query:[NSString stringWithFormat:@"SELECT 1 FROM %@ WHERE gramps_id = ?", MGTableNameForKind(kind)]
                       bindings:@[gid] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) { exists = YES; *stop = YES; }];
    return exists;
}

- (NSString *)currentJSONForHandle:(NSString *)handle kind:(MGObjectKind)kind
{
    MGObjectChange *c = self.changeByKey[ChangeKey(kind, handle)];
    if (c) return c.after;
    return [self.writer storedJSONForHandle:handle kind:kind];
}

- (NSMutableDictionary *)objectWithHandle:(NSString *)handle kind:(MGObjectKind)kind
{
    NSString *json = [self currentJSONForHandle:handle kind:kind];
    return json ? [MGGrampsJSON objectWithString:json] : nil;
}

- (NSMutableDictionary *)newObjectOfKind:(MGObjectKind)kind
{
    NSMutableDictionary *obj = [MGGrampsJSON templateForClass:MGClassNameForKind(kind)];
    obj[@"handle"] = [self newHandle];
    if (kind != MGObjectKindTag) obj[@"gramps_id"] = [self nextGrampsIDForKind:kind];
    return obj;
}

/// Note l'état « avant » au premier contact avec l'objet (à appeler avant d'écrire).
- (MGObjectChange *)beginChangeOfHandle:(NSString *)handle kind:(MGObjectKind)kind
{
    NSString *key = ChangeKey(kind, handle);
    MGObjectChange *c = self.changeByKey[key];
    if (!c) {
        c = [[MGObjectChange alloc] init];
        c.kind = kind;
        c.handle = handle;
        c.before = [self.writer storedJSONForHandle:handle kind:kind];
        c.after = c.before;
        self.changeByKey[key] = c;
        [self.changes addObject:c];
    }
    return c;
}

#pragma mark Statistiques et types

/// Clé de GenderStats : premier mot du prénom, sans « ? ».
static NSString *GenderKey(NSDictionary *person)
{
    NSDictionary *name = [person[@"primary_name"] isKindOfClass:[NSDictionary class]] ? person[@"primary_name"] : nil;
    NSString *first = [name[@"first_name"] isKindOfClass:[NSString class]] ? name[@"first_name"] : @"";
    NSString *word = [[first componentsSeparatedByString:@" "] firstObject] ?: @"";
    return [word stringByReplacingOccurrencesOfString:@"?" withString:@""];
}

static NSString *FirstName(NSDictionary *person)
{
    NSDictionary *name = [person[@"primary_name"] isKindOfClass:[NSDictionary class]] ? person[@"primary_name"] : nil;
    return [name[@"first_name"] isKindOfClass:[NSString class]] ? name[@"first_name"] : @"";
}

/// Colonne de gender_stats où Gramps range ce sexe : save_gender_stats écrit le tuple
/// (homme, femme, inconnu) dans les colonnes (female, male, unknown).
static NSString *GenderColumn(NSInteger gender)
{
    if (gender == 1) return @"female";   // homme
    if (gender == 0) return @"male";     // femme
    return @"unknown";                   // inconnu (2) ou autre (3)
}

- (void)countPerson:(NSDictionary *)person increment:(NSInteger)increment
{
    NSString *key = GenderKey(person);
    if (!key.length) return;
    NSArray *delta = @[key, GenderColumn([person[@"gender"] integerValue]), @(increment)];
    NSInteger applied = 0;
    BOOL created = NO;
    [self.writer applyGenderDelta:delta error:NULL applied:&applied created:&created];
    [self.genderDeltas addObject:@[key, delta[1], @(applied), @(created)]];
}

/// Ajoute aux ensembles de métadonnées les types personnalisés de l'objet (DbGeneric.commit_*).
- (void)collectCustomTypes:(NSDictionary *)obj kind:(MGObjectKind)kind
{
    NSMutableDictionary<NSString *, NSMutableSet *> *found = [NSMutableDictionary dictionary];
    void (^add)(NSString *, id) = ^(NSString *setKey, id type) {
        if (![type isKindOfClass:[NSDictionary class]]) return;
        if ([type[@"value"] integerValue] != 0) return;   // _CUSTOM
        NSString *s = [type[@"string"] isKindOfClass:[NSString class]] ? type[@"string"] : @"";
        if (!s.length) return;
        if (!found[setKey]) found[setKey] = [NSMutableSet set];
        [found[setKey] addObject:s];
    };
    NSArray *(^list)(id, NSString *) = ^NSArray *(id o, NSString *key) {
        id v = [o isKindOfClass:[NSDictionary class]] ? o[key] : nil;
        return [v isKindOfClass:[NSArray class]] ? v : @[];
    };
    void (^mediaAttributes)(void) = ^{
        for (NSDictionary *mref in list(obj, @"media_list")) for (NSDictionary *a in list(mref, @"attribute_list")) add(@"mattr_names", a[@"type"]);
    };
    switch (kind) {
        case MGObjectKindPerson: {
            for (NSDictionary *a in list(obj, @"attribute_list")) add(@"pattr_names", a[@"type"]);
            for (NSDictionary *r in list(obj, @"event_ref_list")) add(@"event_roles", r[@"role"]);
            NSMutableArray *names = [NSMutableArray array];
            if ([obj[@"primary_name"] isKindOfClass:[NSDictionary class]]) [names addObject:obj[@"primary_name"]];
            [names addObjectsFromArray:list(obj, @"alternate_names")];
            for (NSDictionary *n in names) {
                add(@"name_types", n[@"type"]);
                for (NSDictionary *s in list(n, @"surname_list")) add(@"origin_types", s[@"origintype"]);
            }
            for (NSDictionary *u in list(obj, @"urls")) add(@"url_types", u[@"type"]);
            mediaAttributes();
            break;
        }
        case MGObjectKindFamily:
            for (NSDictionary *a in list(obj, @"attribute_list")) add(@"fattr_names", a[@"type"]);
            for (NSDictionary *c in list(obj, @"child_ref_list")) { add(@"child_refs", c[@"frel"]); add(@"child_refs", c[@"mrel"]); }
            for (NSDictionary *r in list(obj, @"event_ref_list")) add(@"event_roles", r[@"role"]);
            add(@"family_rels", obj[@"type"]);
            mediaAttributes();
            break;
        case MGObjectKindCitation:
            mediaAttributes();
            for (NSDictionary *a in list(obj, @"attribute_list")) add(@"sattr_names", a[@"type"]);
            break;
        case MGObjectKindSource:
            for (NSDictionary *r in list(obj, @"reporef_list")) add(@"sm_types", r[@"media_type"]);
            mediaAttributes();
            for (NSDictionary *a in list(obj, @"attribute_list")) add(@"sattr_names", a[@"type"]);
            break;
        case MGObjectKindRepository:
            add(@"repo_types", obj[@"type"]);
            for (NSDictionary *u in list(obj, @"urls")) add(@"url_types", u[@"type"]);
            break;
        case MGObjectKindNote:
            add(@"note_types", obj[@"type"]);
            break;
        case MGObjectKindPlace:
            add(@"place_types", obj[@"place_type"]);
            for (NSDictionary *u in list(obj, @"urls")) add(@"url_types", u[@"type"]);
            mediaAttributes();
            break;
        case MGObjectKindEvent:
            for (NSDictionary *a in list(obj, @"attribute_list")) add(@"eattr_names", a[@"type"]);
            add(@"event_names", obj[@"type"]);
            mediaAttributes();
            break;
        case MGObjectKindMedia:
            for (NSDictionary *a in list(obj, @"attribute_list")) add(@"mattr_names", a[@"type"]);
            break;
        case MGObjectKindTag:
            break;
    }
    for (NSString *setKey in found) {
        NSDictionary *doc = [self.writer metadataJSONForKey:setKey];
        NSArray *current = [doc[@"value"] isKindOfClass:[NSArray class]] ? doc[@"value"] : @[];
        NSMutableArray *values = [current mutableCopy];
        BOOL changed = NO;
        for (NSString *s in [found[setKey].allObjects sortedArrayUsingSelector:@selector(compare:)]) {
            if (![values containsObject:s]) { [values addObject:s]; changed = YES; }
        }
        if (changed) [self setMetadata:@{@"type": @"set", @"value": values} forKey:setKey];
    }
}

- (void)setMetadata:(id)doc forKey:(NSString *)key
{
    if (!self.metadataChanges[key]) self.metadataChanges[key] = @[[self.writer metadataJSONForKey:key] ?: [NSNull null], [NSNull null]];
    [self.writer setMetadataJSON:doc forKey:key error:NULL];
    self.metadataChanges[key] = @[self.metadataChanges[key][0], doc ?: [NSNull null]];
}

- (BOOL)setMediaPath:(NSString *)path error:(NSError **)error
{
    [self setMetadata:path.length ? @{@"type": @"str", @"value": path} : @{@"type": @"NoneType", @"value": [NSNull null]}
               forKey:@"media-path"];
    return YES;
}

- (BOOL)setResearcher:(NSDictionary<NSString *, NSString *> *)fields error:(NSError **)error
{
    // Ordre des clés de Researcher (gramps.gen.lib.researcher, comme dans une base neuve).
    NSMutableDictionary *value = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"street", @"locality", @"city", @"county", @"state", @"country", @"postal", @"phone", @"name", @"addr", @"email"])
        value[k] = [fields[k] isKindOfClass:[NSString class]] ? fields[k] : @"";
    value[@"_class"] = @"Researcher";
    [self setMetadata:@{@"type": @"Researcher", @"value": value} forKey:@"researcher"];
    return YES;
}

#pragma mark Enregistrement et suppression

- (BOOL)commitObject:(NSDictionary *)json kind:(MGObjectKind)kind error:(NSError **)error
{
    NSString *handle = [json[@"handle"] isKindOfClass:[NSString class]] ? json[@"handle"] : nil;
    if (!handle.length) {
        if (error) *error = WriterError(@"Objet sans handle.");
        return NO;
    }
    NSMutableDictionary *obj = [json mutableCopy];
    obj[@"change"] = @(self.now);
    NSString *after = [MGGrampsJSON stringWithObject:obj];
    NSString *old = [self currentJSONForHandle:handle kind:kind];
    MGObjectChange *change = [self beginChangeOfHandle:handle kind:kind];
    if (![self.writer writeState:after handle:handle kind:kind error:error]) return NO;
    change.after = after;
    if (kind == MGObjectKindPerson) {
        NSDictionary *oldPerson = old ? [MGGrampsJSON objectWithString:old] : nil;
        if (oldPerson) {
            // Comme commit_person : seulement si le sexe ou le prénom change.
            if ([oldPerson[@"gender"] integerValue] != [obj[@"gender"] integerValue] || ![FirstName(oldPerson) isEqualToString:FirstName(obj)]) {
                [self countPerson:oldPerson increment:-1];
                [self countPerson:obj increment:1];
            }
        } else {
            [self countPerson:obj increment:1];
        }
    }
    [self collectCustomTypes:obj kind:kind];
    return YES;
}

/// Retire de `obj` les références à `handles` d'une classe, comme remove_handle_references.
static void RemoveReferences(NSMutableDictionary *obj, MGObjectKind objKind, NSString *cls, NSSet<NSString *> *handles);

static void RemoveFromLists(id node, NSString *listKey, NSSet *handles)
{
    // CitationBase / NoteBase : dans l'objet et tous ses objets enfants.
    if ([node isKindOfClass:[NSArray class]]) {
        for (id item in node) RemoveFromLists(item, listKey, handles);
        return;
    }
    if (![node isKindOfClass:[NSMutableDictionary class]]) return;
    NSMutableDictionary *d = node;
    if ([d[listKey] isKindOfClass:[NSArray class]]) {
        NSMutableArray *kept = [NSMutableArray array];
        for (id h in d[listKey]) if (![handles containsObject:h]) [kept addObject:h];
        d[listKey] = kept;
    }
    for (NSString *k in d.allKeys) {
        id v = d[k];
        if ([v isKindOfClass:[NSDictionary class]] || [v isKindOfClass:[NSArray class]]) RemoveFromLists(v, listKey, handles);
    }
}

static NSMutableArray *FilterRefs(id list, NSSet *handles)
{
    NSMutableArray *kept = [NSMutableArray array];
    if ([list isKindOfClass:[NSArray class]]) for (NSDictionary *r in list) {
        if (![r isKindOfClass:[NSDictionary class]] || ![handles containsObject:r[@"ref"] ?: @""]) [kept addObject:r];
    }
    return kept;
}

static void RemoveReferences(NSMutableDictionary *obj, MGObjectKind objKind, NSString *cls, NSSet<NSString *> *handles)
{
    if ([cls isEqualToString:@"Citation"]) { RemoveFromLists(obj, @"citation_list", handles); return; }
    if ([cls isEqualToString:@"Note"] && objKind != MGObjectKindNote) { RemoveFromLists(obj, @"note_list", handles); return; }
    if ([cls isEqualToString:@"Media"]) {
        if ([obj[@"media_list"] isKindOfClass:[NSArray class]]) obj[@"media_list"] = FilterRefs(obj[@"media_list"], handles);
        return;
    }
    switch (objKind) {
        case MGObjectKindNote: {
            // Les liens « gramps:// » vers l'objet perdent leur style.
            NSMutableDictionary *text = obj[@"text"];
            NSMutableArray *tags = [NSMutableArray array];
            for (NSDictionary *tag in ([text[@"tags"] isKindOfClass:[NSArray class]] ? text[@"tags"] : @[])) {
                NSString *value = [tag[@"value"] isKindOfClass:[NSString class]] ? tag[@"value"] : @"";
                if ([tag[@"name"][@"value"] integerValue] == 8 && [value hasPrefix:@"gramps://"]) {
                    NSArray *parts = [[value substringFromIndex:9] componentsSeparatedByString:@"/"];
                    if (parts.count >= 3 && [parts[0] isEqualToString:cls] && [parts[1] isEqualToString:@"handle"]
                        && [handles containsObject:[[parts subarrayWithRange:NSMakeRange(2, parts.count - 2)] componentsJoinedByString:@"/"]]) continue;
                }
                [tags addObject:tag];
            }
            if ([text isKindOfClass:[NSMutableDictionary class]]) text[@"tags"] = tags;
            if ([cls isEqualToString:@"Note"]) RemoveFromLists(obj, @"note_list", handles);
            break;
        }
        case MGObjectKindPerson:
            if ([cls isEqualToString:@"Event"]) {
                NSArray *refs = [obj[@"event_ref_list"] isKindOfClass:[NSArray class]] ? obj[@"event_ref_list"] : @[];
                NSInteger bi = [obj[@"birth_ref_index"] integerValue], di = [obj[@"death_ref_index"] integerValue];
                NSDictionary *birth = (bi >= 0 && bi < (NSInteger)refs.count) ? refs[bi] : nil;
                NSDictionary *death = (di >= 0 && di < (NSInteger)refs.count) ? refs[di] : nil;
                if (birth && [handles containsObject:birth[@"ref"] ?: @""]) birth = nil;
                if (death && [handles containsObject:death[@"ref"] ?: @""]) death = nil;
                NSMutableArray *kept = FilterRefs(refs, handles);
                obj[@"event_ref_list"] = kept;
                // set_birth_ref / set_death_ref : index de la même référence dans la nouvelle liste.
                NSUInteger nb = birth ? [kept indexOfObjectIdenticalTo:birth] : NSNotFound;
                NSUInteger nd = death ? [kept indexOfObjectIdenticalTo:death] : NSNotFound;
                obj[@"birth_ref_index"] = @(nb == NSNotFound ? -1 : (NSInteger)nb);
                obj[@"death_ref_index"] = @(nd == NSNotFound ? -1 : (NSInteger)nd);
            } else if ([cls isEqualToString:@"Person"]) {
                obj[@"person_ref_list"] = FilterRefs(obj[@"person_ref_list"], handles);
            } else if ([cls isEqualToString:@"Family"]) {
                for (NSString *k in @[@"family_list", @"parent_family_list"]) {
                    NSMutableArray *kept = [NSMutableArray array];
                    for (id h in ([obj[k] isKindOfClass:[NSArray class]] ? obj[k] : @[])) if (![handles containsObject:h]) [kept addObject:h];
                    obj[k] = kept;
                }
                for (NSMutableDictionary *o in ([obj[@"lds_ord_list"] isKindOfClass:[NSArray class]] ? obj[@"lds_ord_list"] : @[]))
                    if ([handles containsObject:o[@"famc"] ?: @""]) o[@"famc"] = [NSNull null];
            } else if ([cls isEqualToString:@"Place"]) {
                for (NSMutableDictionary *o in ([obj[@"lds_ord_list"] isKindOfClass:[NSArray class]] ? obj[@"lds_ord_list"] : @[]))
                    if ([handles containsObject:o[@"place"] ?: @""]) o[@"place"] = [NSNull null];
            }
            break;
        case MGObjectKindFamily:
            if ([cls isEqualToString:@"Event"]) {
                obj[@"event_ref_list"] = FilterRefs(obj[@"event_ref_list"], handles);
            } else if ([cls isEqualToString:@"Person"]) {
                obj[@"child_ref_list"] = FilterRefs(obj[@"child_ref_list"], handles);
                if ([handles containsObject:obj[@"father_handle"] ?: @""]) obj[@"father_handle"] = [NSNull null];
                if ([handles containsObject:obj[@"mother_handle"] ?: @""]) obj[@"mother_handle"] = [NSNull null];
            } else if ([cls isEqualToString:@"Place"]) {
                for (NSMutableDictionary *o in ([obj[@"lds_ord_list"] isKindOfClass:[NSArray class]] ? obj[@"lds_ord_list"] : @[]))
                    if ([handles containsObject:o[@"place"] ?: @""]) o[@"place"] = [NSNull null];
            }
            break;
        case MGObjectKindEvent:
            if ([cls isEqualToString:@"Place"] && [handles containsObject:obj[@"place"] ?: @""]) obj[@"place"] = @"";
            break;
        case MGObjectKindCitation:
            if ([cls isEqualToString:@"Source"] && [handles containsObject:obj[@"source_handle"] ?: @""]) obj[@"source_handle"] = [NSNull null];
            break;
        case MGObjectKindSource:
            if ([cls isEqualToString:@"Repository"]) obj[@"reporef_list"] = FilterRefs(obj[@"reporef_list"], handles);
            break;
        case MGObjectKindTag:
            break;
        default:
            break;
    }
    if ([cls isEqualToString:@"Tag"] && [obj[@"tag_list"] isKindOfClass:[NSArray class]]) {
        NSMutableArray *kept = [NSMutableArray array];
        for (id h in obj[@"tag_list"]) if (![handles containsObject:h]) [kept addObject:h];
        obj[@"tag_list"] = kept;
    }
}

- (NSUInteger)countOfKind:(MGObjectKind)kind
{
    return [self.writer.database countOfKind:kind];
}

- (NSArray<NSArray<NSString *> *> *)backlinksTo:(NSString *)handle
{
    NSMutableArray *rows = [NSMutableArray array];
    [self.writer.database query:@"SELECT obj_class, obj_handle FROM reference WHERE ref_handle = ?" bindings:@[handle] error:NULL
                            row:^(sqlite3_stmt *stmt, BOOL *stop) {
        [rows addObject:@[@((const char *)sqlite3_column_text(stmt, 0)), @((const char *)sqlite3_column_text(stmt, 1))]];
    }];
    return rows;
}

- (BOOL)removeObjectWithHandle:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error
{
    NSString *cls = MGClassNameForKind(kind);
    NSSet *handles = [NSSet setWithObject:handle];
    for (NSArray *link in [self backlinksTo:handle]) {
        MGObjectKind refKind = [MGGrampsSchema kindForClassName:link[0]];
        if ([link[1] isEqualToString:handle] && refKind == kind) continue;
        NSMutableDictionary *referrer = [self objectWithHandle:link[1] kind:refKind];
        if (!referrer) continue;
        RemoveReferences(referrer, refKind, cls, handles);
        if (![self commitObject:referrer kind:refKind error:error]) return NO;
    }
    if (![self currentJSONForHandle:handle kind:kind]) return YES;
    MGObjectChange *change = [self beginChangeOfHandle:handle kind:kind];
    if (![self.writer writeState:nil handle:handle kind:kind error:error]) return NO;
    change.after = nil;
    return YES;
}

static BOOL FamilyIsEmpty(NSDictionary *f)
{
    BOOL noFather = ![f[@"father_handle"] isKindOfClass:[NSString class]] || ![f[@"father_handle"] length];
    BOOL noMother = ![f[@"mother_handle"] isKindOfClass:[NSString class]] || ![f[@"mother_handle"] length];
    NSArray *children = [f[@"child_ref_list"] isKindOfClass:[NSArray class]] ? f[@"child_ref_list"] : @[];
    return noFather && noMother && children.count == 0;
}

- (BOOL)deletePersonWithHandle:(NSString *)handle error:(NSError **)error
{
    NSDictionary *person = [self objectWithHandle:handle kind:MGObjectKindPerson];
    if (!person) return YES;
    if ([self.writer.database.defaultPersonHandle isEqualToString:handle] && ![self setDefaultPersonHandle:nil error:error]) return NO;
    for (NSString *fh in person[@"family_list"]) {
        NSMutableDictionary *f = [self objectWithHandle:fh kind:MGObjectKindFamily];
        if (!f) continue;
        if ([f[@"father_handle"] isEqual:handle]) f[@"father_handle"] = [NSNull null];
        else f[@"mother_handle"] = [NSNull null];
        // Famille vidée : supprimée avec ses références (remove_family_relationships), sinon enregistrée.
        if (FamilyIsEmpty(f)) {
            if (![self removeObjectWithHandle:fh kind:MGObjectKindFamily error:error]) return NO;
        } else if (![self commitObject:f kind:MGObjectKindFamily error:error]) return NO;
    }
    for (NSString *fh in person[@"parent_family_list"]) {
        NSMutableDictionary *f = [self objectWithHandle:fh kind:MGObjectKindFamily];
        if (!f) continue;
        f[@"child_ref_list"] = FilterRefs(f[@"child_ref_list"], [NSSet setWithObject:handle]);
        // Famille vidée : supprimée avec ses références (remove_family_relationships), sinon enregistrée.
        if (FamilyIsEmpty(f)) {
            if (![self removeObjectWithHandle:fh kind:MGObjectKindFamily error:error]) return NO;
        } else if (![self commitObject:f kind:MGObjectKindFamily error:error]) return NO;
    }
    return [self removeObjectWithHandle:handle kind:MGObjectKindPerson error:error];
}

- (BOOL)setDefaultPersonHandle:(NSString *)handle error:(NSError **)error
{
    [self setMetadata:handle ? @{@"type": @"str", @"value": handle} : @{@"type": @"NoneType", @"value": [NSNull null]}
               forKey:@"default-person-handle"];
    return YES;
}

@end

#pragma mark - Moteur

@implementation MGDatabaseWriter

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database config:(MGGrampsConfig *)config
{
    self = [super init];
    if (self) {
        _database = database;
        _config = config;
    }
    return self;
}

+ (NSString *)mapIndexKeyForKind:(MGObjectKind)kind
{
    switch (kind) {
        case MGObjectKindPerson: return @"pmap_index";
        case MGObjectKindFamily: return @"fmap_index";
        case MGObjectKindEvent: return @"emap_index";
        case MGObjectKindPlace: return @"lmap_index";
        case MGObjectKindSource: return @"smap_index";
        case MGObjectKindCitation: return @"cmap_index";
        case MGObjectKindMedia: return @"omap_index";
        case MGObjectKindRepository: return @"rmap_index";
        case MGObjectKindNote: return @"nmap_index";
        case MGObjectKindTag: return nil;
    }
    return nil;
}

+ (NSString *)formatGrampsID:(NSString *)prefix index:(NSInteger)index
{
    // Format Python « I%04d » : on remplace la première directive %[0][largeur]d.
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ re = [NSRegularExpression regularExpressionWithPattern:@"%(0?)(\\d*)d" options:0 error:NULL]; });
    NSTextCheckingResult *m = [re firstMatchInString:prefix options:0 range:NSMakeRange(0, prefix.length)];
    if (!m) return [NSString stringWithFormat:@"%@%ld", prefix, (long)index];
    NSString *zero = [prefix substringWithRange:[m rangeAtIndex:1]];
    NSString *width = [prefix substringWithRange:[m rangeAtIndex:2]];
    NSString *number = [NSString stringWithFormat:[NSString stringWithFormat:@"%%%@%@ld", zero, width], (long)index];
    return [prefix stringByReplacingCharactersInRange:m.range withString:number];
}

#pragma mark Accès bas niveau

- (NSString *)storedJSONForHandle:(NSString *)handle kind:(MGObjectKind)kind
{
    __block NSString *json = nil;
    [self.database query:[NSString stringWithFormat:@"SELECT json_data FROM %@ WHERE handle = ?", MGTableNameForKind(kind)]
                bindings:@[handle] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
        const unsigned char *t = sqlite3_column_text(stmt, 0);
        json = t ? @((const char *)t) : nil;
        *stop = YES;
    }];
    return json;
}

/// Écrit l'état d'un objet (nil = supprimé) : ligne, colonnes secondaires, références.
- (BOOL)writeState:(NSString *)json handle:(NSString *)handle kind:(MGObjectKind)kind error:(NSError **)error
{
    MGGrampsDatabase *db = self.database;
    NSString *table = MGTableNameForKind(kind);
    if (!json) {
        return [db execute:[NSString stringWithFormat:@"DELETE FROM %@ WHERE handle = ?", table] bindings:@[handle] error:error]
            && [db execute:@"DELETE FROM reference WHERE obj_handle = ?" bindings:@[handle] error:error];
    }
    NSDictionary *obj = [MGGrampsJSON objectWithString:json];
    BOOL exists = [self storedJSONForHandle:handle kind:kind] != nil;
    NSString *sql = exists ? [NSString stringWithFormat:@"UPDATE %@ SET json_data = ? WHERE handle = ?", table]
                           : [NSString stringWithFormat:@"INSERT INTO %@ (json_data, handle) VALUES (?, ?)", table];
    if (![db execute:sql bindings:@[json, handle] error:error]) return NO;
    NSDictionary *values = [MGGrampsSchema secondaryValuesForKind:kind json:obj];
    NSMutableArray *sets = [NSMutableArray array], *bindings = [NSMutableArray array];
    for (NSString *column in [MGGrampsSchema secondaryColumnsForKind:kind]) {
        [sets addObject:[NSString stringWithFormat:@"%@ = ?", column]];
        [bindings addObject:values[column] ?: [NSNull null]];
    }
    [bindings addObject:handle];
    if (![db execute:[NSString stringWithFormat:@"UPDATE %@ SET %@ WHERE handle = ?", table, [sets componentsJoinedByString:@", "]]
            bindings:bindings error:error]) return NO;
    if (![db execute:@"DELETE FROM reference WHERE obj_handle = ?" bindings:@[handle] error:error]) return NO;
    NSString *cls = MGClassNameForKind(kind);
    for (NSArray *ref in [MGGrampsSchema referencesOfJSON:obj]) {
        if (![db execute:@"INSERT INTO reference (obj_handle, obj_class, ref_handle, ref_class) VALUES (?, ?, ?, ?)"
                bindings:@[handle, cls, ref[1], ref[0]] error:error]) return NO;
    }
    return YES;
}

- (id)metadataJSONForKey:(NSString *)key
{
    __block id doc = nil;
    [self.database query:@"SELECT json_data FROM metadata WHERE setting = ?" bindings:@[key] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) {
        const unsigned char *t = sqlite3_column_text(stmt, 0);
        doc = t ? [MGGrampsJSON objectWithString:@((const char *)t)] : nil;
        *stop = YES;
    }];
    return doc;
}

- (BOOL)setMetadataJSON:(id)doc forKey:(NSString *)key error:(NSError **)error
{
    if (!doc || doc == [NSNull null]) return [self.database execute:@"DELETE FROM metadata WHERE setting = ?" bindings:@[key] error:error];
    NSString *json = [MGGrampsJSON stringWithObject:doc];
    __block BOOL exists = NO;
    [self.database query:@"SELECT 1 FROM metadata WHERE setting = ?" bindings:@[key] error:NULL row:^(sqlite3_stmt *stmt, BOOL *stop) { exists = YES; *stop = YES; }];
    NSString *sql = exists ? @"UPDATE metadata SET json_data = ? WHERE setting = ?" : @"INSERT INTO metadata (json_data, setting) VALUES (?, ?)";
    return [self.database execute:sql bindings:@[json, key] error:error];
}

/// Applique une variation à gender_stats (bornée à 0 comme GenderStats) ; renvoie la variation réelle.
- (BOOL)applyGenderDelta:(NSArray *)delta error:(NSError **)error applied:(NSInteger *)applied created:(BOOL *)created
{
    NSString *name = delta[0], *column = delta[1];
    NSInteger inc = [delta[2] integerValue];
    __block BOOL exists = NO;
    __block NSInteger current = 0;
    [self.database query:[NSString stringWithFormat:@"SELECT %@ FROM gender_stats WHERE given_name = ?", column] bindings:@[name] error:NULL
                     row:^(sqlite3_stmt *stmt, BOOL *stop) { exists = YES; current = sqlite3_column_int64(stmt, 0); *stop = YES; }];
    if (!exists && ![self.database execute:@"INSERT INTO gender_stats (given_name, female, male, unknown) VALUES (?, 0, 0, 0)" bindings:@[name] error:error]) return NO;
    if (created) *created = !exists;
    NSInteger next = MAX(0, current + inc);
    if (applied) *applied = next - current;
    return [self.database execute:[NSString stringWithFormat:@"UPDATE gender_stats SET %@ = ? WHERE given_name = ?", column] bindings:@[@(next), name] error:error];
}

#pragma mark Sauvegarde

- (BOOL)backupIfNeeded:(NSError **)error
{
    if (self.backedUp || !self.backupDirectoryURL) return YES;
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.dateFormat = @"yyyy-MM-dd-HH-mm-ss";
    NSString *safeName = [[self.database.treeName componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/:"]] componentsJoinedByString:@"-"];
    NSURL *target = [self.backupDirectoryURL URLByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@.db", safeName, [f stringFromDate:[NSDate date]]]];
    [[NSFileManager defaultManager] createDirectoryAtURL:self.backupDirectoryURL withIntermediateDirectories:YES attributes:nil error:NULL];
    sqlite3 *dest = NULL;
    if (sqlite3_open(target.fileSystemRepresentation, &dest) != SQLITE_OK) {
        if (error) *error = WriterError([NSString stringWithFormat:@"Sauvegarde impossible : %@", target.path]);
        sqlite3_close(dest);
        return NO;
    }
    sqlite3_backup *b = sqlite3_backup_init(dest, "main", self.database.sqliteHandle, "main");
    int rc = b ? sqlite3_backup_step(b, -1) : SQLITE_ERROR;
    if (b) sqlite3_backup_finish(b);
    sqlite3_close(dest);
    if (rc != SQLITE_DONE) {
        if (error) *error = WriterError(@"La sauvegarde de la base a échoué.");
        return NO;
    }
    self.backupFileURL = target;
    self.backedUp = YES;
    return YES;
}

#pragma mark Transactions

- (MGChangeSet *)performTransaction:(NSString *)label error:(NSError **)error block:(BOOL (^)(MGWriteTransaction *, NSError **))block
{
    if (self.database.readOnly) {
        if (error) *error = WriterError(@"La base est ouverte en lecture seule.");
        return nil;
    }
    if (![self backupIfNeeded:error]) return nil;
    if (![self.database execute:@"BEGIN IMMEDIATE TRANSACTION" bindings:@[] error:error]) return nil;
    MGWriteTransaction *t = [[MGWriteTransaction alloc] init];
    t.writer = self;
    t.changes = [NSMutableArray array];
    t.changeByKey = [NSMutableDictionary dictionary];
    t.metadataChanges = [NSMutableDictionary dictionary];
    t.genderDeltas = [NSMutableArray array];
    t.now = (NSInteger)(self.clock ? self.clock() : [NSDate date]).timeIntervalSince1970;
    NSError *blockError = nil;
    BOOL ok = block(t, &blockError);
    if (!ok) {
        [self.database execute:@"ROLLBACK" bindings:@[] error:NULL];
        [self.database invalidateAfterWrite];
        if (error) *error = blockError ?: WriterError(@"Action annulée.");
        return nil;
    }
    if (![self.database execute:@"COMMIT" bindings:@[] error:error]) {
        [self.database execute:@"ROLLBACK" bindings:@[] error:NULL];
        [self.database invalidateAfterWrite];
        return nil;
    }
    [self.database invalidateAfterWrite];
    MGChangeSet *set = [[MGChangeSet alloc] init];
    set.label = label;
    // Un objet créé puis supprimé dans la même transaction n'est pas un changement.
    NSMutableArray *changes = [NSMutableArray array];
    for (MGObjectChange *c in t.changes) if (c.before || c.after) [changes addObject:c];
    set.changes = changes;
    set.metadataChanges = t.metadataChanges;
    set.genderDeltas = t.genderDeltas;
    return set;
}

- (BOOL)applyChangeSet:(MGChangeSet *)set reverse:(BOOL)reverse error:(NSError **)error
{
    if (![self.database execute:@"BEGIN IMMEDIATE TRANSACTION" bindings:@[] error:error]) return NO;
    BOOL ok = YES;
    NSArray *changes = reverse ? set.changes.reverseObjectEnumerator.allObjects : set.changes;
    for (MGObjectChange *c in changes) {
        if (!(ok = [self writeState:reverse ? c.before : c.after handle:c.handle kind:c.kind error:error])) break;
    }
    if (ok) for (NSString *key in set.metadataChanges) {
        id doc = set.metadataChanges[key][reverse ? 0 : 1];
        if (!(ok = [self setMetadataJSON:doc forKey:key error:error])) break;
    }
    if (ok) for (NSArray *d in (reverse ? set.genderDeltas.reverseObjectEnumerator.allObjects : set.genderDeltas)) {
        NSInteger inc = [d[2] integerValue] * (reverse ? -1 : 1);
        if (!(ok = [self applyGenderDelta:@[d[0], d[1], @(inc)] error:error applied:NULL created:NULL])) break;
        // Ligne créée par la transaction : retirée à l'annulation.
        if (reverse && [d[3] boolValue]) {
            ok = [self.database execute:@"DELETE FROM gender_stats WHERE given_name = ? AND female = 0 AND male = 0 AND unknown = 0" bindings:@[d[0]] error:error];
            if (!ok) break;
        }
    }
    if (!ok || ![self.database execute:@"COMMIT" bindings:@[] error:error]) {
        [self.database execute:@"ROLLBACK" bindings:@[] error:NULL];
        [self.database invalidateAfterWrite];
        return NO;
    }
    [self.database invalidateAfterWrite];
    return YES;
}

@end
