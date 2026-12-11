// Maps3 — yangrandeza — MIT License

#import <Foundation/Foundation.h>

@interface M3Database : NSObject
+ (instancetype)sharedDatabase;
- (NSArray *)favorites;
- (void)addFavorite:(NSDictionary *)place;
- (void)removeFavorite:(NSString *)placeID;
- (NSArray *)savedRoutes;
- (void)saveRouteNamed:(NSString *)name archive:(NSDictionary *)archive;
- (void)deleteRoute:(NSString *)routeID;
- (void)setActiveRouteArchive:(NSDictionary *)archive;
- (NSDictionary *)activeRouteArchive;
@end
