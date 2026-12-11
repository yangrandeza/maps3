// Maps3 — yangrandeza — MIT License

#import <Foundation/Foundation.h>

extern NSString * const M3TileCacheDidClearNotification;

@interface M3TileStore : NSObject
+ (instancetype)sharedStore;
- (void)clearTileCache;
- (NSData *)tileForTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y;
// Nearest ancestor tile (z-1 .. z-8) from packs or the cache, for offline overzoom.
- (NSData *)ancestorTileForTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y depth:(NSInteger *)depth;
// Crops the matching sub-square of an ancestor tile and scales it to a full tile (PNG).
+ (NSData *)overzoomTile:(NSData *)ancestor depth:(NSInteger)depth x:(NSInteger)x y:(NSInteger)y;
- (void)storeTile:(NSData *)data theme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y;
- (void)reloadPacks;
- (NSArray *)installedPacks;
- (NSString *)packsDirectory;
- (BOOL)deletePackWithID:(NSString *)packID;
- (NSArray *)search:(NSString *)query latitude:(double)latitude longitude:(double)longitude;
- (NSArray *)placesInCategory:(NSString *)category latitude:(double)latitude longitude:(double)longitude radius:(double)radius;
- (void)trimMemory;
@end
