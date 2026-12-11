// Maps3 — yangrandeza — MIT License

#import "M3Geo.h"
#import <math.h>

double M3Haversine(double lat1, double lon1, double lat2, double lon2) {
    double p1 = lat1 * M_PI / 180.0;
    double p2 = lat2 * M_PI / 180.0;
    double dp = (lat2 - lat1) * M_PI / 180.0;
    double dl = (lon2 - lon1) * M_PI / 180.0;
    double a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2);
    if (a > 1) a = 1;
    return 2 * 6371000.0 * asin(sqrt(a));
}

static void M3ToMeters(double lat, double lon, double originLat, double *x, double *y) {
    double cosLat = cos(originLat * M_PI / 180.0);
    *x = lon * 111320.0 * cosLat;
    *y = lat * 110540.0;
}

M3PathHit M3ProjectOntoPath(double lat, double lon, const CLLocationCoordinate2D *coords, NSUInteger count) {
    M3PathHit hit;
    hit.distanceM = 1e12;
    hit.index = 0;
    if (!coords || count == 0) return hit;
    if (count == 1) {
        hit.distanceM = M3Haversine(lat, lon, coords[0].latitude, coords[0].longitude);
        hit.index = 0;
        return hit;
    }
    double px, py;
    M3ToMeters(lat, lon, lat, &px, &py);
    for (NSUInteger i = 0; i + 1 < count; i++) {
        double ax, ay, bx, by;
        M3ToMeters(coords[i].latitude, coords[i].longitude, lat, &ax, &ay);
        M3ToMeters(coords[i + 1].latitude, coords[i + 1].longitude, lat, &bx, &by);
        double dx = bx - ax;
        double dy = by - ay;
        double len2 = dx * dx + dy * dy;
        double t = len2 > 0.01 ? ((px - ax) * dx + (py - ay) * dy) / len2 : 0;
        if (t < 0) t = 0;
        if (t > 1) t = 1;
        double qx = ax + t * dx;
        double qy = ay + t * dy;
        double dist = hypot(px - qx, py - qy);
        if (dist < hit.distanceM) {
            hit.distanceM = dist;
            hit.index = t < 0.5 ? i : i + 1;
        }
    }
    return hit;
}

NSString *M3SanitizeFTS(NSString *query) {
    if (!query.length) return @"";
    NSCharacterSet *letters = [NSCharacterSet alphanumericCharacterSet];
    NSMutableString *clean = [NSMutableString string];
    for (NSUInteger i = 0; i < query.length; i++) {
        unichar ch = [query characterAtIndex:i];
        if ([letters characterIsMember:ch]) [clean appendFormat:@"%C", ch];
        else [clean appendString:@" "];
    }
    NSArray *parts = [clean componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *tokens = [NSMutableArray array];
    for (NSString *part in parts) {
        if (!part.length) continue;
        [tokens addObject:[part stringByAppendingString:@"*"]];
        if (tokens.count == 5) break;
    }
    return [tokens componentsJoinedByString:@" "];
}
