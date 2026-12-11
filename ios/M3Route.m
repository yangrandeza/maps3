// Maps3 — yangrandeza — MIT License

#import "M3Route.h"

@implementation M3Route

+ (M3Route *)routeWithPayload:(NSDictionary *)payload name:(NSString *)name destLat:(double)destLat destLon:(double)destLon {
    if (![payload isKindOfClass:[NSDictionary class]]) return nil;
    NSArray *pairs = payload[@"geometry"];
    if (![pairs isKindOfClass:[NSArray class]] || pairs.count < 2) return nil;
    NSMutableArray *usable = [NSMutableArray array];
    for (id pair in pairs) {
        if (![pair isKindOfClass:[NSArray class]] || [pair count] < 2) continue;
        [usable addObject:pair];
    }
    if (usable.count < 2) return nil;
    NSUInteger stride = usable.count > 1800 ? (usable.count / 1800) + 1 : 1;
    NSMutableArray *kept = [NSMutableArray array];
    for (NSUInteger i = 0; i < usable.count; i += stride) [kept addObject:usable[i]];
    if (kept.lastObject != usable.lastObject) [kept addObject:usable.lastObject];
    CLLocationCoordinate2D *coords = calloc(kept.count, sizeof(CLLocationCoordinate2D));
    if (!coords) return nil;
    for (NSUInteger i = 0; i < kept.count; i++) {
        coords[i].latitude = [kept[i][0] doubleValue];
        coords[i].longitude = [kept[i][1] doubleValue];
    }
    M3Route *route = [[M3Route alloc] init];
    route.name = name ?: @"";
    route.destLat = destLat;
    route.destLon = destLon;
    route.payload = payload;
    route.count = kept.count;
    route.coordinates = [NSData dataWithBytes:coords length:kept.count * sizeof(CLLocationCoordinate2D)];
    route.polyline = [MKPolyline polylineWithCoordinates:coords count:kept.count];
    NSMutableArray *cumulative = [NSMutableArray arrayWithObject:@0];
    double total = 0;
    for (NSUInteger i = 1; i < kept.count; i++) {
        total += M3Haversine(coords[i - 1].latitude, coords[i - 1].longitude, coords[i].latitude, coords[i].longitude);
        [cumulative addObject:@(total)];
    }
    route.cumulative = cumulative;
    route.steps = [route indexedStepsFrom:payload coordinates:coords count:kept.count];
    free(coords);
    return route;
}

- (NSArray *)indexedStepsFrom:(NSDictionary *)payload coordinates:(const CLLocationCoordinate2D *)coords count:(NSUInteger)count {
    NSMutableArray *steps = [NSMutableArray array];
    NSArray *raw = payload[@"steps"];
    if (![raw isKindOfClass:[NSArray class]]) return steps;
    for (NSDictionary *step in raw) {
        if (![step isKindOfClass:[NSDictionary class]]) continue;
        NSArray *location = step[@"location"];
        if (![location isKindOfClass:[NSArray class]] || location.count < 2) continue;
        double lat = [location[0] doubleValue];
        double lon = [location[1] doubleValue];
        NSUInteger nearest = 0;
        double best = 1e12;
        for (NSUInteger i = 0; i < count; i++) {
            double dist = M3Haversine(lat, lon, coords[i].latitude, coords[i].longitude);
            if (dist < best) {
                best = dist;
                nearest = i;
            }
        }
        NSMutableDictionary *copy = [step mutableCopy];
        copy[@"vertex"] = @(nearest);
        [steps addObject:copy];
    }
    return steps;
}

+ (M3Route *)routeWithArchive:(NSDictionary *)archive {
    if (![archive isKindOfClass:[NSDictionary class]]) return nil;
    return [self routeWithPayload:archive[@"payload"]
                             name:archive[@"name"]
                          destLat:[archive[@"destLat"] doubleValue]
                          destLon:[archive[@"destLon"] doubleValue]];
}

- (NSDictionary *)archive {
    return @{
        @"name": self.name ?: @"",
        @"destLat": @(self.destLat),
        @"destLon": @(self.destLon),
        @"payload": self.payload ?: @{}
    };
}

- (const CLLocationCoordinate2D *)coords {
    return (const CLLocationCoordinate2D *)self.coordinates.bytes;
}

- (M3Progress)progressForLatitude:(double)latitude longitude:(double)longitude {
    M3Progress progress;
    progress.pathDistance = 1e12;
    progress.vertex = 0;
    progress.remaining = 0;
    progress.maneuverDistance = 0;
    progress.stepIndex = NSNotFound;
    progress.nextIndex = NSNotFound;
    if (self.count == 0) return progress;
    M3PathHit hit = M3ProjectOntoPath(latitude, longitude, self.coords, self.count);
    progress.pathDistance = hit.distanceM;
    progress.vertex = hit.index;
    double traveled = [self.cumulative[hit.index] doubleValue];
    double total = [self.cumulative.lastObject doubleValue];
    progress.remaining = total > traveled ? total - traveled : 0;
    NSUInteger upcoming = NSNotFound;
    for (NSUInteger i = 0; i < self.steps.count; i++) {
        NSUInteger vertex = [self.steps[i][@"vertex"] unsignedIntegerValue];
        if (vertex > hit.index) {
            upcoming = i;
            break;
        }
    }
    if (upcoming == NSNotFound && self.steps.count) upcoming = self.steps.count - 1;
    progress.stepIndex = upcoming;
    if (upcoming != NSNotFound && upcoming + 1 < self.steps.count) progress.nextIndex = upcoming + 1;
    if (upcoming != NSNotFound) {
        NSUInteger vertex = [self.steps[upcoming][@"vertex"] unsignedIntegerValue];
        if (vertex < self.cumulative.count) {
            double at = [self.cumulative[vertex] doubleValue];
            progress.maneuverDistance = at > traveled ? at - traveled : 0;
        }
    }
    return progress;
}

- (NSDictionary *)stepAtIndex:(NSUInteger)index {
    if (index == NSNotFound || index >= self.steps.count) return nil;
    return self.steps[index];
}

- (NSArray *)maneuverPoints {
    NSMutableArray *points = [NSMutableArray array];
    const CLLocationCoordinate2D *coords = self.coords;
    if (self.count) [points addObject:@[@(coords[0].latitude), @(coords[0].longitude)]];
    NSArray *raw = [self.payload[@"steps"] isKindOfClass:[NSArray class]] ? self.payload[@"steps"] : @[];
    for (NSDictionary *step in raw) {
        if (![step isKindOfClass:[NSDictionary class]]) continue;
        NSArray *location = step[@"location"];
        if (![location isKindOfClass:[NSArray class]] || location.count < 2) continue;
        [points addObject:@[@([location[0] doubleValue]), @([location[1] doubleValue])]];
        if (points.count >= 2500) break;
    }
    if (self.count) [points addObject:@[@(coords[self.count - 1].latitude), @(coords[self.count - 1].longitude)]];
    return points;
}

- (NSArray *)sampledPoints:(NSUInteger)limit {
    if (limit < 2 || self.count == 0) return @[];
    NSUInteger stride = self.count > limit ? (self.count / limit) + 1 : 1;
    NSMutableArray *points = [NSMutableArray array];
    const CLLocationCoordinate2D *coords = self.coords;
    for (NSUInteger i = 0; i < self.count; i += stride) {
        [points addObject:@[@(coords[i].latitude), @(coords[i].longitude)]];
    }
    if (points.count) {
        NSArray *last = @[@(coords[self.count - 1].latitude), @(coords[self.count - 1].longitude)];
        if (![points.lastObject isEqualToArray:last]) [points addObject:last];
    }
    return points;
}

@end
