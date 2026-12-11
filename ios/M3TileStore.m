// Maps3 — yangrandeza — MIT License

#import "M3TileStore.h"
#import "M3Geo.h"
#import <sqlite3.h>
#import <UIKit/UIKit.h>

static const NSUInteger M3TileCacheMaxBytes = 64 * 1024 * 1024;
static const NSInteger M3CurrentTileCacheVersion = 2;
static void *M3TileQueueKey = &M3TileQueueKey;
static const NSInteger M3OverzoomMaxLevels = 8;

NSString * const M3TileCacheDidClearNotification = @"M3TileCacheDidClearNotification";

@interface M3TileStore ()
@property (strong, nonatomic) dispatch_queue_t queue;
@property (assign, nonatomic) sqlite3 *cache;
@property (strong, nonatomic) NSMutableArray *packDBs;
@property (assign, nonatomic) NSInteger tick;
@end

@implementation M3TileStore

+ (instancetype)sharedStore {
    static M3TileStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [[M3TileStore alloc] init]; });
    return store;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.queue = dispatch_queue_create("com.yangrandeza.maps3.tiles", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(self.queue, M3TileQueueKey, M3TileQueueKey, NULL);
        self.packDBs = [NSMutableArray array];
        dispatch_sync(self.queue, ^{
            [self openCache];
            [self openPacks];
        });
    }
    return self;
}

- (void)sync:(dispatch_block_t)block {
    if (dispatch_get_specific(M3TileQueueKey)) block();
    else dispatch_sync(self.queue, block);
}

- (NSString *)documents {
    return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
}

- (NSString *)packsDirectory {
    NSString *path = [self.documents stringByAppendingPathComponent:@"Packs"];
    [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    return path;
}

- (void)openCache {
    NSString *path = [self.documents stringByAppendingPathComponent:@"tile-cache.sqlite"];
    if (sqlite3_open(path.UTF8String, &_cache) != SQLITE_OK) {
        if (self.cache) sqlite3_close(self.cache);
        self.cache = NULL;
        return;
    }
    sqlite3_busy_timeout(self.cache, 2000);
    sqlite3_exec(self.cache, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;", NULL, NULL, NULL);
    sqlite3_exec(self.cache,
        "CREATE TABLE IF NOT EXISTS tiles ("
        "theme TEXT NOT NULL, z INTEGER NOT NULL, x INTEGER NOT NULL, y INTEGER NOT NULL, "
        "data BLOB NOT NULL, size INTEGER NOT NULL, last_access INTEGER NOT NULL, "
        "PRIMARY KEY (theme, z, x, y));",
        NULL, NULL, NULL);
    NSInteger stored = [[NSUserDefaults standardUserDefaults] integerForKey:@"m3.tileCacheVersion"];
    if (stored < M3CurrentTileCacheVersion) {
        [self deleteCachedTiles];
        [[NSUserDefaults standardUserDefaults] setInteger:M3CurrentTileCacheVersion forKey:@"m3.tileCacheVersion"];
        [self publishCacheCleared];
    }
}

- (void)deleteCachedTiles {
    if (!self.cache) return;
    sqlite3_exec(self.cache, "DELETE FROM tiles;", NULL, NULL, NULL);
    sqlite3_exec(self.cache, "VACUUM;", NULL, NULL, NULL);
}

- (void)publishCacheCleared {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:M3TileCacheDidClearNotification object:self];
    });
}

- (void)clearTileCache {
    [self sync:^{ [self deleteCachedTiles]; }];
    [self publishCacheCleared];
}

- (void)closePacks {
    for (NSValue *value in self.packDBs) {
        sqlite3 *db = value.pointerValue;
        if (db) sqlite3_close(db);
    }
    [self.packDBs removeAllObjects];
}

- (void)openPacks {
    [self closePacks];
    NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[self packsDirectory] error:nil];
    for (NSString *name in files) {
        if (![name.lowercaseString hasSuffix:@".maps3pack"]) continue;
        NSString *path = [[self packsDirectory] stringByAppendingPathComponent:name];
        sqlite3 *db = NULL;
        if (sqlite3_open_v2(path.UTF8String, &db, SQLITE_OPEN_READONLY, NULL) != SQLITE_OK) {
            if (db) sqlite3_close(db);
            continue;
        }
        sqlite3_exec(db, "PRAGMA query_only=ON;", NULL, NULL, NULL);
        [self.packDBs addObject:[NSValue valueWithPointer:db]];
    }
}

- (void)reloadPacks {
    [self sync:^{ [self openPacks]; }];
}

- (NSData *)tileForTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y {
    __block NSData *data = nil;
    [self sync:^{
        data = [self tileInPacks:theme z:z x:x y:y];
        if (!data) data = [self tileInCache:theme z:z x:x y:y];
    }];
    return data;
}

- (NSData *)ancestorTileForTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y depth:(NSInteger *)depth {
    __block NSData *data = nil;
    __block NSInteger found = 0;
    [self sync:^{
        for (NSInteger d = 1; d <= M3OverzoomMaxLevels && z - d >= 0; d++) {
            NSInteger pz = z - d;
            NSInteger px = x >> d;
            NSInteger py = y >> d;
            NSData *tile = [self tileInPacks:theme z:pz x:px y:py];
            if (!tile.length) tile = [self tileInCache:theme z:pz x:px y:py];
            if (tile.length) {
                data = tile;
                found = d;
                break;
            }
        }
    }];
    if (depth) *depth = found;
    return data;
}

+ (NSData *)overzoomTile:(NSData *)ancestor depth:(NSInteger)depth x:(NSInteger)x y:(NSInteger)y {
    if (!ancestor.length || depth < 1 || depth > M3OverzoomMaxLevels) return nil;
    NSData *result = nil;
    @autoreleasepool {
        UIImage *image = [UIImage imageWithData:ancestor];
        CGImageRef source = image.CGImage;
        if (!source) return nil;
        size_t width = CGImageGetWidth(source);
        size_t height = CGImageGetHeight(source);
        if (width == 0 || height == 0) return nil;
        NSInteger cells = (NSInteger)1 << depth;
        NSInteger col = x - ((x >> depth) << depth);
        NSInteger row = y - ((y >> depth) << depth);
        CGFloat cellW = (CGFloat)width / (CGFloat)cells;
        CGFloat cellH = (CGFloat)height / (CGFloat)cells;
        CGRect rect = CGRectMake(floor(col * cellW), floor(row * cellH), MAX(1.0, ceil(cellW)), MAX(1.0, ceil(cellH)));
        CGImageRef sub = CGImageCreateWithImageInRect(source, rect);
        if (!sub) return nil;
        size_t side = width >= 512 ? 512 : 256;
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(NULL, side, side, 8, side * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        if (!context) {
            CGImageRelease(sub);
            return nil;
        }
        CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
        CGContextDrawImage(context, CGRectMake(0, 0, side, side), sub);
        CGImageRelease(sub);
        CGImageRef output = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
        if (!output) return nil;
        result = UIImagePNGRepresentation([UIImage imageWithCGImage:output]);
        CGImageRelease(output);
    }
    return result;
}

- (NSData *)blobFromStatement:(sqlite3_stmt *)stmt column:(int)column {
    const void *bytes = sqlite3_column_blob(stmt, column);
    int length = sqlite3_column_bytes(stmt, column);
    if (!bytes || length <= 0) return nil;
    return [NSData dataWithBytes:bytes length:(NSUInteger)length];
}

- (NSData *)tileInPacks:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y {
    const char *sql = "SELECT data FROM tiles WHERE theme=? AND z=? AND x=? AND y=?";
    for (NSValue *value in self.packDBs) {
        sqlite3_stmt *stmt = NULL;
        sqlite3 *db = value.pointerValue;
        if (sqlite3_prepare_v2(db, sql, -1, &stmt, NULL) != SQLITE_OK) continue;
        [self bindText:theme stmt:stmt index:1];
        sqlite3_bind_int(stmt, 2, (int)z);
        sqlite3_bind_int(stmt, 3, (int)x);
        sqlite3_bind_int(stmt, 4, (int)y);
        NSData *data = nil;
        if (sqlite3_step(stmt) == SQLITE_ROW) data = [self blobFromStatement:stmt column:0];
        sqlite3_finalize(stmt);
        if (data.length) return data;
    }
    return nil;
}

- (NSData *)tileInCache:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y {
    if (!self.cache) return nil;
    sqlite3_stmt *stmt = NULL;
    const char *sql = "SELECT data FROM tiles WHERE theme=? AND z=? AND x=? AND y=?";
    if (sqlite3_prepare_v2(self.cache, sql, -1, &stmt, NULL) != SQLITE_OK) return nil;
    [self bindText:theme stmt:stmt index:1];
    sqlite3_bind_int(stmt, 2, (int)z);
    sqlite3_bind_int(stmt, 3, (int)x);
    sqlite3_bind_int(stmt, 4, (int)y);
    NSData *data = nil;
    if (sqlite3_step(stmt) == SQLITE_ROW) data = [self blobFromStatement:stmt column:0];
    sqlite3_finalize(stmt);
    if (data) {
        self.tick += 1;
        sqlite3_stmt *touch = NULL;
        if (sqlite3_prepare_v2(self.cache, "UPDATE tiles SET last_access=? WHERE theme=? AND z=? AND x=? AND y=?", -1, &touch, NULL) == SQLITE_OK) {
            sqlite3_bind_int(touch, 1, (int)self.tick);
            [self bindText:theme stmt:touch index:2];
            sqlite3_bind_int(touch, 3, (int)z);
            sqlite3_bind_int(touch, 4, (int)x);
            sqlite3_bind_int(touch, 5, (int)y);
            sqlite3_step(touch);
            sqlite3_finalize(touch);
        }
    }
    return data;
}

- (void)storeTile:(NSData *)data theme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y {
    if (!data.length || !theme.length) return;
    [self sync:^{
        if (!self.cache) return;
        self.tick += 1;
        sqlite3_stmt *stmt = NULL;
        const char *sql = "INSERT OR REPLACE INTO tiles(theme, z, x, y, data, size, last_access) VALUES (?, ?, ?, ?, ?, ?, ?)";
        if (sqlite3_prepare_v2(self.cache, sql, -1, &stmt, NULL) != SQLITE_OK) return;
        [self bindText:theme stmt:stmt index:1];
        sqlite3_bind_int(stmt, 2, (int)z);
        sqlite3_bind_int(stmt, 3, (int)x);
        sqlite3_bind_int(stmt, 4, (int)y);
        sqlite3_bind_blob(stmt, 5, data.bytes, (int)data.length, SQLITE_TRANSIENT);
        sqlite3_bind_int(stmt, 6, (int)data.length);
        sqlite3_bind_int(stmt, 7, (int)self.tick);
        sqlite3_step(stmt);
        sqlite3_finalize(stmt);
        [self evict];
    }];
}

- (void)evict {
    sqlite3_stmt *sum = NULL;
    if (sqlite3_prepare_v2(self.cache, "SELECT COALESCE(SUM(size), 0) FROM tiles", -1, &sum, NULL) != SQLITE_OK) return;
    sqlite3_int64 total = 0;
    if (sqlite3_step(sum) == SQLITE_ROW) total = sqlite3_column_int64(sum, 0);
    sqlite3_finalize(sum);
    int guard = 0;
    while (total > (sqlite3_int64)M3TileCacheMaxBytes && guard < 40) {
        sqlite3_stmt *oldest = NULL;
        if (sqlite3_prepare_v2(self.cache, "SELECT rowid, size FROM tiles ORDER BY last_access ASC LIMIT 1", -1, &oldest, NULL) != SQLITE_OK) break;
        if (sqlite3_step(oldest) != SQLITE_ROW) {
            sqlite3_finalize(oldest);
            break;
        }
        sqlite3_int64 rowid = sqlite3_column_int64(oldest, 0);
        sqlite3_int64 size = sqlite3_column_int64(oldest, 1);
        sqlite3_finalize(oldest);
        sqlite3_stmt *drop = NULL;
        if (sqlite3_prepare_v2(self.cache, "DELETE FROM tiles WHERE rowid=?", -1, &drop, NULL) == SQLITE_OK) {
            sqlite3_bind_int64(drop, 1, rowid);
            sqlite3_step(drop);
            sqlite3_finalize(drop);
        }
        total -= size;
        guard += 1;
    }
}

- (NSArray *)installedPacks {
    NSMutableArray *packs = [NSMutableArray array];
    [self sync:^{
        NSString *dir = [self packsDirectory];
        NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *name in files) {
            if (![name.lowercaseString hasSuffix:@".maps3pack"]) continue;
            NSString *path = [dir stringByAppendingPathComponent:name];
            NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
            NSString *packID = [name stringByDeletingPathExtension];
            NSMutableDictionary *info = [@{
                @"id": packID,
                @"title": packID,
                @"path": path,
                @"bytes": attrs[NSFileSize] ?: @0
            } mutableCopy];
            sqlite3 *db = NULL;
            if (sqlite3_open_v2(path.UTF8String, &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
                sqlite3_stmt *stmt = NULL;
                if (sqlite3_prepare_v2(db, "SELECT name, value FROM metadata", -1, &stmt, NULL) == SQLITE_OK) {
                    while (sqlite3_step(stmt) == SQLITE_ROW) {
                        NSString *key = [self text:stmt column:0];
                        NSString *value = [self text:stmt column:1];
                        if ([key isEqualToString:@"title"] && value.length) info[@"title"] = value;
                        if ([key isEqualToString:@"min_zoom"]) info[@"min_zoom"] = value;
                        if ([key isEqualToString:@"max_zoom"]) info[@"max_zoom"] = value;
                    }
                    sqlite3_finalize(stmt);
                }
                sqlite3_close(db);
            }
            [packs addObject:info];
        }
    }];
    return packs;
}

- (BOOL)deletePackWithID:(NSString *)packID {
    if (!packID.length) return NO;
    __block BOOL ok = NO;
    [self sync:^{
        [self closePacks];
        NSString *path = [[self packsDirectory] stringByAppendingPathComponent:[packID stringByAppendingString:@".maps3pack"]];
        NSError *error = nil;
        ok = [[NSFileManager defaultManager] removeItemAtPath:path error:&error] || ![[NSFileManager defaultManager] fileExistsAtPath:path];
        [self openPacks];
    }];
    return ok;
}

- (NSArray *)search:(NSString *)query latitude:(double)latitude longitude:(double)longitude {
    NSString *match = M3SanitizeFTS(query);
    if (!match.length) return @[];
    NSMutableArray *rows = [NSMutableArray array];
    [self sync:^{
        const char *sql =
            "SELECT p.osm_id, p.name, p.category, p.address, p.lat, p.lon "
            "FROM pois_fts JOIN pois p ON p.id = pois_fts.docid "
            "WHERE pois_fts MATCH ? LIMIT 30";
        for (NSValue *value in self.packDBs) {
            sqlite3_stmt *stmt = NULL;
            if (sqlite3_prepare_v2(value.pointerValue, sql, -1, &stmt, NULL) != SQLITE_OK) continue;
            [self bindText:match stmt:stmt index:1];
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                NSDictionary *place = [self placeFromStatement:stmt latitude:latitude longitude:longitude];
                if (place) [rows addObject:place];
            }
            sqlite3_finalize(stmt);
        }
    }];
    return [self ranked:rows limit:30];
}

- (NSArray *)placesInCategory:(NSString *)category latitude:(double)latitude longitude:(double)longitude radius:(double)radius {
    if (!category.length) return @[];
    double delta = radius / 111320.0;
    NSMutableArray *rows = [NSMutableArray array];
    [self sync:^{
        const char *sql =
            "SELECT osm_id, name, category, address, lat, lon FROM pois "
            "WHERE category=? AND lat BETWEEN ? AND ? AND lon BETWEEN ? AND ? LIMIT 400";
        for (NSValue *value in self.packDBs) {
            sqlite3_stmt *stmt = NULL;
            if (sqlite3_prepare_v2(value.pointerValue, sql, -1, &stmt, NULL) != SQLITE_OK) continue;
            [self bindText:category stmt:stmt index:1];
            sqlite3_bind_double(stmt, 2, latitude - delta);
            sqlite3_bind_double(stmt, 3, latitude + delta);
            sqlite3_bind_double(stmt, 4, longitude - delta);
            sqlite3_bind_double(stmt, 5, longitude + delta);
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                NSDictionary *place = [self placeFromStatement:stmt latitude:latitude longitude:longitude];
                if (place && [place[@"distance_m"] doubleValue] <= radius) [rows addObject:place];
            }
            sqlite3_finalize(stmt);
        }
    }];
    return [self ranked:rows limit:40];
}

- (NSDictionary *)placeFromStatement:(sqlite3_stmt *)stmt latitude:(double)latitude longitude:(double)longitude {
    double lat = sqlite3_column_double(stmt, 4);
    double lon = sqlite3_column_double(stmt, 5);
    return @{
        @"id": [self text:stmt column:0],
        @"name": [self text:stmt column:1],
        @"category": [self text:stmt column:2],
        @"address": [self text:stmt column:3],
        @"lat": @(lat),
        @"lon": @(lon),
        @"distance_m": @(M3Haversine(latitude, longitude, lat, lon)),
        @"source": @"local"
    };
}

- (NSArray *)ranked:(NSArray *)rows limit:(NSUInteger)limit {
    NSArray *sorted = [rows sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        double da = [a[@"distance_m"] doubleValue];
        double db = [b[@"distance_m"] doubleValue];
        if (da < db) return NSOrderedAscending;
        if (da > db) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    if (sorted.count > limit) return [sorted subarrayWithRange:NSMakeRange(0, limit)];
    return sorted;
}

- (void)trimMemory {
    [self sync:^{
        if (self.cache) sqlite3_db_release_memory(self.cache);
        for (NSValue *value in self.packDBs) sqlite3_db_release_memory(value.pointerValue);
    }];
}

- (NSString *)text:(sqlite3_stmt *)stmt column:(int)column {
    const unsigned char *raw = sqlite3_column_text(stmt, column);
    if (!raw) return @"";
    return [NSString stringWithUTF8String:(const char *)raw] ?: @"";
}

- (void)bindText:(NSString *)text stmt:(sqlite3_stmt *)stmt index:(int)index {
    const char *raw = text.length ? text.UTF8String : "";
    sqlite3_bind_text(stmt, index, raw, -1, SQLITE_TRANSIENT);
}

@end
