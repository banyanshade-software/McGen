//
//  MGFactService.h
//  McGenCore
//
//  Aplatissement des indirections de Gramps (specs détaillées §6.4) : pour une personne,
//  la liste de ses faits, chacun avec date, lieu, sources (source, dépôt, cote), transcriptions,
//  images et personnes liées, sans que l'interface ait à suivre EventRef → Event → Citation
//  → Source → Repository. Les événements familiaux (mariage…) apparaissent chez chacun des
//  deux conjoints. Également : la famille de la personne (parents, fratrie, unions, enfants).
//
//  Purement fonctionnel : entrée base + handle, sortie objets immuables.
//

#import <Foundation/Foundation.h>
#import "MGModel.h"

NS_ASSUME_NONNULL_BEGIN

@class MGGrampsDatabase;

typedef NS_ENUM(NSInteger, MGFactOrigin) {
    MGFactOriginPersonal,      ///< événement de la personne, rôle principal
    MGFactOriginFamily,        ///< événement d'une famille dont la personne est parent
    MGFactOriginParticipant,   ///< la personne y figure avec un autre rôle (témoin, parrain…)
    MGFactOriginContext,       ///< naissance ou décès d'un proche (enfant, parent, conjoint)
};

typedef NS_ENUM(NSInteger, MGRelative) {
    MGRelativeNone,
    MGRelativeChild,
    MGRelativeFather,
    MGRelativeMother,
    MGRelativeSpouse,
};

/// Une source d'un fait : citation et tout ce qu'elle référence.
@interface MGFactSource : NSObject
@property (nonatomic, readonly) MGCitation *citation;
@property (nonatomic, readonly, nullable) MGSource *source;
/// Premier dépôt de la source, et sa cote.
@property (nonatomic, readonly, nullable) MGRepository *repository;
@property (nonatomic, readonly) NSString *callNumber;
/// Page, n° d'acte (citation.page).
@property (nonatomic, readonly) NSString *page;
@property (nonatomic, readonly) NSInteger confidence;
@end

/// Une image (ou tout autre média) d'un acte, avec la zone à afficher.
@interface MGFactImage : NSObject
@property (nonatomic, readonly) MGMedia *media;
@property (nonatomic, readonly) MGMediaRef *mediaRef;
/// Citation qui porte l'image (nil si elle est attachée à l'événement).
@property (nonatomic, readonly, nullable) MGCitation *citation;
@end

/// Une personne liée à un fait, avec son rôle.
@interface MGFactParticipant : NSObject
@property (nonatomic, readonly) NSString *personHandle;
@property (nonatomic, readonly, nullable) MGGrampsType *role;
@end

@interface MGFact : NSObject
@property (nonatomic, readonly) MGEvent *event;
/// Référence de la personne (ou de la famille) vers l'événement.
@property (nonatomic, readonly, nullable) MGEventRef *eventRef;
/// Rôle de la personne (principal, témoin…) ; pour un fait familial, rôle de la famille.
@property (nonatomic, readonly, nullable) MGGrampsType *role;
@property (nonatomic, readonly) MGFactOrigin origin;
/// Famille (fait familial).
@property (nonatomic, readonly, nullable) MGFamily *family;
/// Conjoint dans cette famille (fait familial).
@property (nonatomic, readonly, nullable) NSString *spouseHandle;
/// Fait de contexte : le proche concerné et son lien.
@property (nonatomic, readonly, nullable) NSString *relativeHandle;
@property (nonatomic, readonly) MGRelative relative;

@property (nonatomic, readonly, nullable) MGDate *date;
@property (nonatomic, readonly, nullable) MGGrampsType *type;
@property (nonatomic, readonly, nullable) NSString *placeHandle;
@property (nonatomic, readonly) NSString *eventDescription;

/// Citations de l'événement et de la référence, sans doublon.
@property (nonatomic, readonly) NSArray<MGFactSource *> *sources;
/// Notes des citations, et notes de type transcription de l'événement et de la référence.
@property (nonatomic, readonly) NSArray<MGNote *> *transcriptions;
/// Autres notes de l'événement et de la référence.
@property (nonatomic, readonly) NSArray<MGNote *> *notes;
/// Médias des citations, puis de l'événement.
@property (nonatomic, readonly) NSArray<MGFactImage *> *images;
/// Autres personnes de l'événement (conjoint, époux, témoins…), hors la personne elle-même.
@property (nonatomic, readonly) NSArray<MGFactParticipant *> *participants;

@property (nonatomic, readonly) BOOL isPrimary;   ///< rôle principal ou familial
@end

#pragma mark - Famille

@interface MGParentFamily : NSObject
@property (nonatomic, readonly) MGFamily *family;
@property (nonatomic, readonly, nullable) NSString *fatherHandle;
@property (nonatomic, readonly, nullable) NSString *motherHandle;
/// Filiation envers le père et la mère (naissance, adoption…), d'après la référence d'enfant.
@property (nonatomic, readonly, nullable) MGGrampsType *fatherRelation;
@property (nonatomic, readonly, nullable) MGGrampsType *motherRelation;
@end

@interface MGSibling : NSObject
@property (nonatomic, readonly) NSString *personHandle;
/// Demi-frère ou demi-sœur : un seul parent en commun.
@property (nonatomic, readonly, getter=isHalf) BOOL half;
@property (nonatomic, readonly) MGFamily *family;
@end

@interface MGUnion : NSObject
@property (nonatomic, readonly) MGFamily *family;
@property (nonatomic, readonly, nullable) NSString *spouseHandle;
/// Mariage (ou à défaut un autre événement d'union) de la famille.
@property (nonatomic, readonly, nullable) MGFact *marriage;
@property (nonatomic, readonly) NSArray<NSString *> *childHandles;
@end

@interface MGFamilyInfo : NSObject
@property (nonatomic, readonly) NSArray<MGParentFamily *> *parentFamilies;
/// Frères et sœurs, puis demi-frères et demi-sœurs, par date de naissance.
@property (nonatomic, readonly) NSArray<MGSibling *> *siblings;
@property (nonatomic, readonly) NSArray<MGUnion *> *unions;
@end

#pragma mark - Actes et professions

typedef NS_ENUM(NSInteger, MGActKind) {
    MGActKindBirth,      ///< naissance, à défaut baptême
    MGActKindMarriage,   ///< mariage de la première union
    MGActKindDeath,      ///< décès, à défaut inhumation
    MGActKindOther,
};

/// Un acte à montrer en tête de fiche : le fait et sa première image (l'un ou l'autre peut manquer).
@interface MGActSlot : NSObject
@property (nonatomic, readonly) MGActKind kind;
@property (nonatomic, readonly, nullable) MGFact *fact;
@property (nonatomic, readonly, nullable) MGFactImage *image;
@end

@interface MGPersonActs : NSObject
/// Toujours trois cases : naissance/baptême, mariage, décès.
@property (nonatomic, readonly) NSArray<MGActSlot *> *keyActs;
/// Images des autres faits de la personne (et médias attachés directement à la personne),
/// sans doublon ni image déjà montrée dans une case.
@property (nonatomic, readonly) NSArray<MGActSlot *> *otherActs;
@end

/// Une profession : événement « Profession » ou attribut « Profession ».
@interface MGOccupation : NSObject
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly, nullable) MGFact *fact;
@end

#pragma mark - Service

@interface MGFactService : NSObject

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) MGGrampsDatabase *database;

/// Faits de la personne, triés par date ; les faits sans date à la fin, dans l'ordre logique
/// (naissance, baptême… décès, inhumation). `includeContext` : naissance et décès des enfants,
/// décès des parents et des conjoints.
- (NSArray<MGFact *> *)factsForPersonHandle:(NSString *)handle includeContext:(BOOL)includeContext;

/// Fait de la personne pour une référence donnée (naissance, décès…).
- (nullable MGFact *)factForEventRef:(MGEventRef *)ref personHandle:(NSString *)handle;

- (MGFamilyInfo *)familyInfoForPersonHandle:(NSString *)handle;

/// Actes de la personne. `facts` : faits déjà calculés (sans contexte), ou nil.
- (MGPersonActs *)actsForPersonHandle:(NSString *)handle facts:(nullable NSArray<MGFact *> *)facts;

/// Professions (événements puis attributs), dans l'ordre chronologique.
- (NSArray<MGOccupation *> *)occupationsForPersonHandle:(NSString *)handle facts:(nullable NSArray<MGFact *> *)facts;

/// Ordre logique d'un type d'événement quand la date manque (naissance d'abord, inhumation à la fin).
+ (NSInteger)logicalOrderOfEventType:(NSInteger)type;

@end

NS_ASSUME_NONNULL_END
