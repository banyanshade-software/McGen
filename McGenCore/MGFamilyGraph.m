//
//  MGFamilyGraph.m
//  McGenCore
//

#import "MGFamilyGraph.h"

@interface MGGraphUnion ()
@property (nonatomic, readwrite) NSString *familyHandle;
@property (nonatomic, readwrite, nullable) NSString *spouseHandle;
@property (nonatomic, readwrite) NSArray<NSString *> *childHandles;
@end

@implementation MGGraphUnion
@end

@implementation MGFamilyGraph {
    NSDictionary<NSString *, MGPersonSummary *> *_persons;
    NSDictionary<NSString *, MGFamilyLink *> *_families;
}

- (instancetype)initWithSummaries:(NSArray<MGPersonSummary *> *)summaries families:(NSArray<MGFamilyLink *> *)families
{
    self = [super init];
    if (self) {
        NSMutableDictionary *p = [NSMutableDictionary dictionaryWithCapacity:summaries.count];
        for (MGPersonSummary *s in summaries) p[s.handle] = s;
        NSMutableDictionary *f = [NSMutableDictionary dictionaryWithCapacity:families.count];
        for (MGFamilyLink *l in families) f[l.handle] = l;
        _persons = p;
        _families = f;
    }
    return self;
}

- (MGPersonSummary *)personWithHandle:(NSString *)handle { return handle ? _persons[handle] : nil; }

- (MGFamilyLink *)mainParentFamilyOf:(NSString *)handle
{
    for (NSString *fh in _persons[handle].parentFamilyHandles) {
        MGFamilyLink *f = _families[fh];
        if (f) return f;
    }
    return nil;
}

/// Une personne référencée mais absente de la base est ignorée.
- (NSString *)existing:(NSString *)handle { return (handle && _persons[handle]) ? handle : nil; }

- (NSString *)fatherOf:(NSString *)handle { return [self existing:[self mainParentFamilyOf:handle].fatherHandle]; }
- (NSString *)motherOf:(NSString *)handle { return [self existing:[self mainParentFamilyOf:handle].motherHandle]; }
- (BOOL)hasParents:(NSString *)handle { return [self fatherOf:handle] || [self motherOf:handle]; }

- (NSArray<MGGraphUnion *> *)unionsOf:(NSString *)handle
{
    NSMutableArray *unions = [NSMutableArray array];
    for (NSString *fh in _persons[handle].familyHandles) {
        MGFamilyLink *f = _families[fh];
        if (!f) continue;
        MGGraphUnion *u = [[MGGraphUnion alloc] init];
        u.familyHandle = fh;
        NSString *spouse = [f.fatherHandle isEqualToString:handle] ? f.motherHandle : f.fatherHandle;
        u.spouseHandle = [self existing:spouse];
        NSMutableArray *children = [NSMutableArray array];
        for (NSString *c in f.childHandles) if (_persons[c]) [children addObject:c];
        u.childHandles = children;
        [unions addObject:u];
    }
    return unions;
}

- (BOOL)hasChildren:(NSString *)handle
{
    for (MGGraphUnion *u in [self unionsOf:handle]) if (u.childHandles.count) return YES;
    return NO;
}

@end
