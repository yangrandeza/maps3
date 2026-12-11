// Maps3 — yangrandeza — MIT License

#import <Foundation/Foundation.h>

@interface M3OfflineRouter : NSObject
+ (void)routeFromLatitude:(double)fromLat
                longitude:(double)fromLon
               toLatitude:(double)toLat
              toLongitude:(double)toLon
                 language:(NSString *)language
               completion:(void (^)(NSDictionary *payload, NSError *error))completion;
@end
