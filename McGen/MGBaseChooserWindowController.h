//
//  MGBaseChooserWindowController.h
//  McGen
//
//  Fenêtre de choix des bases, sur le modèle du gestionnaire de bases de Gramps
//  (specs détaillées § 6.1) : nom de l'arbre, dernière modification, verrou, iCloud.
//

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@class MGBaseChooserWindowController;

@protocol MGBaseChooserDelegate <NSObject>
- (void)baseChooser:(MGBaseChooserWindowController *)chooser didChooseTreeAtURL:(NSURL *)directoryURL;
- (void)baseChooserWantsOtherFolder:(MGBaseChooserWindowController *)chooser;
@end

@interface MGBaseChooserWindowController : NSWindowController

- (instancetype)initWithDatabasesDirectory:(NSURL *)databasesDirectoryURL;

@property (nonatomic, weak, nullable) id<MGBaseChooserDelegate> delegate;
@property (nonatomic, readonly) NSURL *databasesDirectoryURL;

/// Relit le répertoire des bases (verrous, dates).
- (void)reload;

@end

NS_ASSUME_NONNULL_END
