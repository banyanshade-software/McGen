//
//  MGDateParser.h
//  McGenCore
//
//  Saisie des dates (L1.3) : texte en français → objet Date de Gramps, comme l'analyseur
//  français de Gramps (gramps/gen/datehandler/_date_fr.py), vérifié sur Fixtures/dates.
//  Le texte saisi est conservé dans « text », comme le fait l'éditeur de Gramps.
//
//  Formes reconnues : « 14 mai 1907 », « 1907-05-14 », « 14/05/1907 », « mai 1907 », « 1907 » ;
//  modificateurs « avant », « après », « vers » (« env. », « ca », « ~ »…), « de … », « à … » ;
//  intervalles « entre … et … », « de … à … » ; qualité « est. », « calc. » ; calendrier
//  « (julien) », « (révolutionnaire) ». En plus de Gramps : « 1er », « depuis », « jusqu'à »,
//  « estimé », les dates républicaines « 12 thermidor an IV » sans mention du calendrier.
//  Texte non reconnu : date « texte seul » (modificateur 6), comme Gramps.
//

#import <Foundation/Foundation.h>
#import "MGDate.h"

NS_ASSUME_NONNULL_BEGIN

@interface MGDateParser : NSObject

/// Objet Date de Gramps (JSON modifiable) pour le texte saisi ; date vide si le texte l'est.
+ (NSMutableDictionary *)dateJSONFromString:(NSString *)text;

/// Objet Date construit à partir de ses composantes (stop* pour les intervalles, modificateurs 4 et 5).
+ (NSMutableDictionary *)dateJSONWithCalendar:(MGCalendarType)calendar modifier:(MGDateModifier)modifier
                                      quality:(MGDateQuality)quality day:(NSInteger)day month:(NSInteger)month year:(NSInteger)year
                                      stopDay:(NSInteger)stopDay stopMonth:(NSInteger)stopMonth stopYear:(NSInteger)stopYear
                                         text:(NSString *)text;

/// La date est-elle valide dans son calendrier (jour et mois existants) ? 0 = composante inconnue.
+ (BOOL)isValidDay:(NSInteger)day month:(NSInteger)month year:(NSInteger)year calendar:(MGCalendarType)calendar;

@end

NS_ASSUME_NONNULL_END
