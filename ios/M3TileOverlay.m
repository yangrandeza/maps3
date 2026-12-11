// Maps3 — yangrandeza — MIT License

#import "M3TileOverlay.h"
#import "M3APIClient.h"
#import "M3SunCalc.h"
#import "M3TileStore.h"

@implementation M3TileOverlay

- (instancetype)init {
    self = [super initWithURLTemplate:@"http://127.0.0.1/tiles/{z}/{x}/{y}.png"];
    if (self) {
        self.minimumZ = 0;
        self.maximumZ = 19;
        self.tileSize = CGSizeMake(256, 256);
        self.canReplaceMapContent = YES;
    }
    return self;
}

- (void)loadTileAtPath:(MKTileOverlayPath)path result:(void (^)(NSData *tileData, NSError *error))result {
    if (!result) return;
    NSString *theme = [[NSUserDefaults standardUserDefaults] stringForKey:@"m3.effectiveTheme"];
    if (![theme isEqualToString:@"dark"]) theme = @"light";
    NSInteger z = path.z;
    NSInteger x = path.x;
    NSInteger y = path.y;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        NSData *local = [[M3TileStore sharedStore] tileForTheme:theme z:z x:x y:y];
        if (local.length) {
            result(local, nil);
            return;
        }
        [[M3APIClient sharedClient] fetchTileTheme:theme z:z x:x y:y completion:^(NSData *data, NSError *error) {
            if (data.length) {
                [[M3TileStore sharedStore] storeTile:data theme:theme z:z x:x y:y];
                result(data, nil);
            } else {
                result(nil, error);
            }
        }];
    });
}

@end
