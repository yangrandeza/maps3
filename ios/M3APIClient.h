// Maps3 — yangrandeza — MIT License

#import <Foundation/Foundation.h>

typedef void (^M3JSONBlock)(id json, NSError *error);
typedef void (^M3DataBlock)(NSData *data, NSError *error);

@interface M3APIClient : NSObject
+ (instancetype)sharedClient;
- (NSString *)baseURLString;
- (BOOL)hasServer;
- (BOOL)networkLikelyReachable;
- (BOOL)tilesPaused;
- (void)health:(M3JSONBlock)completion;
- (void)search:(NSString *)query latitude:(double)latitude longitude:(double)longitude limit:(NSInteger)limit completion:(M3JSONBlock)completion;
- (void)poisAtLatitude:(double)latitude longitude:(double)longitude category:(NSString *)category radius:(NSInteger)radius completion:(M3JSONBlock)completion;
- (void)routeFromLatitude:(double)fromLat longitude:(double)fromLon toLatitude:(double)toLat longitude:(double)toLon completion:(M3JSONBlock)completion;
- (void)routeFromLatitude:(double)fromLat longitude:(double)fromLon toLatitude:(double)toLat longitude:(double)toLon timeout:(NSTimeInterval)timeout completion:(M3JSONBlock)completion;
- (void)listPacks:(M3JSONBlock)completion;
- (void)estimatePack:(NSDictionary *)body completion:(M3JSONBlock)completion;
- (void)createPack:(NSDictionary *)body completion:(M3JSONBlock)completion;
- (void)fetchTileTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y completion:(M3DataBlock)completion;
// Short-timeout variant used when an offline fallback tile is ready (patchy road-trip coverage).
- (void)fetchTileTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y timeout:(NSTimeInterval)timeout completion:(M3DataBlock)completion;
- (NSMutableURLRequest *)requestForPath:(NSString *)path method:(NSString *)method timeout:(NSTimeInterval)timeout;
@end
