//
//  MGGrampsSchema.m
//  McGenCore
//

#import "MGGrampsSchema.h"

@implementation MGGrampsSchema

+ (NSString *)tableForKind:(MGObjectKind)kind { return MGTableNameForKind(kind); }
+ (NSString *)classNameForKind:(MGObjectKind)kind { return MGClassNameForKind(kind); }

+ (MGObjectKind)kindForClassName:(NSString *)className
{
    for (MGObjectKind k = MGObjectKindPerson; k <= MGObjectKindTag; k++) {
        if ([MGClassNameForKind(k) isEqualToString:className]) return k;
    }
    return (MGObjectKind)-1;
}

+ (NSArray<NSString *> *)secondaryColumnsForKind:(MGObjectKind)kind
{
    // Colonnes des tables créées par Gramps 6.0 (schéma 21), dans leur ordre.
    switch (kind) {
        case MGObjectKindPerson: return @[@"given_name", @"surname", @"gramps_id", @"gender", @"death_ref_index", @"birth_ref_index", @"change", @"private"];
        case MGObjectKindFamily: return @[@"gramps_id", @"father_handle", @"mother_handle", @"change", @"private"];
        case MGObjectKindSource: return @[@"gramps_id", @"title", @"author", @"pubinfo", @"abbrev", @"change", @"private"];
        case MGObjectKindCitation: return @[@"gramps_id", @"page", @"confidence", @"source_handle", @"change", @"private"];
        case MGObjectKindEvent: return @[@"gramps_id", @"description", @"place", @"change", @"private"];
        case MGObjectKindMedia: return @[@"gramps_id", @"path", @"mime", @"desc", @"checksum", @"change", @"private"];
        case MGObjectKindPlace: return @[@"enclosed_by", @"gramps_id", @"title", @"long", @"lat", @"code", @"change", @"private"];
        case MGObjectKindRepository: return @[@"gramps_id", @"name", @"change", @"private"];
        case MGObjectKindNote: return @[@"gramps_id", @"format", @"change", @"private"];
        case MGObjectKindTag: return @[@"name", @"color", @"priority", @"change"];
    }
    return @[];
}

static id SQLValue(id v)
{
    if (!v || v == [NSNull null]) return [NSNull null];
    // NSNumber booléen (JSON true/false) → entier, comme _sql_cast_list.
    if ([v isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID()) return @([v boolValue] ? 1 : 0);
    return v;
}

+ (NSDictionary<NSString *, id> *)secondaryValuesForKind:(MGObjectKind)kind json:(NSDictionary *)json
{
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *column in [self secondaryColumnsForKind:kind]) {
        if ([column isEqualToString:@"given_name"] || [column isEqualToString:@"surname"] || [column isEqualToString:@"enclosed_by"]) continue;
        values[column] = SQLValue(json[column]);
    }
    if (kind == MGObjectKindPerson) {
        // _get_person_data : prénom et premier patronyme du nom principal.
        NSString *given = @"", *surname = @"";
        NSDictionary *name = [json[@"primary_name"] isKindOfClass:[NSDictionary class]] ? json[@"primary_name"] : nil;
        if (name) {
            given = [name[@"first_name"] isKindOfClass:[NSString class]] ? name[@"first_name"] : @"";
            NSArray *surnames = [name[@"surname_list"] isKindOfClass:[NSArray class]] ? name[@"surname_list"] : @[];
            NSDictionary *first = surnames.firstObject;
            if ([first isKindOfClass:[NSDictionary class]] && [first[@"surname"] isKindOfClass:[NSString class]]) surname = first[@"surname"];
        }
        values[@"given_name"] = given;
        values[@"surname"] = surname;
    }
    if (kind == MGObjectKindPlace) {
        // _get_place_data : premier lieu englobant.
        NSArray *refs = [json[@"placeref_list"] isKindOfClass:[NSArray class]] ? json[@"placeref_list"] : @[];
        NSDictionary *first = refs.firstObject;
        values[@"enclosed_by"] = ([first isKindOfClass:[NSDictionary class]] && [first[@"ref"] isKindOfClass:[NSString class]]) ? first[@"ref"] : @"";
    }
    return values;
}

#pragma mark - Références

static void AddRef(NSMutableSet *refs, NSString *cls, id handle)
{
    if ([handle isKindOfClass:[NSString class]] && [handle length]) [refs addObject:@[cls, handle]];
}

static void AddList(NSMutableSet *refs, NSString *cls, id list)
{
    if (![list isKindOfClass:[NSArray class]]) return;
    for (id h in list) AddRef(refs, cls, h);
}

/// Parcours récursif : chaque objet (dictionnaire avec « _class ») apporte ses références
/// directes, comme get_referenced_handles de sa classe ; ses objets enfants sont parcourus
/// (get_handle_referents).
static void Walk(id node, NSMutableSet *refs)
{
    if ([node isKindOfClass:[NSArray class]]) {
        for (id item in node) Walk(item, refs);
        return;
    }
    if (![node isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *d = node;
    NSString *cls = [d[@"_class"] isKindOfClass:[NSString class]] ? d[@"_class"] : @"";

    // Bases communes : notes, citations, étiquettes.
    AddList(refs, @"Note", d[@"note_list"]);
    AddList(refs, @"Citation", d[@"citation_list"]);
    AddList(refs, @"Tag", d[@"tag_list"]);

    if ([cls isEqualToString:@"Person"]) {
        AddList(refs, @"Family", d[@"family_list"]);
        AddList(refs, @"Family", d[@"parent_family_list"]);
    } else if ([cls isEqualToString:@"Family"]) {
        AddRef(refs, @"Person", d[@"father_handle"]);
        AddRef(refs, @"Person", d[@"mother_handle"]);
    } else if ([cls isEqualToString:@"Event"]) {
        AddRef(refs, @"Place", d[@"place"]);
    } else if ([cls isEqualToString:@"Citation"]) {
        AddRef(refs, @"Source", d[@"source_handle"]);
    } else if ([cls isEqualToString:@"LdsOrd"]) {
        AddRef(refs, @"Place", d[@"place"]);
        AddRef(refs, @"Family", d[@"famc"]);
    } else if ([cls isEqualToString:@"ChildRef"] || [cls isEqualToString:@"PersonRef"]) {
        AddRef(refs, @"Person", d[@"ref"]);
    } else if ([cls isEqualToString:@"EventRef"]) {
        AddRef(refs, @"Event", d[@"ref"]);
    } else if ([cls isEqualToString:@"MediaRef"]) {
        AddRef(refs, @"Media", d[@"ref"]);
    } else if ([cls isEqualToString:@"PlaceRef"]) {
        AddRef(refs, @"Place", d[@"ref"]);
    } else if ([cls isEqualToString:@"RepoRef"]) {
        AddRef(refs, @"Repository", d[@"ref"]);
    } else if ([cls isEqualToString:@"Note"]) {
        // Liens internes du texte : « gramps://Classe/handle/valeur ».
        NSDictionary *text = [d[@"text"] isKindOfClass:[NSDictionary class]] ? d[@"text"] : nil;
        for (NSDictionary *tag in ([text[@"tags"] isKindOfClass:[NSArray class]] ? text[@"tags"] : @[])) {
            if (![tag isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *name = tag[@"name"];
            if (![name isKindOfClass:[NSDictionary class]] || [name[@"value"] integerValue] != 8) continue;   // LINK
            NSString *value = [tag[@"value"] isKindOfClass:[NSString class]] ? tag[@"value"] : @"";
            if (![value hasPrefix:@"gramps://"]) continue;
            NSArray *parts = [[value substringFromIndex:9] componentsSeparatedByString:@"/"];
            if (parts.count >= 3 && [parts[1] isEqualToString:@"handle"]) {
                NSString *handle = [[parts subarrayWithRange:NSMakeRange(2, parts.count - 2)] componentsJoinedByString:@"/"];
                AddRef(refs, parts[0], handle);
            }
        }
        return;   // le texte n'a pas d'autre objet enfant
    }

    // Objets enfants.
    for (NSString *key in d) {
        if ([key isEqualToString:@"_class"]) continue;
        id v = d[key];
        if ([v isKindOfClass:[NSDictionary class]] || [v isKindOfClass:[NSArray class]]) Walk(v, refs);
    }
}

+ (NSSet<NSArray<NSString *> *> *)referencesOfJSON:(NSDictionary *)json
{
    NSMutableSet *refs = [NSMutableSet set];
    Walk(json, refs);
    return refs;
}

@end
