//
//  MGFanLayout.h
//  McGenCore
//
//  Disposition de la roue des ancêtres (specs détaillées §6.6), pure et testable : la personne
//  au centre, la génération g sur l'anneau g. Ouverture 360° ; angles mesurés dans le sens des
//  aiguilles d'une montre depuis le haut, de −π à π : le père à gauche (−π…0), la mère à droite
//  (0…π), et ainsi de suite dans chaque secteur. Les anneaux s'amincissent avec l'éloignement ;
//  le nombre de générations est le plus grand qui laisse des secteurs visibles.
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "MGFamilyGraph.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGFanMetrics : NSObject
@property (nonatomic) CGFloat ringRatio;        ///< largeur de l'anneau g+1 / anneau g
@property (nonatomic) CGFloat rootRatio;        ///< rayon du disque central / largeur du 1er anneau
@property (nonatomic) CGFloat minArc;           ///< longueur d'arc minimale d'un secteur (pt)
@property (nonatomic) CGFloat minRingWidth;     ///< largeur minimale d'un anneau (pt)
@property (nonatomic) NSInteger maxGenerations;
+ (instancetype)defaultMetrics;
@end

@interface MGFanSector : NSObject
@property (nonatomic, readonly) NSString *handle;
@property (nonatomic, readonly) NSInteger generation;   ///< 1 = parents
/// Chemin depuis la personne centrale (« F », « FM »…) : unique même en cas d'implexe.
@property (nonatomic, readonly) NSString *key;
@property (nonatomic, readonly) CGFloat startAngle;
@property (nonatomic, readonly) CGFloat endAngle;
@property (nonatomic, readonly) CGFloat innerRadius;
@property (nonatomic, readonly) CGFloat outerRadius;
@property (nonatomic, readonly) BOOL hasHiddenAncestors;
/// Longueur d'arc au milieu de l'anneau.
@property (nonatomic, readonly) CGFloat arcLength;
@end

@interface MGFanLayoutResult : NSObject
@property (nonatomic, readonly) NSString *rootHandle;
@property (nonatomic, readonly) CGFloat rootRadius;
@property (nonatomic, readonly) CGFloat outerRadius;
@property (nonatomic, readonly) NSInteger generations;
@property (nonatomic, readonly) NSArray<MGFanSector *> *sectors;
/// Rayons intérieur et extérieur de l'anneau g (1…generations).
- (CGFloat)innerRadiusOfGeneration:(NSInteger)g;
- (CGFloat)outerRadiusOfGeneration:(NSInteger)g;
- (nullable MGFanSector *)sectorWithKey:(NSString *)key;
/// Secteur sous un point (coordonnées centrées, y vers le bas) ; nil au centre ou hors roue.
- (nullable MGFanSector *)sectorAtPoint:(CGPoint)point;
@end

@interface MGFanLayout : NSObject

- (instancetype)initWithGraph:(MGFamilyGraph *)graph metrics:(MGFanMetrics *)metrics NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@property (nonatomic, readonly) MGFanMetrics *metrics;

/// Roue de `generations` générations dans un disque de rayon `radius`.
- (MGFanLayoutResult *)layoutForRoot:(NSString *)handle generations:(NSInteger)generations radius:(CGFloat)radius;
/// Roue avec le plus de générations possible dans ce rayon (au moins les parents s'ils existent).
- (MGFanLayoutResult *)layoutForRoot:(NSString *)handle fittingRadius:(CGFloat)radius;

/// Profondeur connue de l'ascendance (plafonnée à maxGenerations).
- (NSInteger)knownDepthOf:(NSString *)handle;

#pragma mark Roue des descendants

/// Roue des descendants : anneau g = descendants de la génération g (enfants de toutes les
/// unions, dans l'ordre de Gramps). L'angle d'une personne est proportionnel au nombre de feuilles
/// de sa descendance affichée ; une personne déjà placée (mariage entre descendants) n'est pas
/// répétée. hasHiddenAncestors indique alors une descendance au-delà du dernier anneau.
/// Clés : « D » puis les rangs des enfants (« D0.2 »).
- (MGFanLayoutResult *)descendantLayoutForRoot:(NSString *)handle generations:(NSInteger)generations radius:(CGFloat)radius;
- (MGFanLayoutResult *)descendantLayoutForRoot:(NSString *)handle fittingRadius:(CGFloat)radius;
- (NSInteger)knownDescendantDepthOf:(NSString *)handle;

@end

NS_ASSUME_NONNULL_END
