// Maps3 — yangrandeza — MIT License

#import "M3PacksViewController.h"
#import "M3APIClient.h"
#import "M3Locale.h"
#import "M3Theme.h"
#import "M3TileStore.h"
#import <math.h>

@interface M3PacksViewController () <NSURLSessionDownloadDelegate>
@property (assign, nonatomic) MKCoordinateRegion region;
@property (copy, nonatomic) NSArray *routePoints;
@property (copy, nonatomic) NSArray *maneuverPoints;
@property (strong, nonatomic) NSArray *localPacks;
@property (strong, nonatomic) NSArray *remotePacks;
@property (strong, nonatomic) NSTimer *timer;
@property (strong, nonatomic) NSURLSession *session;
@property (strong, nonatomic) NSURLSessionDownloadTask *downloadTask;
@property (copy, nonatomic) NSString *activePackID;
@property (strong, nonatomic) UILabel *progressLabel;
@property (strong, nonatomic) UIProgressView *progressView;
@end

@implementation M3PacksViewController

- (instancetype)initWithRegion:(MKCoordinateRegion)region routePoints:(NSArray *)routePoints {
    return [self initWithRegion:region routePoints:routePoints maneuverPoints:nil];
}

- (instancetype)initWithRegion:(MKCoordinateRegion)region routePoints:(NSArray *)routePoints maneuverPoints:(NSArray *)maneuverPoints {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) {
        _region = region;
        _routePoints = [routePoints copy];
        _maneuverPoints = [maneuverPoints copy];
        self.title = M3Text(@"packs.title");
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.localPacks = @[];
    self.remotePacks = @[];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 58)];
    self.progressLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 6, 400, 22)];
    self.progressLabel.font = [UIFont systemFontOfSize:14];
    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressView.frame = CGRectMake(16, 34, 360, 4);
    [header addSubview:self.progressLabel];
    [header addSubview:self.progressView];
    self.tableView.tableHeaderView = header;
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
    config.timeoutIntervalForResource = 600;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:[NSOperationQueue mainQueue]];
    [self applyTheme];
}

- (void)applyTheme {
    self.view.backgroundColor = [M3Theme baseColor];
    [M3Theme applyTableView:self.tableView];
    [M3Theme applyNavigationBar:self.navigationController.navigationBar];
    self.progressLabel.textColor = [M3Theme secondaryTextColor];
    self.progressView.progressTintColor = [M3Theme accentColor];
    self.progressView.trackTintColor = [M3Theme borderColor];
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyTheme];
    if (!self.session) {
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
        config.timeoutIntervalForResource = 600;
        self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:[NSOperationQueue mainQueue]];
    }
    [self reloadLocal];
    [self reloadRemote];
    [self.timer invalidate];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:2 target:self selector:@selector(reloadRemote) userInfo:nil repeats:YES];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self.timer invalidate];
    self.timer = nil;
    [self.downloadTask cancel];
    self.downloadTask = nil;
    [self.session invalidateAndCancel];
    self.session = nil;
}

- (void)dealloc {
    [self.timer invalidate];
    [self.session invalidateAndCancel];
}

- (void)reloadLocal {
    self.localPacks = [[M3TileStore sharedStore] installedPacks];
    [self.tableView reloadData];
}

- (void)reloadRemote {
    if (![[M3APIClient sharedClient] hasServer]) {
        self.remotePacks = @[];
        [self.tableView reloadData];
        return;
    }
    [[M3APIClient sharedClient] listPacks:^(id json, NSError *error) {
        if (![json isKindOfClass:[NSDictionary class]]) return;
        id packs = json[@"packs"];
        self.remotePacks = [packs isKindOfClass:[NSArray class]] ? packs : @[];
        [self.tableView reloadData];
        [self noteActiveProgress];
    }];
}

- (void)noteActiveProgress {
    if (!self.activePackID.length) return;
    for (NSDictionary *pack in self.remotePacks) {
        if (![pack[@"id"] isEqualToString:self.activePackID]) continue;
        NSString *status = pack[@"status"];
        if ([status isEqualToString:@"ready"] && !self.downloadTask) [self startDownload:self.activePackID];
        else if ([status isEqualToString:@"failed"]) self.progressLabel.text = M3Text(@"packs.failed");
        else if (!self.downloadTask) {
            float progress = [pack[@"progress"] floatValue];
            self.progressView.progress = progress;
            self.progressLabel.text = [NSString stringWithFormat:@"%@ %.0f%%", M3Text(@"packs.building"), progress * 100];
        }
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 2;
    if (section == 1) return MAX((NSInteger)self.localPacks.count, 1);
    return MAX((NSInteger)self.remotePacks.count, 1);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 1) return M3Text(@"packs.local");
    if (section == 2) return M3Text(@"packs.remote");
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"pack"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"pack"];
    cell.accessoryType = UITableViewCellAccessoryNone;
    [M3Theme applyCell:cell];
    if (indexPath.section == 0) {
        cell.textLabel.text = M3Text(indexPath.row == 0 ? @"packs.fromRegion" : @"packs.fromRoute");
        cell.detailTextLabel.text = @"";
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }
    NSArray *rows = indexPath.section == 1 ? self.localPacks : self.remotePacks;
    if (rows.count == 0) {
        cell.textLabel.text = M3Text(indexPath.section == 1 ? @"packs.emptyLocal" : @"packs.emptyRemote");
        cell.detailTextLabel.text = @"";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSDictionary *pack = rows[indexPath.row];
    cell.textLabel.text = [pack[@"title"] length] ? pack[@"title"] : pack[@"id"];
    if (indexPath.section == 1) {
        double mb = [pack[@"bytes"] doubleValue] / (1024.0 * 1024.0);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%.1f MB", mb];
    } else {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", M3Text([self statusKey:pack[@"status"]]), pack[@"created_at"] ?: @""];
    }
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    [M3Theme applySectionChrome:view];
}

- (NSString *)statusKey:(NSString *)status {
    if ([status isEqualToString:@"ready"]) return @"packs.ready";
    if ([status isEqualToString:@"failed"]) return @"packs.failed";
    if ([status isEqualToString:@"queued"]) return @"packs.queued";
    return @"packs.building";
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) [self requestPackFromRoute:indexPath.row == 1];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 1) return self.localPacks.count > 0;
    if (indexPath.section == 2) return self.remotePacks.count > 0;
    return NO;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    if (indexPath.section == 1) {
        [[M3TileStore sharedStore] deletePackWithID:self.localPacks[indexPath.row][@"id"]];
        [self reloadLocal];
        return;
    }
    NSString *packID = self.remotePacks[indexPath.row][@"id"];
    NSMutableURLRequest *request = [[M3APIClient sharedClient] requestForPath:[@"/api/v1/packs/" stringByAppendingString:packID] method:@"DELETE" timeout:20];
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self reloadRemote]; });
    }] resume];
}

- (void)requestPackFromRoute:(BOOL)useRoute {
    if (![[M3APIClient sharedClient] hasServer]) {
        [self alert:M3Text(@"packs.needServer")];
        return;
    }
    if (useRoute && self.routePoints.count < 2) {
        [self alert:M3Text(@"packs.noRoute")];
        return;
    }
    NSDictionary *body = useRoute ? [self routeBody] : [self regionBody];
    [[M3APIClient sharedClient] estimatePack:body completion:^(id json, NSError *error) {
        if (error || ![json isKindOfClass:[NSDictionary class]]) {
            NSString *message = error.localizedDescription ?: M3Text(@"packs.tooBig");
            if ([message rangeOfString:@"MAX_PACK_TILES"].location != NSNotFound) message = M3Text(@"packs.tooBig");
            [self alert:message];
            return;
        }
        long tiles = [json[@"tile_count"] longValue];
        double mb = [json[@"estimated_mb"] doubleValue];
        NSString *text = [NSString stringWithFormat:M3Text(@"packs.estimateBody"), tiles, mb];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:M3Text(@"packs.estimateTitle") message:text preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:M3Text(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:M3Text(@"packs.download") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self createPack:body];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    }];
}

- (NSDictionary *)regionBody {
    MKCoordinateRegion region = self.region;
    double west = region.center.longitude - region.span.longitudeDelta / 2.0;
    double east = region.center.longitude + region.span.longitudeDelta / 2.0;
    double south = region.center.latitude - region.span.latitudeDelta / 2.0;
    double north = region.center.latitude + region.span.latitudeDelta / 2.0;
    double zoom = region.span.longitudeDelta > 0.00001 ? log2(360.0 / region.span.longitudeDelta) : 12;
    int z = (int)floor(zoom);
    int minZ = MAX(11, z - 1);
    int maxZ = MIN(16, MAX(minZ, z + 1));
    return @{
        @"title": M3Text(@"packs.regionName"),
        @"bbox": @[@(west), @(south), @(east), @(north)],
        @"min_zoom": @(minZ),
        @"max_zoom": @(maxZ),
        @"themes": @[@"light", @"dark"],
        @"include_pois": @YES
    };
}

- (NSDictionary *)routeBody {
    // The server plans an adaptive pack for any trip length: overview + highway corridor,
    // street-level detail at the origin, destination and every maneuver below.
    NSMutableDictionary *body = [@{
        @"title": M3Text(@"packs.routeName"),
        @"route_points": self.routePoints,
        @"corridor_km": @1.5,
        @"min_zoom": @12,
        @"max_zoom": @15,
        @"themes": @[@"light", @"dark"],
        @"include_pois": @YES
    } mutableCopy];
    if (self.maneuverPoints.count) body[@"maneuver_points"] = self.maneuverPoints;
    return body;
}

- (void)createPack:(NSDictionary *)body {
    [[M3APIClient sharedClient] createPack:body completion:^(id json, NSError *error) {
        if (error || ![json isKindOfClass:[NSDictionary class]]) {
            [self alert:error.localizedDescription ?: M3Text(@"packs.failed")];
            return;
        }
        self.activePackID = json[@"id"];
        self.progressLabel.text = M3Text(@"packs.queued");
        self.progressView.progress = 0;
        [self reloadRemote];
    }];
}

- (void)startDownload:(NSString *)packID {
    if (self.downloadTask) return;
    NSString *path = [NSString stringWithFormat:@"/api/v1/packs/%@/download", packID];
    NSMutableURLRequest *request = [[M3APIClient sharedClient] requestForPath:path method:@"GET" timeout:600];
    self.downloadTask = [self.session downloadTaskWithRequest:request];
    self.progressLabel.text = M3Text(@"packs.downloading");
    [self.downloadTask resume];
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)totalBytesWritten totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    if (totalBytesExpectedToWrite <= 0) return;
    float fraction = (float)totalBytesWritten / (float)totalBytesExpectedToWrite;
    self.progressView.progress = fraction;
    self.progressLabel.text = [NSString stringWithFormat:@"%@ %.0f%%", M3Text(@"packs.downloading"), fraction * 100];
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didFinishDownloadingToURL:(NSURL *)location {
    NSString *packID = self.activePackID ?: @"pack";
    NSString *dest = [[[M3TileStore sharedStore] packsDirectory] stringByAppendingPathComponent:[packID stringByAppendingString:@".maps3pack"]];
    NSFileManager *files = [NSFileManager defaultManager];
    [files removeItemAtPath:dest error:nil];
    NSError *error = nil;
    [files moveItemAtURL:location toURL:[NSURL fileURLWithPath:dest] error:&error];
    if (!error) {
        [[M3TileStore sharedStore] reloadPacks];
        self.progressLabel.text = M3Text(@"packs.saved");
        self.progressView.progress = 1;
        self.activePackID = nil;
        [self reloadLocal];
    } else {
        self.progressLabel.text = M3Text(@"packs.failed");
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    self.downloadTask = nil;
    if (error && error.code != NSURLErrorCancelled) self.progressLabel.text = M3Text(@"packs.failed");
}

- (void)alert:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:M3Text(@"packs.title") message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:M3Text(@"common.ok") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
