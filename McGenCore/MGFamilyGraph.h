//
//  MGFamilyGraph.h
//  McGenCore
//
//  Graphe familial en mémoire (specs détaillées §3.2) : parents, unions et enfants de chaque
//  personne, construit à l'ouverture à partir des résumés et des familles, pour l'arbre et la roue.
//

#import <Foundation/Foundation.h>
#import "MGGrampsDatabase.h"

NS_ASSUME_NONNULL_BEGIN

/// Une union d'une personne : la famille, le conjoint (éventuellement inconnu) et les enfants.
@interface MGGraphUnion : NSObject
@property (nonatomic, readonly) NSString *familyHandle;
@property (nonatomic, readonly, nullable) NSString *spouseHandle;
@property (nonatomic, readonly) NSArray<NSString *> *childHandles;
@end

@interface MGFamilyGraph : NSObject

- (instancetype)initWithSummaries:(NSArray<MGPersonSummary *> *)summaries
                         families:(NSArray<MGFamilyLink *> *)families NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (nullable MGPersonSummary *)personWithHandle:(NSString *)handle;

/// Parents principaux (première famille parentale).
- (nullable NSString *)fatherOf:(NSString *)handle;
- (nullable NSString *)motherOf:(NSString *)handle;
- (BOOL)hasParents:(NSString *)handle;

/// Unions dans l'ordre de Gramps (family_list de la personne).
- (NSArray<MGGraphUnion *> *)unionsOf:(NSString *)handle;
- (BOOL)hasChildren:(NSString *)handle;

@end

NS_ASSUME_NONNULL_END
