// Maps3 — yangrandeza — MIT License

#import <Foundation/Foundation.h>

extern NSString * const M3TileCacheDidClearNotification;

@interface M3TileStore : NSObject
+ (instancetype)sharedStore;
- (void)clearTileCache;
- (NSData *)tileForTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y;
- (void)storeTile:(NSData *)data theme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y;
- (void)reloadPacks;
- (NSArray *)installedPacks;
- (NSString *)packsDirectory;
- (BOOL)deletePackWithID:(NSString *)packID;
- (NSArray *)search:(NSString *)query latitude:(double)latitude longitude:(double)longitude;
- (NSArray *)placesInCategory:(NSString *)category latitude:(double)latitude longitude:(double)longitude radius:(double)radius;
- (void)trimMemory;
@end
