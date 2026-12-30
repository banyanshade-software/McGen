//
//  MGTreeViewController.h
//  McGen
//
//  Onglet « Arbre » du panneau de gauche : porte la MGTreeView et ses infobulles.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"
#import "MGTreeView.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGTreeViewController : NSViewController

- (instancetype)initWithSession:(MGTreeSession *)session;

@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);
@property (nonatomic, readonly) MGTreeView *treeView;
@property (nonatomic, copy, nullable) NSMenu *_Nullable (^contextMenuProvider)(NSString *handle);
- (void)reloadData;

- (void)showPerson:(nullable NSString *)handle animated:(BOOL)animated;

/// Infobulle d'une personne : nom complet, naissance et décès (dates et lieux).
- (NSString *)tooltipForHandle:(NSString *)handle;

@end

NS_ASSUME_NONNULL_END
