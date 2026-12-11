// Maps3 — yangrandeza — MIT License

#import "M3Database.h"
#import <sqlite3.h>

@interface M3Database ()
@property (assign, nonatomic) sqlite3 *db;
@property (strong, nonatomic) dispatch_queue_t queue;
@end

@implementation M3Database

+ (instancetype)sharedDatabase {
    static M3Database *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [[M3Database alloc] init]; });
    return store;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.queue = dispatch_queue_create("com.yangrandeza.maps3.db", DISPATCH_QUEUE_SERIAL);
        dispatch_sync(self.queue, ^{ [self open]; });
    }
    return self;
}

- (NSString *)path {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [docs stringByAppendingPathComponent:@"maps3.sqlite"];
}

- (void)open {
    if (sqlite3_open(self.path.UTF8String, &_db) != SQLITE_OK) {
        if (self.db) sqlite3_close(self.db);
        self.db = NULL;
        return;
    }
    sqlite3_busy_timeout(self.db, 2000);
    sqlite3_exec(self.db, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;", NULL, NULL, NULL);
    const char *schema =
        "CREATE TABLE IF NOT EXISTS favorites ("
        "id TEXT PRIMARY KEY, name TEXT, category TEXT, address TEXT, lat REAL, lon REAL, created_at INTEGER);"
        "CREATE TABLE IF NOT EXISTS saved_routes ("
        "id TEXT PRIMARY KEY, name TEXT, json TEXT, created_at INTEGER);"
        "CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT);";
    sqlite3_exec(self.db, schema, NULL, NULL, NULL);
}

- (void)sync:(dispatch_block_t)block {
    dispatch_sync(self.queue, block);
}

- (NSArray *)favorites {
    NSMutableArray *rows = [NSMutableArray array];
    [self sync:^{
        sqlite3_stmt *stmt = NULL;
        const char *sql = "SELECT id, name, category, address, lat, lon FROM favorites ORDER BY created_at DESC";
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) != SQLITE_OK) return;
        while (sqlite3_step(stmt) == SQLITE_ROW) {
            [rows addObject:@{
                @"id": [self text:stmt column:0],
                @"name": [self text:stmt column:1],
                @"category": [self text:stmt column:2],
                @"address": [self text:stmt column:3],
                @"lat": @(sqlite3_column_double(stmt, 4)),
                @"lon": @(sqlite3_column_double(stmt, 5))
            }];
        }
        sqlite3_finalize(stmt);
    }];
    return rows;
}

- (void)addFavorite:(NSDictionary *)place {
    if (![place isKindOfClass:[NSDictionary class]]) return;
    NSString *name = [place[@"name"] isKindOfClass:[NSString class]] ? place[@"name"] : @"";
    if (!name.length) name = [place[@"address"] isKindOfClass:[NSString class]] ? place[@"address"] : @"—";
    NSString *placeID = [place[@"id"] isKindOfClass:[NSString class]] && [place[@"id"] length] ? place[@"id"] : [[NSUUID UUID] UUIDString];
    double lat = [place[@"lat"] doubleValue];
    double lon = [place[@"lon"] doubleValue];
    NSString *category = [place[@"category"] isKindOfClass:[NSString class]] ? place[@"category"] : @"";
    NSString *address = [place[@"address"] isKindOfClass:[NSString class]] ? place[@"address"] : @"";
    [self sync:^{
        sqlite3_stmt *stmt = NULL;
        const char *sql = "INSERT OR REPLACE INTO favorites(id, name, category, address, lat, lon, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)";
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) != SQLITE_OK) return;
        [self bindText:placeID stmt:stmt index:1];
        [self bindText:name stmt:stmt index:2];
        [self bindText:category stmt:stmt index:3];
        [self bindText:address stmt:stmt index:4];
        sqlite3_bind_double(stmt, 5, lat);
        sqlite3_bind_double(stmt, 6, lon);
        sqlite3_bind_int64(stmt, 7, (sqlite3_int64)[NSDate date].timeIntervalSince1970);
        sqlite3_step(stmt);
        sqlite3_finalize(stmt);
    }];
}

- (void)removeFavorite:(NSString *)placeID {
    if (!placeID.length) return;
    [self sync:^{
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, "DELETE FROM favorites WHERE id=?", -1, &stmt, NULL) != SQLITE_OK) return;
        [self bindText:placeID stmt:stmt index:1];
        sqlite3_step(stmt);
        sqlite3_finalize(stmt);
    }];
}

- (NSArray *)savedRoutes {
    NSMutableArray *rows = [NSMutableArray array];
    [self sync:^{
        sqlite3_stmt *stmt = NULL;
        const char *sql = "SELECT id, name, json, created_at FROM saved_routes WHERE id != 'active' ORDER BY created_at DESC";
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) != SQLITE_OK) return;
        while (sqlite3_step(stmt) == SQLITE_ROW) {
            [rows addObject:@{
                @"id": [self text:stmt column:0],
                @"name": [self text:stmt column:1],
                @"json": [self text:stmt column:2],
                @"created_at": @(sqlite3_column_int64(stmt, 3))
            }];
        }
        sqlite3_finalize(stmt);
    }];
    return rows;
}

- (void)saveRouteNamed:(NSString *)name archive:(NSDictionary *)archive {
    if (![archive isKindOfClass:[NSDictionary class]]) return;
    NSData *data = [NSJSONSerialization dataWithJSONObject:archive options:0 error:nil];
    if (!data.length) return;
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *routeID = [[NSUUID UUID] UUIDString];
    NSString *title = name.length ? name : @"Route";
    [self sync:^{
        sqlite3_stmt *stmt = NULL;
        const char *sql = "INSERT OR REPLACE INTO saved_routes(id, name, json, created_at) VALUES (?, ?, ?, ?)";
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) != SQLITE_OK) return;
        [self bindText:routeID stmt:stmt index:1];
        [self bindText:title stmt:stmt index:2];
        [self bindText:json stmt:stmt index:3];
        sqlite3_bind_int64(stmt, 4, (sqlite3_int64)[NSDate date].timeIntervalSince1970);
        sqlite3_step(stmt);
        sqlite3_finalize(stmt);
    }];
}

- (void)deleteRoute:(NSString *)routeID {
    if (!routeID.length) return;
    [self sync:^{
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, "DELETE FROM saved_routes WHERE id=?", -1, &stmt, NULL) != SQLITE_OK) return;
        [self bindText:routeID stmt:stmt index:1];
        sqlite3_step(stmt);
        sqlite3_finalize(stmt);
    }];
}

- (void)setActiveRouteArchive:(NSDictionary *)archive {
    [self sync:^{
        if (!archive) {
            sqlite3_exec(self.db, "DELETE FROM kv WHERE key='active'", NULL, NULL, NULL);
            return;
        }
        NSData *data = [NSJSONSerialization dataWithJSONObject:archive options:0 error:nil];
        if (!data) return;
        NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, "INSERT OR REPLACE INTO kv(key, value) VALUES ('active', ?)", -1, &stmt, NULL) != SQLITE_OK) return;
        [self bindText:json stmt:stmt index:1];
        sqlite3_step(stmt);
        sqlite3_finalize(stmt);
    }];
}

- (NSDictionary *)activeRouteArchive {
    __block NSDictionary *archive = nil;
    [self sync:^{
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, "SELECT value FROM kv WHERE key='active'", -1, &stmt, NULL) != SQLITE_OK) return;
        if (sqlite3_step(stmt) == SQLITE_ROW) {
            NSString *json = [self text:stmt column:0];
            NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
            id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if ([object isKindOfClass:[NSDictionary class]]) archive = object;
        }
        sqlite3_finalize(stmt);
    }];
    return archive;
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
