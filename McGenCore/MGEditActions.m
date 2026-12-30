//
//  MGEditActions.m
//  McGenCore
//

#import "MGEditActions.h"
#import "MGGrampsJSON.h"

static NSError *ActionError(NSString *message)
{
    return [NSError errorWithDomain:@"MGEditActions" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static BOOL HasHandle(id v) { return [v isKindOfClass:[NSString class]] && [v length]; }

@implementation MGWriteTransaction (Editing)

- (NSMutableDictionary *)person:(NSString *)handle error:(NSError **)error
{
    NSMutableDictionary *p = [self objectWithHandle:handle kind:MGObjectKindPerson];
    if (!p && error) *error = ActionError(@"Personne introuvable.");
    return p;
}

- (NSMutableDictionary *)family:(NSString *)handle error:(NSError **)error
{
    NSMutableDictionary *f = [self objectWithHandle:handle kind:MGObjectKindFamily];
    if (!f && error) *error = ActionError(@"Famille introuvable.");
    return f;
}

static void AddUnique(NSMutableDictionary *obj, NSString *key, NSString *value)
{
    if (![obj[key] isKindOfClass:[NSMutableArray class]]) obj[key] = [NSMutableArray arrayWithArray:obj[key] ?: @[]];
    if (![obj[key] containsObject:value]) [obj[key] addObject:value];
}

static void RemoveValue(NSMutableDictionary *obj, NSString *key, NSString *value)
{
    NSMutableArray *list = [NSMutableArray arrayWithArray:obj[key] ?: @[]];
    [list removeObject:value];
    obj[key] = list;
}

- (NSString *)createPersonWithGiven:(NSString *)given surname:(NSString *)surname gender:(MGGender)gender error:(NSError **)error
{
    NSMutableDictionary *p = [self newObjectOfKind:MGObjectKindPerson];
    p[@"gender"] = @(gender);
    p[@"primary_name"][@"first_name"] = given ?: @"";
    NSMutableDictionary *s = [MGGrampsJSON templateForClass:@"Surname"];
    s[@"surname"] = surname ?: @"";
    p[@"primary_name"][@"surname_list"] = [NSMutableArray arrayWithObject:s];
    return [self commitObject:p kind:MGObjectKindPerson error:error] ? p[@"handle"] : nil;
}

- (NSString *)createFamilyWithFather:(NSString *)father mother:(NSString *)mother children:(NSArray<NSString *> *)children error:(NSError **)error
{
    if ((father && [children containsObject:father]) || (mother && [children containsObject:mother])) {
        if (error) *error = ActionError(@"Un parent ne peut pas être son propre enfant.");
        return nil;
    }
    if (!father && !mother && !children.count) {
        if (error) *error = ActionError(@"Famille vide.");
        return nil;
    }
    NSMutableDictionary *f = [self newObjectOfKind:MGObjectKindFamily];
    NSString *fh = f[@"handle"];
    if (father) f[@"father_handle"] = father;
    if (mother) f[@"mother_handle"] = mother;
    for (NSString *c in children) {
        NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"ChildRef"];
        ref[@"ref"] = c;
        [f[@"child_ref_list"] addObject:ref];
    }
    // Comme EditFamily : les parents, puis les enfants, puis la famille.
    for (NSString *parent in @[father ?: @"", mother ?: @""]) {
        if (!parent.length) continue;
        NSMutableDictionary *p = [self person:parent error:error];
        if (!p) return nil;
        AddUnique(p, @"family_list", fh);
        if (![self commitObject:p kind:MGObjectKindPerson error:error]) return nil;
    }
    for (NSString *c in children) {
        NSMutableDictionary *p = [self person:c error:error];
        if (!p) return nil;
        AddUnique(p, @"parent_family_list", fh);
        if (![self commitObject:p kind:MGObjectKindPerson error:error]) return nil;
    }
    return [self commitObject:f kind:MGObjectKindFamily error:error] ? fh : nil;
}

- (BOOL)addChild:(NSString *)child toFamily:(NSString *)family error:(NSError **)error
{
    NSMutableDictionary *f = [self family:family error:error], *p = [self person:child error:error];
    if (!f || !p) return NO;
    if ([f[@"father_handle"] isEqual:child] || [f[@"mother_handle"] isEqual:child]) {
        if (error) *error = ActionError(@"Un parent ne peut pas être son propre enfant.");
        return NO;
    }
    for (NSDictionary *ref in f[@"child_ref_list"]) if ([ref[@"ref"] isEqual:child]) return YES;
    NSMutableDictionary *ref = [MGGrampsJSON templateForClass:@"ChildRef"];
    ref[@"ref"] = child;
    [f[@"child_ref_list"] addObject:ref];
    // Comme callback_add_child : l'enfant, puis la famille.
    AddUnique(p, @"parent_family_list", family);
    return [self commitObject:p kind:MGObjectKindPerson error:error] && [self commitObject:f kind:MGObjectKindFamily error:error];
}

- (BOOL)setParent:(NSString *)person asFather:(BOOL)father ofFamily:(NSString *)family error:(NSError **)error
{
    NSMutableDictionary *f = [self family:family error:error], *p = [self person:person error:error];
    if (!f || !p) return NO;
    NSString *slot = father ? @"father_handle" : @"mother_handle";
    if (HasHandle(f[slot]) && ![f[slot] isEqual:person]) {
        if (error) *error = ActionError(father ? @"Cette famille a déjà un père." : @"Cette famille a déjà une mère.");
        return NO;
    }
    for (NSDictionary *ref in f[@"child_ref_list"]) if ([ref[@"ref"] isEqual:person]) {
        if (error) *error = ActionError(@"Un parent ne peut pas être son propre enfant.");
        return NO;
    }
    f[slot] = person;
    AddUnique(p, @"family_list", family);
    return [self commitObject:p kind:MGObjectKindPerson error:error] && [self commitObject:f kind:MGObjectKindFamily error:error];
}

static BOOL IsEmptyFamily(NSDictionary *f)
{
    return !HasHandle(f[@"father_handle"]) && !HasHandle(f[@"mother_handle"]) && [f[@"child_ref_list"] count] == 0;
}

- (BOOL)removeChild:(NSString *)child fromFamily:(NSString *)family error:(NSError **)error
{
    NSMutableDictionary *f = [self family:family error:error], *p = [self person:child error:error];
    if (!f || !p) return NO;
    RemoveValue(p, @"parent_family_list", family);
    NSMutableArray *refs = [NSMutableArray array];
    for (NSDictionary *ref in f[@"child_ref_list"]) if (![ref[@"ref"] isEqual:child]) [refs addObject:ref];
    f[@"child_ref_list"] = refs;
    // __remove_child_from_family : famille vide supprimée (avant d'enregistrer la personne).
    if (IsEmptyFamily(f)) {
        if (![self removeObjectWithHandle:family kind:MGObjectKindFamily error:error]) return NO;
        p = [self person:child error:error];
        if (!p) return NO;
        RemoveValue(p, @"parent_family_list", family);
    } else if (![self commitObject:f kind:MGObjectKindFamily error:error]) return NO;
    return [self commitObject:p kind:MGObjectKindPerson error:error];
}

- (BOOL)removeParent:(NSString *)parent fromFamily:(NSString *)family error:(NSError **)error
{
    NSMutableDictionary *f = [self family:family error:error], *p = [self person:parent error:error];
    if (!f || !p) return NO;
    RemoveValue(p, @"family_list", family);
    if ([f[@"father_handle"] isEqual:parent]) f[@"father_handle"] = [NSNull null];
    else if ([f[@"mother_handle"] isEqual:parent]) f[@"mother_handle"] = [NSNull null];
    else {
        if (error) *error = ActionError(@"Cette personne n'est pas parent de la famille.");
        return NO;
    }
    if (IsEmptyFamily(f)) {
        if (![self removeObjectWithHandle:family kind:MGObjectKindFamily error:error]) return NO;
        p = [self person:parent error:error];
        if (!p) return NO;
        RemoveValue(p, @"family_list", family);
    } else if (![self commitObject:f kind:MGObjectKindFamily error:error]) return NO;
    return [self commitObject:p kind:MGObjectKindPerson error:error];
}

- (BOOL)setRelationOfChild:(NSString *)child inFamily:(NSString *)family toFather:(MGChildRelation)toFather toMother:(MGChildRelation)toMother error:(NSError **)error
{
    NSMutableDictionary *f = [self family:family error:error];
    if (!f) return NO;
    for (NSMutableDictionary *ref in f[@"child_ref_list"]) {
        if (![ref[@"ref"] isEqual:child]) continue;
        ref[@"frel"] = [@{@"_class": @"ChildRefType", @"value": @(toFather), @"string": @""} mutableCopy];
        ref[@"mrel"] = [@{@"_class": @"ChildRefType", @"value": @(toMother), @"string": @""} mutableCopy];
        return [self commitObject:f kind:MGObjectKindFamily error:error];
    }
    if (error) *error = ActionError(@"Cet enfant n'est pas dans la famille.");
    return NO;
}

#pragma mark Actions rapides

- (NSString *)mainParentFamilyOf:(NSString *)child
{
    NSDictionary *p = [self objectWithHandle:child kind:MGObjectKindPerson];
    for (NSString *fh in p[@"parent_family_list"]) if ([self objectWithHandle:fh kind:MGObjectKindFamily]) return fh;
    return nil;
}

- (BOOL)addParent:(NSString *)parent asFather:(BOOL)father toChild:(NSString *)child error:(NSError **)error
{
    NSString *fh = [self mainParentFamilyOf:child];
    NSDictionary *f = fh ? [self objectWithHandle:fh kind:MGObjectKindFamily] : nil;
    if (f && !HasHandle(f[father ? @"father_handle" : @"mother_handle"])) {
        return [self setParent:parent asFather:father ofFamily:fh error:error];
    }
    if (f) {
        if (error) *error = ActionError(father ? @"Cette personne a déjà un père." : @"Cette personne a déjà une mère.");
        return NO;
    }
    // Pas de famille parentale : nouvelle famille.
    return [self createFamilyWithFather:father ? parent : nil mother:father ? nil : parent children:@[child] error:error] != nil;
}

- (NSString *)addSpouse:(NSString *)spouse toPerson:(NSString *)person error:(NSError **)error
{
    NSDictionary *p = [self person:person error:error], *s = [self person:spouse error:error];
    if (!p || !s) return nil;
    // Comme RelationshipView.add_spouse : un homme est le père, sinon la personne est la mère.
    BOOL personIsFather = [p[@"gender"] integerValue] == MGGenderMale
        || ([s[@"gender"] integerValue] == MGGenderFemale && [p[@"gender"] integerValue] != MGGenderFemale);
    return [self createFamilyWithFather:personIsFather ? person : spouse mother:personIsFather ? spouse : person children:@[] error:error];
}

- (BOOL)addChild:(NSString *)child toPerson:(NSString *)person family:(NSString *)family error:(NSError **)error
{
    NSDictionary *p = [self person:person error:error];
    if (!p) return NO;
    NSString *fh = family;
    if (!fh) {
        NSMutableArray *families = [NSMutableArray array];
        for (NSString *h in p[@"family_list"]) if ([self objectWithHandle:h kind:MGObjectKindFamily]) [families addObject:h];
        if (families.count == 1) fh = families.firstObject;
        else if (families.count > 1) {
            if (error) *error = ActionError(@"Choisissez l'union à laquelle ajouter l'enfant.");
            return NO;
        }
    }
    if (fh) return [self addChild:child toFamily:fh error:error];
    BOOL male = [p[@"gender"] integerValue] == MGGenderMale;
    return [self createFamilyWithFather:male ? person : nil mother:male ? nil : person children:@[child] error:error] != nil;
}

- (BOOL)addSibling:(NSString *)sibling toPerson:(NSString *)person error:(NSError **)error
{
    NSString *fh = [self mainParentFamilyOf:person];
    if (fh) return [self addChild:sibling toFamily:fh error:error];
    return [self createFamilyWithFather:nil mother:nil children:@[person, sibling] error:error] != nil;
}

@end
