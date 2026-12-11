// Maps3 — yangrandeza — MIT License

#import "M3OfflineRouter.h"
#import "M3RouterCore.hpp"
#import "M3TileStore.h"
#import <sqlite3.h>

static NSString *M3OfflineInstruction(NSString *maneuver, NSString *modifier, NSString *name, NSString *language) {
    NSString *code = language.length ? language : @"en";
    BOOL left = [modifier containsString:@"left"];
    BOOL right = [modifier containsString:@"right"];
    NSString *text = nil;
    if ([maneuver isEqualToString:@"arrive"]) {
        if ([code isEqualToString:@"pt-BR"]) text = @"Você chegou ao destino";
        else if ([code isEqualToString:@"es"]) text = @"Ha llegado a su destino";
        else if ([code isEqualToString:@"fr"]) text = @"Vous êtes arrivé";
        else if ([code isEqualToString:@"de"]) text = @"Sie haben das Ziel erreicht";
        else if ([code isEqualToString:@"zh-Hans"]) text = @"您已到达目的地";
        else if ([code isEqualToString:@"ja"]) text = @"目的地に到着しました";
        else text = @"You have arrived";
    } else if ([modifier isEqualToString:@"uturn"]) {
        if ([code isEqualToString:@"pt-BR"]) text = @"Faça o retorno";
        else if ([code isEqualToString:@"es"]) text = @"Dé la vuelta";
        else if ([code isEqualToString:@"fr"]) text = @"Faites demi-tour";
        else if ([code isEqualToString:@"de"]) text = @"Wenden Sie";
        else if ([code isEqualToString:@"zh-Hans"]) text = @"掉头";
        else if ([code isEqualToString:@"ja"]) text = @"Uターンしてください";
        else text = @"Make a U-turn";
    } else if (left) {
        if ([code isEqualToString:@"pt-BR"]) text = @"Vire à esquerda";
        else if ([code isEqualToString:@"es"]) text = @"Gire a la izquierda";
        else if ([code isEqualToString:@"fr"]) text = @"Tournez à gauche";
        else if ([code isEqualToString:@"de"]) text = @"Biegen Sie links ab";
        else if ([code isEqualToString:@"zh-Hans"]) text = @"左转";
        else if ([code isEqualToString:@"ja"]) text = @"左折してください";
        else text = @"Turn left";
    } else if (right) {
        if ([code isEqualToString:@"pt-BR"]) text = @"Vire à direita";
        else if ([code isEqualToString:@"es"]) text = @"Gire a la derecha";
        else if ([code isEqualToString:@"fr"]) text = @"Tournez à droite";
        else if ([code isEqualToString:@"de"]) text = @"Biegen Sie rechts ab";
        else if ([code isEqualToString:@"zh-Hans"]) text = @"右转";
        else if ([code isEqualToString:@"ja"]) text = @"右折してください";
        else text = @"Turn right";
    } else if ([code isEqualToString:@"pt-BR"]) text = @"Siga em frente";
    else if ([code isEqualToString:@"es"]) text = @"Siga recto";
    else if ([code isEqualToString:@"fr"]) text = @"Continuez tout droit";
    else if ([code isEqualToString:@"de"]) text = @"Fahren Sie geradeaus";
    else if ([code isEqualToString:@"zh-Hans"]) text = @"直行";
    else if ([code isEqualToString:@"ja"]) text = @"直進してください";
    else text = @"Continue straight";
    if (name.length && ![maneuver isEqualToString:@"arrive"]) {
        if ([code isEqualToString:@"zh-Hans"]) return [text stringByAppendingFormat:@"，驶入%@", name];
        if ([code isEqualToString:@"ja"]) return [text stringByAppendingFormat:@"、%@", name];
        if ([code isEqualToString:@"de"]) return [text stringByAppendingFormat:@" auf %@", name];
        if ([code isEqualToString:@"fr"]) return [text stringByAppendingFormat:@" sur %@", name];
        if ([code isEqualToString:@"es"]) return [text stringByAppendingFormat:@" en %@", name];
        if ([code isEqualToString:@"pt-BR"]) return [text stringByAppendingFormat:@" na %@", name];
        return [text stringByAppendingFormat:@" onto %@", name];
    }
    return text;
}

static NSData *M3PackBlob(sqlite3 *db, const char *name) {
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, "SELECT data FROM routing_graph WHERE name=?", -1, &stmt, NULL) != SQLITE_OK) return nil;
    sqlite3_bind_text(stmt, 1, name, -1, SQLITE_TRANSIENT);
    NSData *data = nil;
    if (sqlite3_step(stmt) == SQLITE_ROW) {
        const void *bytes = sqlite3_column_blob(stmt, 0);
        int length = sqlite3_column_bytes(stmt, 0);
        if (bytes && length > 0) data = [NSData dataWithBytes:bytes length:(NSUInteger)length];
    }
    sqlite3_finalize(stmt);
    return data;
}

static NSString *M3PackMeta(sqlite3 *db, const char *name) {
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(db, "SELECT value FROM metadata WHERE name=?", -1, &stmt, NULL) != SQLITE_OK) return nil;
    sqlite3_bind_text(stmt, 1, name, -1, SQLITE_TRANSIENT);
    NSString *value = nil;
    if (sqlite3_step(stmt) == SQLITE_ROW) {
        const unsigned char *raw = sqlite3_column_text(stmt, 0);
        if (raw) value = [NSString stringWithUTF8String:(const char *)raw];
    }
    sqlite3_finalize(stmt);
    return value;
}

static BOOL M3BBoxContains(NSString *json, double lat1, double lon1, double lat2, double lon2) {
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![object isKindOfClass:[NSArray class]] || [object count] < 4) return NO;
    double west = [object[0] doubleValue] - 0.01;
    double south = [object[1] doubleValue] - 0.01;
    double east = [object[2] doubleValue] + 0.01;
    double north = [object[3] doubleValue] + 0.01;
    return lat1 >= south && lat1 <= north && lon1 >= west && lon1 <= east && lat2 >= south && lat2 <= north && lon2 >= west && lon2 <= east;
}

@implementation M3OfflineRouter

+ (void)routeFromLatitude:(double)fromLat longitude:(double)fromLon toLatitude:(double)toLat toLongitude:(double)toLon language:(NSString *)language completion:(void (^)(NSDictionary *, NSError *))completion {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSDictionary *payload = nil;
        NSError *error = nil;
        NSString *dir = [[M3TileStore sharedStore] packsDirectory];
        NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *name in files) {
            if (![name.lowercaseString hasSuffix:@".maps3pack"]) continue;
            NSString *path = [dir stringByAppendingPathComponent:name];
            sqlite3 *db = NULL;
            if (sqlite3_open_v2(path.UTF8String, &db, SQLITE_OPEN_READONLY, NULL) != SQLITE_OK) {
                if (db) sqlite3_close(db);
                continue;
            }
            NSString *flag = M3PackMeta(db, "has_routing_graph");
            if (![flag isEqualToString:@"1"]) {
                sqlite3_close(db);
                continue;
            }
            if (!M3BBoxContains(M3PackMeta(db, "bbox"), fromLat, fromLon, toLat, toLon)) {
                sqlite3_close(db);
                continue;
            }
            NSData *nodes = M3PackBlob(db, "nodes");
            NSData *offsets = M3PackBlob(db, "offsets");
            NSData *edges = M3PackBlob(db, "edges");
            NSData *revOffsets = M3PackBlob(db, "rev_offsets");
            NSData *revEdges = M3PackBlob(db, "rev_edges");
            NSData *streets = M3PackBlob(db, "streets");
            NSData *grid = M3PackBlob(db, "grid");
            sqlite3_close(db);
            M3Graph graph;
            if (!nodes || !m3_load_graph((const uint8_t *)nodes.bytes, nodes.length, (const uint8_t *)offsets.bytes, offsets.length, (const uint8_t *)edges.bytes, edges.length, (const uint8_t *)revOffsets.bytes, revOffsets.length, (const uint8_t *)revEdges.bytes, revEdges.length, (const uint8_t *)streets.bytes, streets.length, (const uint8_t *)grid.bytes, grid.length, graph)) {
                continue;
            }
            M3RawRoute route;
            if (!m3_route(graph, fromLat, fromLon, toLat, toLon, route) || !route.ok) continue;
            NSMutableArray *geometry = [NSMutableArray array];
            for (size_t index = 0; index < route.geometry.size(); ++index) {
                [geometry addObject:@[@(route.geometry[index].first), @(route.geometry[index].second)]];
            }
            NSMutableArray *steps = [NSMutableArray array];
            for (size_t index = 0; index < route.steps.size(); ++index) {
                const M3RawStep &step = route.steps[index];
                NSString *maneuver = [NSString stringWithUTF8String:step.maneuver.c_str()] ?: @"";
                NSString *modifier = [NSString stringWithUTF8String:step.modifier.c_str()] ?: @"";
                NSString *street = [NSString stringWithUTF8String:step.name.c_str()] ?: @"";
                [steps addObject:@{
                    @"maneuver": maneuver,
                    @"modifier": modifier,
                    @"name": street,
                    @"distance_m": @(step.distance_m),
                    @"duration_s": @(step.duration_s),
                    @"instruction": M3OfflineInstruction(maneuver, modifier, street, language),
                    @"location": @[@(step.lat), @(step.lon)]
                }];
            }
            payload = @{
                @"distance_m": @(route.distance_m),
                @"duration_s": @(route.duration_s),
                @"geometry": geometry,
                @"steps": steps,
                @"offline": @YES
            };
            break;
        }
        if (!payload) {
            error = [NSError errorWithDomain:@"com.yangrandeza.maps3" code:404 userInfo:@{NSLocalizedDescriptionKey: @"offline"}];
        }
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(payload, error); });
    });
}

@end
