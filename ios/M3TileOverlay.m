// Maps3 — yangrandeza — MIT License

#import "M3TileOverlay.h"
#import "M3APIClient.h"
#import "M3SunCalc.h"
#import "M3TileStore.h"

// Road trips have patchy coverage. Order of preference for every tile:
// 1. exact tile from an offline pack or the on-device cache (instant);
// 2. the server, with a short timeout when an offline fallback is ready;
// 3. an ancestor tile from a pack or the cache, cropped and scaled (overzoom),
//    so dead zones never show blank squares and never wait on the network.
static const NSTimeInterval M3TileTimeoutWithFallback = 3.5;
static const NSTimeInterval M3TileTimeoutNoFallback = 12.0;

@interface M3TileOverlay ()
@property (strong, nonatomic) NSCache *overzoomCache;
@end

@implementation M3TileOverlay

- (instancetype)init {
    self = [super initWithURLTemplate:@"http://127.0.0.1/tiles/{z}/{x}/{y}.png"];
    if (self) {
        self.minimumZ = 0;
        self.maximumZ = 19;
        self.tileSize = CGSizeMake(256, 256);
        self.canReplaceMapContent = YES;
        self.overzoomCache = [[NSCache alloc] init];
        self.overzoomCache.countLimit = 48;
    }
    return self;
}

- (NSData *)fallbackForTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y ancestor:(NSData *)ancestor depth:(NSInteger)depth {
    if (!ancestor.length) return nil;
    NSString *key = [NSString stringWithFormat:@"%@/%ld/%ld/%ld", theme, (long)z, (long)x, (long)y];
    NSData *cached = [self.overzoomCache objectForKey:key];
    if (cached.length) return cached;
    NSData *tile = [M3TileStore overzoomTile:ancestor depth:depth x:x y:y];
    if (tile.length) [self.overzoomCache setObject:tile forKey:key];
    return tile;
}

- (void)loadTileAtPath:(MKTileOverlayPath)path result:(void (^)(NSData *tileData, NSError *error))result {
    if (!result) return;
    NSString *theme = [[NSUserDefaults standardUserDefaults] stringForKey:@"m3.effectiveTheme"];
    if (![theme isEqualToString:@"dark"]) theme = @"light";
    NSInteger z = path.z;
    NSInteger x = path.x;
    NSInteger y = path.y;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        M3TileStore *store = [M3TileStore sharedStore];
        NSData *local = [store tileForTheme:theme z:z x:x y:y];
        if (local.length) {
            result(local, nil);
            return;
        }
        NSInteger depth = 0;
        NSData *ancestor = [store ancestorTileForTheme:theme z:z x:x y:y depth:&depth];
        M3APIClient *client = [M3APIClient sharedClient];
        if (![client hasServer] || [client tilesPaused]) {
            NSData *fallback = [self fallbackForTheme:theme z:z x:x y:y ancestor:ancestor depth:depth];
            if (fallback.length) result(fallback, nil);
            else result(nil, [NSError errorWithDomain:@"com.yangrandeza.maps3" code:0 userInfo:@{NSLocalizedDescriptionKey: @"offline"}]);
            return;
        }
        NSTimeInterval timeout = ancestor.length ? M3TileTimeoutWithFallback : M3TileTimeoutNoFallback;
        // Exactly one answer reaches MapKit: the network reply or the watchdog, whichever is first.
        __block BOOL answered = NO;
        NSObject *gate = [[NSObject alloc] init];
        BOOL (^claim)(void) = ^BOOL {
            @synchronized (gate) {
                if (answered) return NO;
                answered = YES;
                return YES;
            }
        };
        void (^fallBack)(NSError *) = ^(NSError *error) {
            NSData *fallback = [self fallbackForTheme:theme z:z x:x y:y ancestor:ancestor depth:depth];
            if (fallback.length) result(fallback, nil);
            else result(nil, error ?: [NSError errorWithDomain:@"com.yangrandeza.maps3" code:0 userInfo:@{NSLocalizedDescriptionKey: @"tile"}]);
        };
        if (ancestor.length) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((timeout + 0.75) * NSEC_PER_SEC)), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
                if (claim()) fallBack(nil);
            });
        }
        [client fetchTileTheme:theme z:z x:x y:y timeout:timeout completion:^(NSData *data, NSError *error) {
            if (data.length) [store storeTile:data theme:theme z:z x:x y:y];
            if (!claim()) return;
            if (data.length) {
                result(data, nil);
                return;
            }
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{ fallBack(error); });
        }];
    });
}

@end
