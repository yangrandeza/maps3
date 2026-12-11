// Maps3 — yangrandeza — MIT License

#import <CoreLocation/CoreLocation.h>
#import <Foundation/Foundation.h>

typedef struct {
    double distanceM;
    NSUInteger index;
} M3PathHit;

double M3Haversine(double lat1, double lon1, double lat2, double lon2);
M3PathHit M3ProjectOntoPath(double lat, double lon, const CLLocationCoordinate2D *coords, NSUInteger count);
NSString *M3SanitizeFTS(NSString *query);
