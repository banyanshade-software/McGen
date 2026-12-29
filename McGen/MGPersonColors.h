//
//  MGPersonColors.h
//  McGen
//
//  Couleurs des personnes dans l'arbre et la roue : celles de Gramps (gramps.ini, section
//  [colors], valeurs [thème clair, thème sombre]), par sexe et selon que la personne est
//  vivante ou décédée ; couleur propre à la personne de référence.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

/// Couleur d'une clé « colors.… » de gramps.ini.
NSColor *MGConfigColor(NSString *key, BOOL dark);

@interface MGPersonColors : NSObject
+ (NSColor *)fillForPerson:(nullable MGPersonSummary *)person home:(BOOL)home dark:(BOOL)dark;
+ (NSColor *)borderForPerson:(nullable MGPersonSummary *)person dark:(BOOL)dark;
/// Couleur franche du sexe (petites cases, petits secteurs).
+ (NSColor *)accentForPerson:(nullable MGPersonSummary *)person dark:(BOOL)dark;
+ (NSColor *)textColorDark:(BOOL)dark;
+ (BOOL)isDarkAppearance:(NSAppearance *)appearance;
@end

NS_ASSUME_NONNULL_END
