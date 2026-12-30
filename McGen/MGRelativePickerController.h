//
//  MGRelativePickerController.h
//  McGen
//
//  Choix d'un proche à ajouter (père, mère, conjoint, enfant, frère ou sœur), en feuille : une
//  nouvelle personne (prénoms, nom pré-rempli, sexe) ou une personne existante (recherche dans
//  l'index) ; pour un enfant, choix de l'union quand la personne en a plusieurs.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MGRelativeKind) {
    MGRelativeKindFather,
    MGRelativeKindMother,
    MGRelativeKindSpouse,
    MGRelativeKindChild,
    MGRelativeKindSibling,
    MGRelativeKindNewPerson,   ///< personne sans lien
    MGRelativeKindParticipant, ///< participant d'un événement (témoin, parrain…)
};

@interface MGRelativeChoice : NSObject
/// Personne existante choisie, sinon nil (nouvelle personne).
@property (nonatomic, copy, nullable) NSString *existingHandle;
@property (nonatomic, copy) NSString *given;
@property (nonatomic, copy) NSString *surname;
@property (nonatomic) MGGender gender;
/// Union choisie pour un enfant (nil : la seule union, ou une nouvelle famille).
@property (nonatomic, copy, nullable) NSString *familyHandle;
@end

@interface MGRelativePickerController : NSWindowController <NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate>

/// `person` : la personne à qui l'on ajoute un proche (nil pour une nouvelle personne sans lien).
- (instancetype)initWithSession:(MGTreeSession *)session kind:(MGRelativeKind)kind person:(nullable NSString *)person;

- (void)beginSheetForWindow:(NSWindow *)window completion:(void (^)(MGRelativeChoice *_Nullable choice))completion;

/// Titre de la feuille (« Ajouter le père de Octave Testard »).
+ (NSString *)titleForKind:(MGRelativeKind)kind personName:(nullable NSString *)name;

@end

NS_ASSUME_NONNULL_END
