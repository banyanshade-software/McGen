//
//  MGFanViewController.h
//  McGen
//
//  Onglet « Roue » du panneau de gauche.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"
#import "MGFanView.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGFanViewController : NSViewController
- (instancetype)initWithSession:(MGTreeSession *)session;
@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);
/// Infobulles : celles de l'arbre (nom complet, naissance, décès).
@property (nonatomic, copy, nullable) NSString *_Nullable (^tooltipProvider)(NSString *handle);
@property (nonatomic, readonly) MGFanView *fanView;
- (void)showPerson:(nullable NSString *)handle animated:(BOOL)animated;
- (void)reloadData;
@end

NS_ASSUME_NONNULL_END
