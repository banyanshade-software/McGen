//
//  MGFactEditorController.h
//  McGen
//
//  Saisie d'un fait (L1.3), en feuille, en une seule fois : le fait (type, date, lieu,
//  description, union pour un événement familial, rôle), son acte (source, dépôt, cote,
//  confiance, transcription, image recadrée) et ses participants (témoins, parrains,
//  déclarants…). « Enregistrer » crée ou modifie tous les objets en une action annulable.
//

#import <Cocoa/Cocoa.h>
#import "MGTreeSession.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGFactEditorController : NSWindowController <NSComboBoxDataSource, NSComboBoxDelegate, NSTextFieldDelegate,
                                                        NSTableViewDataSource, NSTableViewDelegate>

/// Nouveau fait de la personne ; `type` : EventType de départ (12 naissance, 1 mariage…) ;
/// `family` : union pour un événement familial (nil : la première, ou une nouvelle).
- (instancetype)initWithSession:(MGTreeSession *)session person:(NSString *)person newEventOfType:(NSInteger)type
                         family:(nullable NSString *)family;

/// Fait existant : l'événement, tel que la personne y participe.
- (instancetype)initWithSession:(MGTreeSession *)session person:(NSString *)person event:(NSString *)event;

- (void)beginSheetForWindow:(NSWindow *)window completion:(nullable void (^)(BOOL saved))completion;

/// Événements familiaux (mariage, divorce, contrat…) : valeurs d'EventType 1 à 10.
+ (BOOL)isFamilyEventType:(NSInteger)type;

@end

NS_ASSUME_NONNULL_END
