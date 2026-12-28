//
//  MGGrampsEnums.h
//  McGenCore
//
//  Tables des types énumérés de Gramps (EventType, EventRoleType, NoteType…),
//  générées depuis les sources de Gramps par tools/gen-enums.py.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// { nom de classe Gramps : { valeur : @[libellé anglais (XML/GEDCOM), libellé français] } }
FOUNDATION_EXPORT NSDictionary<NSString *, NSDictionary<NSNumber *, NSArray<NSString *> *> *> *MGGrampsEnumTables(void);

/// Valeurs Gramps 6 des types les plus utilisés par McGen.
typedef NS_ENUM(NSInteger, MGEventTypeValue) {
    MGEventTypeUnknown = -1,
    MGEventTypeCustom = 0,
    MGEventTypeMarriage = 1,
    MGEventTypeMarriageSettlement = 2,
    MGEventTypeMarriageLicense = 3,
    MGEventTypeMarriageContract = 4,
    MGEventTypeMarriageBanns = 5,
    MGEventTypeEngagement = 6,
    MGEventTypeDivorce = 7,
    MGEventTypeBirth = 12,
    MGEventTypeDeath = 13,
    MGEventTypeAdultChristening = 14,
    MGEventTypeBaptism = 15,
    MGEventTypeBurial = 19,
    MGEventTypeCauseOfDeath = 20,
    MGEventTypeCensus = 21,
    MGEventTypeChristening = 22,
    MGEventTypeCremation = 24,
    MGEventTypeOccupation = 37,
    MGEventTypeResidence = 42,
    MGEventTypeStillbirth = 45,
};

typedef NS_ENUM(NSInteger, MGEventRoleValue) {
    MGEventRoleUnknown = -1,
    MGEventRoleCustom = 0,
    MGEventRolePrimary = 1,
    MGEventRoleClergy = 2,
    MGEventRoleCelebrant = 3,
    MGEventRoleAide = 4,
    MGEventRoleBride = 5,
    MGEventRoleGroom = 6,
    MGEventRoleWitness = 7,
    MGEventRoleFamily = 8,
    MGEventRoleInformant = 9,
    MGEventRoleGodparent = 10,
    MGEventRoleFather = 11,
    MGEventRoleMother = 12,
    MGEventRoleParent = 13,
    MGEventRoleChild = 14,
    MGEventRoleMultiple = 15,
    MGEventRoleFriend = 16,
    MGEventRoleNeighbor = 17,
    MGEventRoleOfficiator = 18,
};

typedef NS_ENUM(NSInteger, MGNoteTypeValue) {
    MGNoteTypeGeneral = 1,
    MGNoteTypeResearch = 2,
    MGNoteTypeTranscript = 3,
};

typedef NS_ENUM(NSInteger, MGFamilyRelValue) {
    MGFamilyRelMarried = 0,
    MGFamilyRelUnmarried = 1,
    MGFamilyRelCivilUnion = 2,
    MGFamilyRelUnknown = 3,
    MGFamilyRelCustom = 4,
};

typedef NS_ENUM(NSInteger, MGChildRefValue) {
    MGChildRefNone = 0,
    MGChildRefBirth = 1,
    MGChildRefAdopted = 2,
    MGChildRefStepchild = 3,
    MGChildRefSponsored = 4,
    MGChildRefFoster = 5,
    MGChildRefUnknown = 6,
    MGChildRefCustom = 7,
};

typedef NS_ENUM(NSInteger, MGPlaceTypeValue) {
    MGPlaceTypeUnknown = -1,
    MGPlaceTypeCustom = 0,
    MGPlaceTypeCountry = 1,
};

NS_ASSUME_NONNULL_END
