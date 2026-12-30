//
//  MGObjectEditorViewController.h
//  McGen
//
//  Panneau de droite de la vue « Sources » : fiche modifiable d'une source, d'un dépôt, d'un
//  lieu, d'un média, d'une note ou d'une étiquette (L1.4).
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"
#import "MGObjectListViewController.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGObjectEditorViewController : NSViewController

- (instancetype)initWithSession:(MGTreeSession *)session;

/// Affiche un objet (nil : rien de choisi).
- (void)showObject:(nullable NSString *)handle kind:(MGObjectListKind)kind;
/// Formulaire vide pour créer un objet (sources, dépôts, lieux, étiquettes).
- (void)newObjectOfKind:(MGObjectListKind)kind;

@property (nonatomic, readonly, nullable) NSString *handle;
@property (nonatomic, readonly) MGObjectListKind kind;
/// Mode modification (stylo, ⌘E) ; la fiche est en lecture sinon. Le quitter abandonne les
/// modifications non enregistrées (utiliser -save pour les garder).
@property (nonatomic) BOOL editing;
/// Un objet est affiché et la base est modifiable.
@property (nonatomic, readonly) BOOL canEdit;
/// Entrée ou sortie du mode modification.
@property (nonatomic, copy, nullable) void (^editingChanged)(BOOL editing);
/// Des champs ont été modifiés depuis l'affichage.
@property (nonatomic, readonly) BOOL hasChanges;

/// Enregistre (une action annulable) ; NO si la saisie est refusée.
- (BOOL)save;

/// Après un enregistrement : l'objet (créé ou modifié).
@property (nonatomic, copy, nullable) void (^saved)(MGObjectListKind kind, NSString *handle);
/// Lien « Utilisé par » vers une personne.
@property (nonatomic, copy, nullable) void (^personChosen)(NSString *handle);

@end

NS_ASSUME_NONNULL_END
