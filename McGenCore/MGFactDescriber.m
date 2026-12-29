//
//  MGFactDescriber.m
//  McGenCore
//

#import "MGFactDescriber.h"
#import "MGGrampsEnums.h"
#import "MGCalendar.h"

static NSString *Gendered(MGGender g, NSString *male, NSString *female, NSString *other)
{
    return g == MGGenderMale ? male : g == MGGenderFemale ? female : other;
}

@implementation MGFactDescriber

+ (NSString *)possessiveForRelative:(MGRelative)relative gender:(MGGender)gender
{
    switch (relative) {
        case MGRelativeChild: return Gendered(gender, @"son fils", @"sa fille", @"son enfant");
        case MGRelativeFather: return @"son père";
        case MGRelativeMother: return @"sa mère";
        case MGRelativeSpouse: return Gendered(gender, @"son époux", @"son épouse", @"son conjoint");
        case MGRelativeNone: return @"";
    }
    return @"";
}

+ (NSString *)titleForFact:(MGFact *)fact relativeGender:(MGGender)relativeGender
{
    NSString *type = fact.type.localizedName.length ? fact.type.localizedName : @"Événement";
    if (fact.origin == MGFactOriginContext) {
        NSString *rel = [self possessiveForRelative:fact.relative gender:relativeGender];
        // « Naissance de son fils », « Décès de sa mère ».
        return [NSString stringWithFormat:@"%@ de %@", type, rel];
    }
    if (fact.origin == MGFactOriginParticipant && fact.role.localizedName.length) {
        return [NSString stringWithFormat:@"%@ (%@)", type, fact.role.localizedName.localizedLowercaseString];
    }
    return type;
}

/// Date exploitable pour un âge : année connue, et précision (jour et mois connus, sans modificateur).
static BOOL DateParts(MGDate *d, int64_t *y, int64_t *m, int64_t *day, BOOL *exact)
{
    if (!d || d.sortValue == 0 || d.modifier == MGDateModifierTextOnly || d.year == 0) return NO;
    MGGregorianYMD(d.sortValue, y, m, day);
    *exact = d.modifier == MGDateModifierNone && d.quality == MGDateQualityNone && d.month != 0 && d.day != 0;
    return YES;
}

+ (NSString *)ageFromDate:(MGDate *)birth toDate:(MGDate *)date
{
    int64_t y1, m1, d1, y2, m2, d2;
    BOOL e1, e2;
    if (!DateParts(birth, &y1, &m1, &d1, &e1) || !DateParts(date, &y2, &m2, &d2, &e2)) return nil;
    if (date.sortValue < birth.sortValue) return nil;
    BOOL exact = e1 && e2;
    int64_t years = y2 - y1;
    if (m2 < m1 || (m2 == m1 && d2 < d1)) years--;
    if (!exact) {
        // Une date imprécise : différence des années seulement.
        int64_t approx = y2 - y1;
        if (approx <= 0) return nil;
        return [NSString stringWithFormat:@"environ %lld an%@", approx, approx > 1 ? @"s" : @""];
    }
    if (years == 0) {
        int64_t months = (y2 - y1) * 12 + (m2 - m1) - (d2 < d1 ? 1 : 0);
        if (months <= 0) {
            int64_t days = date.sortValue - birth.sortValue;
            return [NSString stringWithFormat:@"%lld jour%@", days, days > 1 ? @"s" : @""];
        }
        return [NSString stringWithFormat:@"%lld mois", months];
    }
    return [NSString stringWithFormat:@"%lld an%@", years, years > 1 ? @"s" : @""];
}

+ (NSString *)siblingLabelForGender:(MGGender)gender half:(BOOL)half
{
    if (half) return Gendered(gender, @"demi-frère", @"demi-sœur", @"demi-frère ou demi-sœur");
    return Gendered(gender, @"frère", @"sœur", @"frère ou sœur");
}

+ (NSString *)filiationLabel:(MGGrampsType *)relation gender:(MGGender)gender
{
    if (!relation || relation.value == MGChildRefBirth || relation.value == MGChildRefNone) return nil;
    switch (relation.value) {
        case MGChildRefAdopted: return Gendered(gender, @"adopté", @"adoptée", @"adopté(e)");
        case MGChildRefStepchild: return Gendered(gender, @"beau-fils", @"belle-fille", @"enfant du conjoint");
        case MGChildRefFoster: return Gendered(gender, @"placé", @"placée", @"placé(e)");
        case MGChildRefSponsored: return @"parrainage";
        case MGChildRefUnknown: return @"filiation inconnue";
        default: return relation.localizedName.length ? relation.localizedName.localizedLowercaseString : nil;
    }
}

+ (NSString *)genderLabel:(MGGender)gender
{
    switch (gender) {
        case MGGenderMale: return @"Homme";
        case MGGenderFemale: return @"Femme";
        case MGGenderOther: return @"Autre";
        case MGGenderUnknown: return @"Sexe inconnu";
    }
    return @"Sexe inconnu";
}

+ (NSString *)spouseLabelForGender:(MGGender)gender { return Gendered(gender, @"Époux", @"Épouse", @"Conjoint"); }

+ (NSString *)confidenceLabel:(NSInteger)confidence
{
    NSArray *labels = @[@"très faible", @"faible", @"normale", @"élevée", @"très élevée"];
    return (confidence >= 0 && confidence < (NSInteger)labels.count) ? labels[confidence] : @"";
}

@end
