//
//  MGPersonAccessibilityElement.h
//  McGen
//
//  VoiceOver (L1.7) : une personne dessinée dans une vue (case de l'arbre, secteur de la roue),
//  annoncée comme un bouton (« Anatole TESTARD, 1907–1985, père ») ; l'activer revient à cliquer.
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGPersonAccessibilityElement : NSAccessibilityElement

+ (instancetype)elementWithHandle:(NSString *)handle label:(NSString *)label frameInView:(NSRect)frame
                           parent:(NSView *)parent press:(void (^)(NSString *handle))press;

@property (nonatomic, readonly) NSString *handle;

@end

NS_ASSUME_NONNULL_END
