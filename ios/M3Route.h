// Maps3 — yangrandeza — MIT License

#import "M3Geo.h"
#import <MapKit/MapKit.h>

typedef struct {
    double pathDistance;
    NSUInteger vertex;
    double remaining;
    double maneuverDistance;
    NSUInteger stepIndex;
    NSUInteger nextIndex;
} M3Progress;

@interface M3Route : NSObject
@property (copy, nonatomic) NSString *name;
@property (assign, nonatomic) double destLat;
@property (assign, nonatomic) double destLon;
@property (copy, nonatomic) NSDictionary *payload;
@property (copy, nonatomic) NSArray *steps;
@property (strong, nonatomic) NSData *coordinates;
@property (assign, nonatomic) NSUInteger count;
@property (copy, nonatomic) NSArray *cumulative;
@property (strong, nonatomic) MKPolyline *polyline;

+ (M3Route *)routeWithPayload:(NSDictionary *)payload name:(NSString *)name destLat:(double)destLat destLon:(double)destLon;
+ (M3Route *)routeWithArchive:(NSDictionary *)archive;
- (NSDictionary *)archive;
- (M3Progress)progressForLatitude:(double)latitude longitude:(double)longitude;
- (NSDictionary *)stepAtIndex:(NSUInteger)index;
- (NSArray *)sampledPoints:(NSUInteger)limit;
// [lat, lon] of the origin, every maneuver (turn, roundabout, ramp, fork, exit) and the destination.
- (NSArray *)maneuverPoints;
@end
