//
//  MGNavigationHistory.h
//  McGenCore
//
//  Personne active et historique de navigation (Précédent / Suivant), specs détaillées § 6.3.
//  La propriété `current` est observable (KVO).
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MGNavigationHistory : NSObject

/// Handle de la personne active (nil tant qu'aucune personne n'a été choisie).
@property (nonatomic, readonly, nullable) NSString *current;

@property (nonatomic, readonly) BOOL canGoBack;
@property (nonatomic, readonly) BOOL canGoForward;
@property (nonatomic, readonly) NSArray<NSString *> *backItems;     ///< du plus ancien au plus récent
@property (nonatomic, readonly) NSArray<NSString *> *forwardItems;  ///< du plus proche au plus lointain

/// Va à une personne : la personne courante passe dans « Précédent », « Suivant » est vidé.
/// Sans effet si c'est déjà la personne active.
- (void)goTo:(NSString *)handle;
/// Retourne la nouvelle personne active, ou nil si impossible.
- (nullable NSString *)goBack;
- (nullable NSString *)goForward;
/// Remplace la personne active sans toucher à l'historique (personne initiale).
- (void)resetTo:(nullable NSString *)handle;

@end

NS_ASSUME_NONNULL_END
