//
//  MGPersonEditViewController.h
//  McGen
//
//  Mode édition du panneau de droite (L1.2) : nom principal (prénoms, patronyme, prénom usuel,
//  surnom, titre, suffixe), sexe, noms alternatifs, filiation envers chaque famille parentale,
//  et ajout des proches. « Enregistrer » enregistre le tout en une action (annulable).
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGPersonEditViewController : NSViewController <NSTableViewDataSource, NSTableViewDelegate>

/// `handle` : personne à modifier.
- (instancetype)initWithSession:(MGTreeSession *)session personHandle:(NSString *)handle;

@property (nonatomic, readonly) NSString *personHandle;
/// Fin de l'édition : enregistrée (YES) ou abandonnée (NO).
@property (nonatomic, copy, nullable) void (^finished)(BOOL saved);
/// Ajout d'un proche demandé : « pere », « mere », « conjoint », « enfant », « fratrie ».
@property (nonatomic, copy, nullable) void (^relativeRequested)(NSString *request);

/// Enregistre (comme le bouton) ; NO si l'enregistrement a échoué.
- (BOOL)save;
- (void)cancel;

/// Libellés et valeurs des filiations (ChildRefType), dans l'ordre des menus.
+ (NSArray<NSArray *> *)relationChoices;
/// Types de nom (NameType) proposés pour un nom alternatif.
+ (NSArray<NSArray *> *)nameTypeChoices;

@end

NS_ASSUME_NONNULL_END
