//
//  MGModel.h
//  McGenCore
//
//  Objets Gramps 6 (primaires et secondaires). Chaque objet enveloppe son JSON d'origine
//  (cf. MGJSONObject) : seules les propriétés utiles à McGen sont exposées.
//

#import "MGJSONObject.h"
#import "MGGrampsType.h"
#import "MGDate.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MGGender) {
    MGGenderFemale = 0,
    MGGenderMale = 1,
    MGGenderUnknown = 2,
    MGGenderOther = 3,
};

/// Tables Gramps des objets primaires.
typedef NS_ENUM(NSInteger, MGObjectKind) {
    MGObjectKindPerson,
    MGObjectKindFamily,
    MGObjectKindEvent,
    MGObjectKindPlace,
    MGObjectKindSource,
    MGObjectKindCitation,
    MGObjectKindMedia,
    MGObjectKindNote,
    MGObjectKindRepository,
    MGObjectKindTag,
};

FOUNDATION_EXPORT NSString *MGTableNameForKind(MGObjectKind kind);   ///< "person", "family"…
FOUNDATION_EXPORT NSString *MGClassNameForKind(MGObjectKind kind);   ///< "Person", "Family"…
FOUNDATION_EXPORT NSArray<NSNumber *> *MGAllObjectKinds(void);

#pragma mark - Objets secondaires

@interface MGAttribute : MGJSONObject
@property (nonatomic, readonly, nullable) MGGrampsType *type;
@property (nonatomic, readonly) NSString *value;
@end

@interface MGSurname : MGJSONObject
@property (nonatomic, readonly) NSString *surname;
@property (nonatomic, readonly) NSString *prefix;
@property (nonatomic, readonly) NSString *connector;
@property (nonatomic, readonly, getter=isPrimary) BOOL primary;
@property (nonatomic, readonly, nullable) MGGrampsType *originType;
@end

@interface MGName : MGJSONObject
@property (nonatomic, readonly) NSString *firstName;
@property (nonatomic, readonly) NSString *call;
@property (nonatomic, readonly) NSString *nick;
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) NSString *suffix;
@property (nonatomic, readonly) NSArray<MGSurname *> *surnames;
/// Nom de famille principal (primary), sinon le premier ; chaîne vide si aucun.
@property (nonatomic, readonly) NSString *primarySurname;
/// Tous les noms de famille, avec préfixes et connecteurs (« de La Fontaine »).
@property (nonatomic, readonly) NSString *fullSurname;
@property (nonatomic, readonly, nullable) MGGrampsType *type;
@property (nonatomic, readonly, nullable) MGDate *date;
@end

@interface MGEventRef : MGJSONObject
@property (nonatomic, readonly) NSString *ref;
@property (nonatomic, readonly, nullable) MGGrampsType *role;
@property (nonatomic, readonly) NSArray<NSString *> *citationHandles;
@property (nonatomic, readonly) NSArray<NSString *> *noteHandles;
@property (nonatomic, readonly) NSArray<MGAttribute *> *attributes;
@end

@interface MGChildRef : MGJSONObject
@property (nonatomic, readonly) NSString *ref;
@property (nonatomic, readonly, nullable) MGGrampsType *fatherRelation;
@property (nonatomic, readonly, nullable) MGGrampsType *motherRelation;
@end

@interface MGPersonRef : MGJSONObject
@property (nonatomic, readonly) NSString *ref;
@property (nonatomic, readonly) NSString *relation;
@end

@interface MGMediaRef : MGJSONObject
@property (nonatomic, readonly) NSString *ref;
/// Zone recadrée : [x1, y1, x2, y2] en pourcentage (0–100) de l'image ; NO si image entière.
@property (nonatomic, readonly) BOOL hasRegion;
/// Zone recadrée normalisée (0–1, origine en haut à gauche) ; {0,0,1,1} si image entière.
@property (nonatomic, readonly) CGRect normalizedRegion;
@end

@interface MGPlaceRef : MGJSONObject
@property (nonatomic, readonly) NSString *ref;
@property (nonatomic, readonly, nullable) MGDate *date;
@end

@interface MGRepoRef : MGJSONObject
@property (nonatomic, readonly) NSString *ref;
@property (nonatomic, readonly) NSString *callNumber;
@property (nonatomic, readonly, nullable) MGGrampsType *mediaType;
@end

#pragma mark - Objets primaires

@interface MGGrampsObject : MGJSONObject
@property (nonatomic, readonly) NSString *handle;
@property (nonatomic, readonly) NSString *grampsID;
/// Horodatage de dernière modification (secondes Unix).
@property (nonatomic, readonly) NSInteger change;
@property (nonatomic, readonly, getter=isPrivate) BOOL privateRecord;
@property (nonatomic, readonly) NSArray<NSString *> *tagHandles;
+ (MGObjectKind)kind;
@end

@interface MGPerson : MGGrampsObject
@property (nonatomic, readonly) MGGender gender;
@property (nonatomic, readonly, nullable) MGName *primaryName;
@property (nonatomic, readonly) NSArray<MGName *> *alternateNames;
@property (nonatomic, readonly) NSArray<MGEventRef *> *eventRefs;
/// Index dans eventRefs de la naissance / du décès (-1 si non défini).
@property (nonatomic, readonly) NSInteger birthRefIndex;
@property (nonatomic, readonly) NSInteger deathRefIndex;
@property (nonatomic, readonly, nullable) MGEventRef *birthRef;
@property (nonatomic, readonly, nullable) MGEventRef *deathRef;
/// Familles dont la personne est un parent (conjoint).
@property (nonatomic, readonly) NSArray<NSString *> *familyHandles;
/// Familles dont la personne est un enfant.
@property (nonatomic, readonly) NSArray<NSString *> *parentFamilyHandles;
@property (nonatomic, readonly) NSArray<MGPersonRef *> *personRefs;
@property (nonatomic, readonly) NSArray<MGAttribute *> *attributes;
@property (nonatomic, readonly) NSArray<MGMediaRef *> *mediaRefs;
@property (nonatomic, readonly) NSArray<NSString *> *citationHandles;
@property (nonatomic, readonly) NSArray<NSString *> *noteHandles;
@end

@interface MGFamily : MGGrampsObject
@property (nonatomic, readonly, nullable) NSString *fatherHandle;
@property (nonatomic, readonly, nullable) NSString *motherHandle;
@property (nonatomic, readonly) NSArray<MGChildRef *> *childRefs;
@property (nonatomic, readonly) NSArray<NSString *> *childHandles;
@property (nonatomic, readonly, nullable) MGGrampsType *relationType;
@property (nonatomic, readonly) NSArray<MGEventRef *> *eventRefs;
@property (nonatomic, readonly) NSArray<MGAttribute *> *attributes;
@property (nonatomic, readonly) NSArray<MGMediaRef *> *mediaRefs;
@property (nonatomic, readonly) NSArray<NSString *> *citationHandles;
@property (nonatomic, readonly) NSArray<NSString *> *noteHandles;
/// L'autre parent de la famille (nil si inconnu ou si la personne n'est pas un parent).
- (nullable NSString *)spouseHandleOf:(NSString *)personHandle;
@end

@interface MGEvent : MGGrampsObject
@property (nonatomic, readonly, nullable) MGGrampsType *type;
@property (nonatomic, readonly, nullable) MGDate *date;
@property (nonatomic, readonly, nullable) NSString *placeHandle;
@property (nonatomic, readonly) NSString *eventDescription;
@property (nonatomic, readonly) NSArray<NSString *> *citationHandles;
@property (nonatomic, readonly) NSArray<NSString *> *noteHandles;
@property (nonatomic, readonly) NSArray<MGMediaRef *> *mediaRefs;
@property (nonatomic, readonly) NSArray<MGAttribute *> *attributes;
@end

@interface MGPlace : MGGrampsObject
/// Nom principal (name.value).
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSArray<NSString *> *alternateNames;
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly, nullable) MGGrampsType *placeType;
@property (nonatomic, readonly) NSArray<MGPlaceRef *> *placeRefs;
/// Lieu englobant principal (placeref_list[0]), comme la colonne enclosed_by.
@property (nonatomic, readonly, nullable) NSString *enclosingPlaceHandle;
/// Coordonnées telles que saisies dans Gramps (chaînes, éventuellement vides).
@property (nonatomic, readonly) NSString *latitudeString;
@property (nonatomic, readonly) NSString *longitudeString;
@property (nonatomic, readonly) NSString *code;
@property (nonatomic, readonly) NSArray<NSString *> *citationHandles;
@property (nonatomic, readonly) NSArray<NSString *> *noteHandles;
@property (nonatomic, readonly) NSArray<MGMediaRef *> *mediaRefs;
@end

@interface MGSource : MGGrampsObject
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) NSString *author;
@property (nonatomic, readonly) NSString *pubInfo;
@property (nonatomic, readonly) NSString *abbreviation;
@property (nonatomic, readonly) NSArray<MGRepoRef *> *repoRefs;
@property (nonatomic, readonly) NSArray<NSString *> *noteHandles;
@property (nonatomic, readonly) NSArray<MGMediaRef *> *mediaRefs;
@end

@interface MGCitation : MGGrampsObject
@property (nonatomic, readonly, nullable) NSString *sourceHandle;
/// Page, cote, n° d'acte…
@property (nonatomic, readonly) NSString *page;
/// Confiance 0 (très faible) à 4 (très élevée).
@property (nonatomic, readonly) NSInteger confidence;
@property (nonatomic, readonly, nullable) MGDate *date;
@property (nonatomic, readonly) NSArray<NSString *> *noteHandles;
@property (nonatomic, readonly) NSArray<MGMediaRef *> *mediaRefs;
@end

@interface MGMedia : MGGrampsObject
/// Chemin tel qu'enregistré (absolu, relatif au chemin de base des médias, ou URL).
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) NSString *mimeType;
@property (nonatomic, readonly) NSString *mediaDescription;
@property (nonatomic, readonly) NSString *checksum;
@property (nonatomic, readonly, nullable) MGDate *date;
@property (nonatomic, readonly) BOOL isImage;
@end

@interface MGNote : MGGrampsObject
@property (nonatomic, readonly) NSString *text;
@property (nonatomic, readonly, nullable) MGGrampsType *noteType;
/// 0 = texte continu, 1 = préformaté.
@property (nonatomic, readonly) NSInteger format;
@property (nonatomic, readonly) BOOL isTranscript;
@end

@interface MGRepository : MGGrampsObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly, nullable) MGGrampsType *type;
@end

@interface MGTag : MGGrampsObject
@property (nonatomic, readonly) NSString *name;
/// Couleur Gramps « #rrrrggggbbbb ».
@property (nonatomic, readonly) NSString *color;
@property (nonatomic, readonly) NSInteger priority;
@end

/// Classe Objective-C correspondant à un type d'objet primaire.
FOUNDATION_EXPORT Class MGClassForKind(MGObjectKind kind);

NS_ASSUME_NONNULL_END
