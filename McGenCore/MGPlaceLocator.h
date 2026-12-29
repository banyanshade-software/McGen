//
//  MGPlaceLocator.h
//  McGenCore
//
//  Coordonnées des lieux (specs détaillées §6.8) : lecture des formats acceptés par Gramps
//  (conv_lat_lon de gramps/gen/utils/place.py : décimal, « 50:52:21.92 », « 50°52'21.92"N »,
//  « N50º52.3456' », « 12.5N »), et, pour un lieu sans coordonnées, celles du premier lieu
//  englobant qui en a (repère « approximatif »).
//

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

NS_ASSUME_NONNULL_BEGIN

@class MGGrampsDatabase;

@interface MGPlaceLocation : NSObject
@property (nonatomic, readonly) NSString *placeHandle;      ///< lieu demandé
@property (nonatomic, readonly) CLLocationCoordinate2D coordinate;
/// Coordonnées empruntées à un lieu englobant.
@property (nonatomic, readonly, getter=isApproximate) BOOL approximate;
@end

@interface MGPlaceLocator : NSObject

/// Conversion d'une latitude et d'une longitude saisies dans Gramps ; NO si l'une est illisible
/// ou hors limites (−90…90, −180…180).
+ (BOOL)parseLatitude:(NSString *)latitude longitude:(NSString *)longitude
           coordinate:(CLLocationCoordinate2D *_Nullable)coordinate;

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Coordonnées du lieu, ou du premier lieu englobant qui en a ; nil sinon.
- (nullable MGPlaceLocation *)locationOfPlace:(NSString *)placeHandle;

@end

NS_ASSUME_NONNULL_END
