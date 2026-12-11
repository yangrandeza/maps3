// Maps3 — yangrandeza — MIT License

#import "M3APIClient.h"
#import "M3Locale.h"
#import <SystemConfiguration/SystemConfiguration.h>
#import <string.h>

@interface M3APIClient ()
@property (strong, nonatomic) NSURLSession *session;
@property (assign, nonatomic) NSTimeInterval networkDownUntil;
@property (assign, nonatomic) NSTimeInterval reachabilityChecked;
@property (assign, nonatomic) BOOL reachabilityValue;
@end

@implementation M3APIClient

+ (instancetype)sharedClient {
    static M3APIClient *client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ client = [[M3APIClient alloc] init]; });
    return client;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
        config.timeoutIntervalForRequest = 25;
        config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        config.HTTPMaximumConnectionsPerHost = 4;
        self.session = [NSURLSession sessionWithConfiguration:config];
    }
    return self;
}

- (NSString *)baseURLString {
    NSString *raw = [[NSUserDefaults standardUserDefaults] stringForKey:@"m3.serverURL"] ?: @"";
    raw = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while ([raw hasSuffix:@"/"]) raw = [raw substringToIndex:raw.length - 1];
    return raw;
}

- (BOOL)hasServer {
    return [self baseURLString].length > 0;
}

- (NSString *)password {
    return [[NSUserDefaults standardUserDefaults] stringForKey:@"m3.password"] ?: @"";
}

- (BOOL)networkLikelyReachable {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - self.reachabilityChecked < 2.0) return self.reachabilityValue;
    BOOL value = YES;
    NSString *base = [self baseURLString];
    NSURL *url = base.length ? [NSURL URLWithString:base] : nil;
    const char *host = url.host.UTF8String;
    if (!host) {
        value = NO;
    } else {
        SCNetworkReachabilityRef ref = SCNetworkReachabilityCreateWithName(NULL, host);
        if (ref) {
            SCNetworkReachabilityFlags flags = 0;
            Boolean ok = SCNetworkReachabilityGetFlags(ref, &flags);
            CFRelease(ref);
            if (ok) {
                BOOL reachable = (flags & kSCNetworkReachabilityFlagsReachable) != 0;
                BOOL required = (flags & kSCNetworkReachabilityFlagsConnectionRequired) != 0;
                value = reachable && !required;
            }
        }
    }
    self.reachabilityChecked = now;
    self.reachabilityValue = value;
    return value;
}

- (BOOL)tilesPaused {
    if (![self networkLikelyReachable]) return YES;
    return [NSDate timeIntervalSinceReferenceDate] < self.networkDownUntil;
}

- (void)noteSuccess {
    self.networkDownUntil = 0;
}

- (void)noteFailure {
    self.networkDownUntil = [NSDate timeIntervalSinceReferenceDate] + 8;
}

- (NSMutableURLRequest *)requestForPath:(NSString *)path method:(NSString *)method timeout:(NSTimeInterval)timeout {
    NSString *absolute = [[self baseURLString] stringByAppendingString:path];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:absolute] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:timeout];
    request.HTTPMethod = method;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"Maps3/1.2.3 (iPad; iOS 9)" forHTTPHeaderField:@"User-Agent"];
    NSString *password = [self password];
    if (password.length) {
        [request setValue:password forHTTPHeaderField:@"X-Maps3-Password"];
        [request setValue:[@"Bearer " stringByAppendingString:password] forHTTPHeaderField:@"Authorization"];
    }
    return request;
}

- (NSError *)errorWithStatus:(NSInteger)status json:(id)json fallback:(NSString *)fallback {
    NSString *detail = fallback ?: M3Text(@"route.failed");
    if ([json isKindOfClass:[NSDictionary class]] && [json[@"detail"] isKindOfClass:[NSString class]]) detail = json[@"detail"];
    return [NSError errorWithDomain:@"com.yangrandeza.maps3" code:status userInfo:@{NSLocalizedDescriptionKey: detail}];
}

- (void)send:(NSURLRequest *)request completion:(M3JSONBlock)completion {
    if (![self hasServer]) {
        if (completion) completion(nil, [self errorWithStatus:0 json:nil fallback:M3Text(@"route.needServer")]);
        return;
    }
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            [self noteFailure];
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }
        NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 0;
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (status < 200 || status >= 300) {
            [self noteFailure];
            NSError *wrapped = [self errorWithStatus:status json:json fallback:M3Text(@"route.failed")];
            if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(json, wrapped); });
            return;
        }
        [self noteSuccess];
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(json, nil); });
    }] resume];
}

- (NSURL *)URLWithPath:(NSString *)path query:(NSArray *)items {
    NSURLComponents *components = [NSURLComponents componentsWithString:[[self baseURLString] stringByAppendingString:path]];
    if (items.count) components.queryItems = items;
    return components.URL;
}

- (void)health:(M3JSONBlock)completion {
    [self send:[self requestForPath:@"/health" method:@"GET" timeout:8] completion:completion];
}

- (void)search:(NSString *)query latitude:(double)latitude longitude:(double)longitude limit:(NSInteger)limit completion:(M3JSONBlock)completion {
    NSMutableArray *items = [NSMutableArray arrayWithObjects:
        [NSURLQueryItem queryItemWithName:@"q" value:query ?: @""],
        [NSURLQueryItem queryItemWithName:@"limit" value:[NSString stringWithFormat:@"%ld", (long)limit]],
        [NSURLQueryItem queryItemWithName:@"lang" value:M3ResolvedLanguage()],
        nil];
    [items addObject:[NSURLQueryItem queryItemWithName:@"lat" value:[NSString stringWithFormat:@"%.6f", latitude]]];
    [items addObject:[NSURLQueryItem queryItemWithName:@"lon" value:[NSString stringWithFormat:@"%.6f", longitude]]];
    NSMutableURLRequest *request = [self requestForPath:@"/api/v1/search" method:@"GET" timeout:20];
    request.URL = [self URLWithPath:@"/api/v1/search" query:items];
    [self send:request completion:completion];
}

- (void)poisAtLatitude:(double)latitude longitude:(double)longitude category:(NSString *)category radius:(NSInteger)radius completion:(M3JSONBlock)completion {
    NSArray *items = @[
        [NSURLQueryItem queryItemWithName:@"lat" value:[NSString stringWithFormat:@"%.6f", latitude]],
        [NSURLQueryItem queryItemWithName:@"lon" value:[NSString stringWithFormat:@"%.6f", longitude]],
        [NSURLQueryItem queryItemWithName:@"radius" value:[NSString stringWithFormat:@"%ld", (long)radius]],
        [NSURLQueryItem queryItemWithName:@"category" value:category ?: @"fuel"],
        [NSURLQueryItem queryItemWithName:@"limit" value:@"30"]
    ];
    NSMutableURLRequest *request = [self requestForPath:@"/api/v1/pois" method:@"GET" timeout:25];
    request.URL = [self URLWithPath:@"/api/v1/pois" query:items];
    [self send:request completion:completion];
}

- (void)routeFromLatitude:(double)fromLat longitude:(double)fromLon toLatitude:(double)toLat longitude:(double)toLon completion:(M3JSONBlock)completion {
    [self routeFromLatitude:fromLat longitude:fromLon toLatitude:toLat longitude:toLon timeout:30 completion:completion];
}

- (void)routeFromLatitude:(double)fromLat longitude:(double)fromLon toLatitude:(double)toLat longitude:(double)toLon timeout:(NSTimeInterval)timeout completion:(M3JSONBlock)completion {
    NSDictionary *body = @{
        @"origin": @{@"lat": @(fromLat), @"lon": @(fromLon)},
        @"destination": @{@"lat": @(toLat), @"lon": @(toLon)},
        @"waypoints": @[],
        @"profile": @"driving",
        @"avoid": @[],
        @"lang": M3ResolvedLanguage()
    };
    NSMutableURLRequest *request = [self requestForPath:@"/api/v1/route" method:@"POST" timeout:timeout];
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [self send:request completion:completion];
}

- (void)listPacks:(M3JSONBlock)completion {
    [self send:[self requestForPath:@"/api/v1/packs" method:@"GET" timeout:20] completion:completion];
}

- (void)postJSON:(NSDictionary *)body path:(NSString *)path completion:(M3JSONBlock)completion {
    NSMutableURLRequest *request = [self requestForPath:path method:@"POST" timeout:30];
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [self send:request completion:completion];
}

- (void)estimatePack:(NSDictionary *)body completion:(M3JSONBlock)completion {
    [self postJSON:body path:@"/api/v1/packs/estimate" completion:completion];
}

- (void)createPack:(NSDictionary *)body completion:(M3JSONBlock)completion {
    [self postJSON:body path:@"/api/v1/packs" completion:completion];
}

- (void)fetchTileTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y completion:(M3DataBlock)completion {
    [self fetchTileTheme:theme z:z x:x y:y timeout:12 completion:completion];
}

- (void)fetchTileTheme:(NSString *)theme z:(NSInteger)z x:(NSInteger)x y:(NSInteger)y timeout:(NSTimeInterval)timeout completion:(M3DataBlock)completion {
    if ([self tilesPaused] || !theme.length) {
        if (completion) completion(nil, [self errorWithStatus:0 json:nil fallback:@"offline"]);
        return;
    }
    NSString *path = [NSString stringWithFormat:@"/api/v1/tiles/%@/%ld/%ld/%ld.png", theme, (long)z, (long)x, (long)y];
    NSMutableURLRequest *request = [self requestForPath:path method:@"GET" timeout:timeout];
    [request setValue:@"image/png" forHTTPHeaderField:@"Accept"];
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 0;
        if (error || status == 0 || status >= 500) {
            [self noteFailure];
            if (completion) completion(nil, error ?: [self errorWithStatus:status json:nil fallback:@"tile"]);
            return;
        }
        if (status != 200 || data.length < 8 || memcmp(data.bytes, "\x89PNG", 4) != 0) {
            if (completion) completion(nil, [self errorWithStatus:status json:nil fallback:@"tile"]);
            return;
        }
        [self noteSuccess];
        if (completion) completion(data, nil);
    }] resume];
}

@end
