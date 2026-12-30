//
//  MGTreeLayout.h
//  McGenCore
//
//  Disposition de l'arbre (specs détaillées §6.5), pure et testable : la personne active au
//  centre, ses conjoints à côté d'elle, les ancêtres au-dessus (père à gauche, mère à droite),
//  les descendants au-dessous, regroupés par union. Les cases rapetissent avec l'éloignement
//  (s(g) = max(s_min, r^|g|)) et le nombre de générations est choisi pour que tout tienne dans
//  la vue avec un texte lisible.
//
//  Coordonnées : origine au centre de la case de la personne active, y vers le bas
//  (ancêtres en y négatif).
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "MGFamilyGraph.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MGTreeNodeRole) {
    MGTreeNodeRoot,
    MGTreeNodeSpouse,
    MGTreeNodeAncestor,
    MGTreeNodeDescendant,
};

@interface MGTreeMetrics : NSObject
@property (nonatomic) CGSize boxSize;           ///< case à l'échelle 1
@property (nonatomic) CGFloat horizontalGap;    ///< à l'échelle 1
@property (nonatomic) CGFloat verticalGap;      ///< à l'échelle 1
@property (nonatomic) CGFloat ratio;            ///< r
@property (nonatomic) CGFloat minScale;         ///< s_min
@property (nonatomic) NSInteger maxGenerations; ///< plafond de |g|
@property (nonatomic) CGFloat fontSize;         ///< police principale à l'échelle 1
@property (nonatomic) CGFloat minFontSize;      ///< police minimale à l'écran
/// Ancêtres lointains : chaque génération rapetisse pour tenir dans la largeur ; une case
/// reste montrée tant qu'elle mesure au moins minBoxWidth à l'écran (sans texte si besoin).
@property (nonatomic) CGFloat minBoxWidth;
@property (nonatomic) CGFloat minBoxHeight;     ///< hauteur minimale d'une case d'ancêtre
@property (nonatomic) CGFloat minRowGap;        ///< écart vertical minimal entre rangées d'ancêtres
@property (nonatomic) CGFloat minLabelFontSize; ///< en dessous de minFontSize : le NOM seul, jusqu'à cette taille
+ (instancetype)defaultMetrics;
- (CGFloat)scaleForGeneration:(NSInteger)generation;
@end

@interface MGTreeNode : NSObject
@property (nonatomic, readonly) NSString *handle;
@property (nonatomic, readonly) MGTreeNodeRole role;
/// Génération relative : négative pour les ancêtres, positive pour les descendants.
@property (nonatomic, readonly) NSInteger generation;
@property (nonatomic, readonly) CGRect frame;
@property (nonatomic, readonly) CGFloat scale;
/// Chemin unique dans l'arbre (« R », « S0 », « AFM », « D0.2 ») ; une même personne peut
/// apparaître plusieurs fois parmi les ancêtres (implexe), une seule fois parmi les descendants.
@property (nonatomic, readonly) NSString *key;
@property (nonatomic, readonly) BOOL hasHiddenAncestors;
@property (nonatomic, readonly) BOOL hasHiddenDescendants;
/// La personne a d'autres unions que celle qui est montrée.
@property (nonatomic, readonly) BOOL hasOtherUnions;
/// Case trop petite pour un texte lisible : dessinée sans texte (infobulle au survol).
@property (nonatomic, readonly) BOOL textHidden;
/// Case petite : le NOM seul (sans prénom ni années).
@property (nonatomic, readonly) BOOL labelOnly;
@end

/// Trait de liaison : ligne brisée.
@interface MGTreeEdge : NSObject
@property (nonatomic, readonly) NSArray<NSValue *> *points;   ///< CGPoint (NSValue valueWithBytes)
@property (nonatomic, readonly) CGFloat scale;                ///< pour l'épaisseur
/// Liaison vers un enfant déjà dessiné sous son autre parent (les deux parents descendent de
/// la personne active : l'arbre est alors un graphe) ; tracée en pointillé.
@property (nonatomic, readonly, getter=isShared) BOOL shared;
- (CGPoint)pointAtIndex:(NSUInteger)index;
@end

@interface MGTreeLayoutResult : NSObject
@property (nonatomic, readonly) NSArray<MGTreeNode *> *nodes;
@property (nonatomic, readonly) NSArray<MGTreeEdge *> *edges;
@property (nonatomic, readonly) CGRect bounds;
@property (nonatomic, readonly) NSInteger ancestorGenerations;
@property (nonatomic, readonly) NSInteger descendantGenerations;
/// Réduction nécessaire pour faire tenir le tout dans la taille disponible (≤ 1).
@property (nonatomic, readonly) CGFloat fitScale;
- (nullable MGTreeNode *)nodeWithKey:(NSString *)key;
- (NSArray<MGTreeNode *> *)nodesWithHandle:(NSString *)handle;
@end

@interface MGTreeLayout : NSObject

- (instancetype)initWithGraph:(MGFamilyGraph *)graph metrics:(MGTreeMetrics *)metrics NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) MGTreeMetrics *metrics;

/// Disposition avec un nombre de générations donné (ancêtres, descendants).
- (MGTreeLayoutResult *)layoutForRoot:(NSString *)handle ancestors:(NSInteger)ancestors descendants:(NSInteger)descendants;

/// Disposition avec un nombre de générations donné, adaptée à la taille disponible (ancêtres
/// réduits pour tenir en largeur, fratries repliées) ; fitScale et textHidden renseignés.
- (MGTreeLayoutResult *)layoutForRoot:(NSString *)handle ancestors:(NSInteger)ancestors descendants:(NSInteger)descendants
                          fittingSize:(CGSize)available;
/// Descendants lisibles (police ≥ minFontSize) et cases d'ancêtres ≥ minBoxWidth, une fois
/// la disposition réduite de fitScale.
- (BOOL)isReadable:(MGTreeLayoutResult *)result;

/// Disposition avec le plus de générations possible : tout tient dans `available` (après
/// réduction éventuelle) avec une police ≥ minFontSize à la dernière génération, |g| ≤ maxGenerations ;
/// au moins les parents et les enfants s'ils existent.
- (MGTreeLayoutResult *)layoutForRoot:(NSString *)handle fittingSize:(CGSize)available;

@end

NS_ASSUME_NONNULL_END
