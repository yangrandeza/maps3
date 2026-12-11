// Maps3 — yangrandeza — MIT License

#import "M3MapViewController.h"
#import "M3APIClient.h"
#import "M3Database.h"
#import "M3FavoritesViewController.h"
#import "M3Locale.h"
#import "M3OfflineRouter.h"
#import "M3NavigationHUD.h"
#import "M3PacksViewController.h"
#import "M3Route.h"
#import "M3SearchViewController.h"
#import "M3SettingsViewController.h"
#import "M3SideButton.h"
#import "M3SunCalc.h"
#import "M3Theme.h"
#import "M3TileStore.h"
#import "M3TileOverlay.h"
#import "M3Voice.h"
#import <math.h>

static const double M3OffRouteMeters = 35.0;

@interface M3MapViewController () <CLLocationManagerDelegate, MKMapViewDelegate, M3SearchDelegate, M3FavoritesDelegate>
@property (strong, nonatomic) MKMapView *mapView;
@property (strong, nonatomic) M3TileOverlay *tiles;
@property (strong, nonatomic) M3NavigationHUD *hud;
@property (strong, nonatomic) UIView *sidebar;
@property (strong, nonatomic) UIView *sidebarHairline;
@property (strong, nonatomic) UIScrollView *sidebarScroll;
@property (strong, nonatomic) NSMutableArray *sideButtons;
@property (strong, nonatomic) UILabel *attribution;
@property (strong, nonatomic) CLLocationManager *locationManager;
@property (strong, nonatomic) CLLocation *lastLocation;
@property (strong, nonatomic) M3Route *route;
@property (strong, nonatomic) MKPolyline *line;
@property (strong, nonatomic) NSTimer *themeTimer;
@property (copy, nonatomic) NSString *appliedTheme;
@property (assign, nonatomic) BOOL didCenter;
@property (assign, nonatomic) BOOL headingUp;
@property (assign, nonatomic) BOOL navigating;
@property (assign, nonatomic) BOOL followPaused;
@property (assign, nonatomic) BOOL suppressCamera;
@property (assign, nonatomic) NSTimeInterval lastCameraTime;
@property (assign, nonatomic) double displayedHeading;
@property (assign, nonatomic) double lastAppliedHeading;
@property (assign, nonatomic) CLLocationCoordinate2D lastCameraCenter;
@property (assign, nonatomic) BOOL hasCameraCenter;
@property (assign, nonatomic) NSUInteger cameraToken;
@property (strong, nonatomic) UIImage *puckImage;
@property (assign, nonatomic) double lastTrueHeading;
@property (assign, nonatomic) BOOL recalcInFlight;
@property (assign, nonatomic) NSTimeInterval lastRecalc;
@property (assign, nonatomic) NSUInteger lastManeuverStep;
@property (assign, nonatomic) double lastManeuverDistance;
@end

@implementation M3MapViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    NSString *theme = M3EffectiveTheme(0, 0, NO);
    [[NSUserDefaults standardUserDefaults] setObject:theme forKey:@"m3.effectiveTheme"];
    self.appliedTheme = theme;
    self.view.backgroundColor = [M3Theme baseColor];
    self.headingUp = [[NSUserDefaults standardUserDefaults] boolForKey:@"m3.headingUp"];
    self.lastManeuverStep = NSNotFound;
    self.lastManeuverDistance = 1e12;
    self.mapView = [[MKMapView alloc] initWithFrame:self.view.bounds];
    self.mapView.delegate = self;
    self.mapView.showsUserLocation = YES;
    self.mapView.pitchEnabled = NO;
    self.lastTrueHeading = -1;
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    press.minimumPressDuration = 0.45;
    [self.mapView addGestureRecognizer:press];
    self.mapView.showsPointsOfInterest = NO;
    self.mapView.showsBuildings = NO;
    self.mapView.showsTraffic = NO;
    [self.view addSubview:self.mapView];
    self.sidebar = [[UIView alloc] init];
    self.sidebarHairline = [[UIView alloc] init];
    [self.view addSubview:self.sidebar];
    [self.sidebar addSubview:self.sidebarHairline];
    self.sidebarScroll = [[UIScrollView alloc] init];
    self.sidebarScroll.showsVerticalScrollIndicator = NO;
    [self.sidebar addSubview:self.sidebarScroll];
    [self buildSidebar];
    self.hud = [[M3NavigationHUD alloc] init];
    __weak M3MapViewController *weakSelf = self;
    self.hud.onVoice = ^{ [weakSelf toggleVoice]; };
    self.hud.onEnd = ^{ [weakSelf endNavigation]; };
    self.hud.onTracking = ^{ [weakSelf toggleTracking]; };
    self.hud.onStart = ^{ [weakSelf beginNavigationSaving:YES]; };
    self.hud.onCancelPreview = ^{ [weakSelf cancelPreview]; };
    self.hud.onRecenter = ^{ [weakSelf recenterNavigation]; };
    [self.view addSubview:self.hud];
    self.attribution = [[UILabel alloc] init];
    self.attribution.font = [UIFont systemFontOfSize:10];
    self.attribution.shadowColor = [UIColor colorWithWhite:0 alpha:0.45];
    self.attribution.shadowOffset = CGSizeMake(0, 1);
    self.attribution.userInteractionEnabled = NO;
    [self.view addSubview:self.attribution];
    self.locationManager = [[CLLocationManager alloc] init];
    self.locationManager.delegate = self;
    self.locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation;
    self.locationManager.distanceFilter = 5;
    self.locationManager.activityType = CLActivityTypeAutomotiveNavigation;
    self.locationManager.pausesLocationUpdatesAutomatically = NO;
    self.locationManager.allowsBackgroundLocationUpdates = YES;
    self.locationManager.headingFilter = 5;
    [self.locationManager requestAlwaysAuthorization];
    [self.locationManager startUpdatingLocation];
    [self.locationManager startUpdatingHeading];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshChrome) name:M3LanguageDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeSettingChanged) name:M3ThemeDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(tileCacheCleared) name:M3TileCacheDidClearNotification object:nil];
    self.themeTimer = [NSTimer scheduledTimerWithTimeInterval:60 target:self selector:@selector(applyThemeIfNeeded) userInfo:nil repeats:YES];
    [self refreshChrome];
    [self applyTracking];
    [self applyThemeIfNeeded];
    [self restoreRoute];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.themeTimer invalidate];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return [M3Theme statusBarStyle];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.headingUp = [[NSUserDefaults standardUserDefaults] boolForKey:@"m3.headingUp"];
    [self.hud setVoiceOn:[[NSUserDefaults standardUserDefaults] boolForKey:@"m3.voiceEnabled"]];
    [self applyTracking];
    [self applyThemeIfNeeded];
    [UIApplication sharedApplication].idleTimerDisabled = self.route != nil;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat top = self.topLayoutGuide.length;
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    CGFloat footer = [M3Theme footerHeight];
    self.sidebar.frame = CGRectMake(0, 0, 120, height);
    self.sidebarHairline.frame = CGRectMake(119, 0, 1, height);
    [self.sidebar bringSubviewToFront:self.sidebarHairline];
    self.sidebarScroll.frame = CGRectMake(0, top, 119, height - top);
    self.mapView.frame = CGRectMake(120, top, width - 120, height - top - footer);
    self.hud.frame = CGRectMake(120, top, width - 120, height - top);
    [self.attribution sizeToFit];
    CGFloat creditWidth = MIN(300, MAX(168, self.attribution.bounds.size.width + 16));
    self.attribution.frame = CGRectMake(width - creditWidth - 10, height - footer - 28, creditWidth, 20);
    self.attribution.font = [M3Theme captionFont];
    self.attribution.textAlignment = NSTextAlignmentCenter;
    self.attribution.backgroundColor = [[M3Theme cardColor] colorWithAlphaComponent:0.92];
    self.attribution.textColor = [M3Theme secondaryTextColor];
    self.attribution.layer.cornerRadius = 6;
    self.attribution.clipsToBounds = YES;
    [self.view bringSubviewToFront:self.hud];
    [self.view bringSubviewToFront:self.attribution];
}

- (void)buildSidebar {
    NSArray *keys = @[@"sidebar.search", @"sidebar.fuel", @"sidebar.food", @"sidebar.tourism", @"sidebar.health", @"sidebar.parking", @"sidebar.favorites", @"sidebar.maps", @"sidebar.settings"];
    NSArray *icons = @[@"icon_search", @"icon_fuel", @"icon_food", @"icon_tourism", @"icon_health", @"icon_parking", @"icon_star", @"icon_download", @"icon_settings"];
    self.sideButtons = [NSMutableArray array];
    CGFloat y = 8;
    for (NSUInteger i = 0; i < keys.count; i++) {
        M3SideButton *button = [[M3SideButton alloc] initWithFrame:CGRectMake(8, y, 104, 72)];
        button.titleKey = keys[i];
        button.iconName = icons[i];
        button.tag = (NSInteger)i;
        [button addTarget:self action:@selector(sidebarTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.sidebarScroll addSubview:button];
        [self.sideButtons addObject:button];
        y += 78;
    }
    self.sidebarScroll.contentSize = CGSizeMake(120, y + 8);
}

- (void)refreshChrome {
    for (M3SideButton *button in self.sideButtons) [button refreshLocale];
    [self.hud refreshLocale];
    [self.hud setVoiceOn:[[NSUserDefaults standardUserDefaults] boolForKey:@"m3.voiceEnabled"]];
    [self.hud setHeadingUp:self.headingUp];
    self.attribution.text = M3Text(@"map.credit");
    [self applyTheme];
    [self updateHUD];
}

- (void)applyTheme {
    self.view.backgroundColor = [M3Theme baseColor];
    self.sidebar.backgroundColor = [M3Theme cardColor];
    self.sidebarHairline.backgroundColor = [M3Theme borderColor];
    self.attribution.textColor = [M3Theme secondaryTextColor];
    for (M3SideButton *button in self.sideButtons) [button applyTheme];
    [self.hud applyTheme];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)themeSettingChanged {
    [self applyThemeIfNeeded];
    [self applyTheme];
}

- (void)tileCacheCleared {
    if (self.tiles) [self.mapView removeOverlay:self.tiles];
    self.tiles = [[M3TileOverlay alloc] init];
    [self.mapView insertOverlay:self.tiles atIndex:0 level:MKOverlayLevelAboveRoads];
}

- (void)sidebarTapped:(UIButton *)button {
    switch (button.tag) {
        case 0: [self presentSearch:nil]; break;
        case 1: [self presentSearch:@"fuel"]; break;
        case 2: [self presentSearch:@"food"]; break;
        case 3: [self presentSearch:@"tourism"]; break;
        case 4: [self presentSearch:@"health"]; break;
        case 5: [self presentSearch:@"parking"]; break;
        case 6: [self presentFavorites]; break;
        case 7: [self presentPacks]; break;
        default: [self presentSettings]; break;
    }
}

- (CLLocationCoordinate2D)searchOrigin {
    if (self.lastLocation) return self.lastLocation.coordinate;
    return self.mapView.centerCoordinate;
}

- (void)presentSearch:(NSString *)category {
    M3SearchViewController *search = [[M3SearchViewController alloc] init];
    search.delegate = self;
    search.origin = [self searchOrigin];
    search.category = category;
    [self presentController:search];
}

- (void)presentFavorites {
    M3FavoritesViewController *favorites = [[M3FavoritesViewController alloc] init];
    favorites.delegate = self;
    [self presentController:favorites];
}

- (void)presentPacks {
    M3PacksViewController *packs = [[M3PacksViewController alloc] initWithRegion:self.mapView.region routePoints:[self.route sampledPoints:2000] maneuverPoints:[self.route maneuverPoints]];
    [self presentController:packs];
}

- (void)presentSettings {
    [self presentController:[[M3SettingsViewController alloc] init]];
}

- (void)presentController:(UIViewController *)controller {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:controller];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [M3Theme applyNavigationBar:nav.navigationBar];
    controller.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:M3Text(@"common.close") style:UIBarButtonItemStylePlain target:self action:@selector(closeModal)];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)closeModal {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)searchDidPickPlace:(NSDictionary *)place {
    [self dismissViewControllerAnimated:YES completion:^{ [self startRouteToPlace:place]; }];
}

- (void)favoritesDidPickPlace:(NSDictionary *)place {
    [self dismissViewControllerAnimated:YES completion:^{ [self startRouteToPlace:place]; }];
}

- (void)favoritesDidPickArchive:(NSDictionary *)archive {
    [self dismissViewControllerAnimated:YES completion:^{
        M3Route *route = [M3Route routeWithArchive:archive];
        if (route) [self showPreview:route];
    }];
}

- (void)startRouteToPlace:(NSDictionary *)place {
    if (!self.lastLocation) {
        [self alert:M3Text(@"route.needServer")];
        return;
    }
    double lat = [place[@"lat"] doubleValue];
    double lon = [place[@"lon"] doubleValue];
    NSString *name = [place[@"name"] isKindOfClass:[NSString class]] ? place[@"name"] : @"";
    void (^useOffline)(void) = ^{
        [M3OfflineRouter routeFromLatitude:self.lastLocation.coordinate.latitude longitude:self.lastLocation.coordinate.longitude toLatitude:lat toLongitude:lon language:M3ResolvedLanguage() completion:^(NSDictionary *payload, NSError *error) {
            M3Route *route = [payload isKindOfClass:[NSDictionary class]] ? [M3Route routeWithPayload:payload name:name destLat:lat destLon:lon] : nil;
            if (!route) {
                [self alert:M3Text(@"route.failed")];
                return;
            }
            [self showPreview:route];
        }];
    };
    BOOL online = [[M3APIClient sharedClient] hasServer] && [[M3APIClient sharedClient] networkLikelyReachable];
    if (!online) {
        useOffline();
        return;
    }
    [[M3APIClient sharedClient] routeFromLatitude:self.lastLocation.coordinate.latitude longitude:self.lastLocation.coordinate.longitude toLatitude:lat longitude:lon completion:^(id json, NSError *error) {
        M3Route *route = [json isKindOfClass:[NSDictionary class]] ? [M3Route routeWithPayload:json name:name destLat:lat destLon:lon] : nil;
        if (route) {
            [self showPreview:route];
            return;
        }
        BOOL unavailable = [error.domain isEqualToString:NSURLErrorDomain] || error.code == 0 || error.code >= 500;
        if (unavailable) useOffline();
        else [self alert:error.localizedDescription ?: M3Text(@"route.failed")];
    }];
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    CLLocationCoordinate2D coordinate = [self.mapView convertPoint:[gesture locationInView:self.mapView] toCoordinateFromView:self.mapView];
    if (!CLLocationCoordinate2DIsValid(coordinate)) return;
    [self startRouteToPlace:@{@"name": M3Text(@"pin.dropped"), @"lat": @(coordinate.latitude), @"lon": @(coordinate.longitude)}];
}

- (void)installRoute:(M3Route *)route {
    if (self.line) [self.mapView removeOverlay:self.line];
    self.route = route;
    self.line = route.polyline;
    if (self.line) [self.mapView addOverlay:self.line level:MKOverlayLevelAboveLabels];
    self.lastManeuverStep = NSNotFound;
    self.lastManeuverDistance = 1e12;
    self.recalcInFlight = NO;
}

- (void)frameRoute {
    if (!self.route.polyline) return;
    self.mapView.userTrackingMode = MKUserTrackingModeNone;
    self.mapView.pitchEnabled = NO;
    MKMapCamera *camera = [self.mapView.camera copy];
    camera.pitch = 0;
    camera.heading = 0;
    [self.mapView setCamera:camera animated:NO];
    [self.mapView setVisibleMapRect:self.route.polyline.boundingMapRect edgePadding:UIEdgeInsetsMake(72, 36, 210, 36) animated:YES];
}

- (void)showPreview:(M3Route *)route {
    self.navigating = NO;
    self.followPaused = NO;
    [self installRoute:route];
    [self.hud setNavigating:NO];
    [self.hud setFollowPaused:NO];
    [UIApplication sharedApplication].idleTimerDisabled = NO;
    double meters = [route.payload[@"distance_m"] doubleValue];
    double seconds = [route.payload[@"duration_s"] doubleValue];
    [self.hud showPreviewName:route.name distance:M3FormatDistance(meters) duration:M3FormatDuration(seconds) offline:[route.payload[@"offline"] boolValue]];
    [self frameRoute];
    [self updateHUD];
}

- (void)beginNavigationSaving:(BOOL)saving {
    if (!self.route) return;
    self.navigating = YES;
    self.followPaused = NO;
    self.lastCameraTime = 0;
    if (self.lastLocation.course >= 0) self.displayedHeading = self.lastLocation.course;
    [self.hud hidePreview];
    [self.hud setNavigating:YES];
    [self.hud setFollowPaused:NO];
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    [[M3Database sharedDatabase] setActiveRouteArchive:[self.route archive]];
    if (saving) [[M3Database sharedDatabase] saveRouteNamed:self.route.name archive:[self.route archive]];
    self.mapView.userTrackingMode = MKUserTrackingModeNone;
    self.mapView.rotateEnabled = YES;
    self.mapView.pitchEnabled = self.headingUp;
    [self updateFollowCameraForce:YES];
    [self updateHUD];
}

- (void)cancelPreview {
    if (self.navigating) return;
    if (self.line) [self.mapView removeOverlay:self.line];
    self.line = nil;
    self.route = nil;
    [self.hud hidePreview];
    [self updateHUD];
}

- (void)restoreRoute {
    NSDictionary *archive = [[M3Database sharedDatabase] activeRouteArchive];
    M3Route *route = [M3Route routeWithArchive:archive];
    if (!route) return;
    [self installRoute:route];
    [self beginNavigationSaving:NO];
}

- (void)endNavigation {
    if (self.line) [self.mapView removeOverlay:self.line];
    self.line = nil;
    self.route = nil;
    self.navigating = NO;
    self.followPaused = NO;
    [[M3Database sharedDatabase] setActiveRouteArchive:nil];
    [[M3Voice sharedVoice] stop];
    [UIApplication sharedApplication].idleTimerDisabled = NO;
    self.mapView.pitchEnabled = NO;
    [self.hud hidePreview];
    [self.hud setNavigating:NO];
    [self.hud setFollowPaused:NO];
    [self.hud setBanner:nil];
    [self applyTracking];
    [self updateHUD];
}

- (void)toggleVoice {
    BOOL on = ![[NSUserDefaults standardUserDefaults] boolForKey:@"m3.voiceEnabled"];
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"m3.voiceEnabled"];
    [self.hud setVoiceOn:on];
    if (!on) [[M3Voice sharedVoice] stop];
}

- (void)toggleTracking {
    self.headingUp = !self.headingUp;
    [[NSUserDefaults standardUserDefaults] setBool:self.headingUp forKey:@"m3.headingUp"];
    [self applyTracking];
}

- (void)applyTracking {
    [self.hud setHeadingUp:self.headingUp];
    if (self.navigating) {
        self.followPaused = NO;
        self.lastCameraTime = 0;
        self.mapView.userTrackingMode = MKUserTrackingModeNone;
        self.mapView.rotateEnabled = YES;
        self.mapView.pitchEnabled = self.headingUp;
        [self.hud setFollowPaused:NO];
        [self updateFollowCameraForce:YES];
        return;
    }
    self.mapView.pitchEnabled = NO;
    self.mapView.rotateEnabled = self.headingUp;
    if (self.headingUp) {
        [self.mapView setUserTrackingMode:MKUserTrackingModeFollowWithHeading animated:YES];
    } else {
        [self.mapView setUserTrackingMode:MKUserTrackingModeFollow animated:YES];
        MKMapCamera *camera = [self.mapView.camera copy];
        camera.heading = 0;
        camera.pitch = 0;
        [self.mapView setCamera:camera animated:YES];
    }
}

- (void)applyThemeIfNeeded {
    BOOL hasLocation = self.lastLocation != nil;
    double lat = hasLocation ? self.lastLocation.coordinate.latitude : 0;
    double lon = hasLocation ? self.lastLocation.coordinate.longitude : 0;
    NSString *theme = M3EffectiveTheme(lat, lon, hasLocation);
    [[NSUserDefaults standardUserDefaults] setObject:theme forKey:@"m3.effectiveTheme"];
    BOOL changed = ![theme isEqualToString:self.appliedTheme];
    self.appliedTheme = theme;
    if (changed) [self applyTheme];
    if (changed || !self.tiles) {
        if (self.tiles) [self.mapView removeOverlay:self.tiles];
        self.tiles = [[M3TileOverlay alloc] init];
        [self.mapView insertOverlay:self.tiles atIndex:0 level:MKOverlayLevelAboveRoads];
    }
}

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray *)locations {
    CLLocation *location = locations.lastObject;
    if (!location || location.horizontalAccuracy < 0) return;
    self.lastLocation = location;
    if (!self.didCenter) {
        self.didCenter = YES;
        MKCoordinateRegion region = MKCoordinateRegionMakeWithDistance(location.coordinate, 1800, 1800);
        [self.mapView setRegion:region animated:NO];
        [self applyTracking];
    }
    [self applyThemeIfNeeded];
    [self updateFollowCameraForce:NO];
    [self updateUserPuck];
    [self updateHUD];
    [self maybeRecalculate];
}

- (void)locationManager:(CLLocationManager *)manager didUpdateHeading:(CLHeading *)newHeading {
    if (newHeading.headingAccuracy < 0) return;
    if (newHeading.trueHeading >= 0) self.lastTrueHeading = newHeading.trueHeading;
    [self updateFollowCameraForce:NO];
    [self updateUserPuck];
}

- (void)locationManager:(CLLocationManager *)manager didChangeAuthorizationStatus:(CLAuthorizationStatus)status {
    if (status == kCLAuthorizationStatusAuthorizedAlways || status == kCLAuthorizationStatusAuthorizedWhenInUse) {
        [manager startUpdatingLocation];
    }
}

- (void)updateHUD {
    CLLocation *location = self.lastLocation;
    NSString *speed = M3Text(@"common.dash");
    if (location && location.speed >= 0) speed = [NSString stringWithFormat:@"%.0f", location.speed * 3.6];
    NSString *altitude = M3FormatAltitude(location.altitude, location && location.verticalAccuracy >= 0);
    NSString *remaining = M3Text(@"common.dash");
    NSString *eta = M3Text(@"common.dash");
    NSString *maneuver = @"";
    NSString *distance = @"";
    NSString *next = @"";
    if (self.route && location) {
        M3Progress progress = [self.route progressForLatitude:location.coordinate.latitude longitude:location.coordinate.longitude];
        remaining = M3FormatDistance(progress.remaining);
        double speedM = location.speed > 1 ? location.speed : 0;
        if (speedM > 1) eta = M3FormatDuration(progress.remaining / speedM);
        else {
            double total = [self.route.payload[@"duration_s"] doubleValue];
            double whole = [self.route.cumulative.lastObject doubleValue];
            eta = whole > 1 ? M3FormatDuration(total * (progress.remaining / whole)) : M3Text(@"common.dash");
        }
        NSDictionary *step = [self.route stepAtIndex:progress.stepIndex];
        maneuver = [step[@"instruction"] isKindOfClass:[NSString class]] ? step[@"instruction"] : @"";
        distance = M3FormatDistance(progress.maneuverDistance);
        NSDictionary *following = [self.route stepAtIndex:progress.nextIndex];
        next = [following[@"instruction"] isKindOfClass:[NSString class]] ? following[@"instruction"] : @"";
        if (self.navigating) [self speakProgress:progress instruction:maneuver];
        if (!self.navigating) {
            [self.hud setBanner:nil];
        } else if (progress.pathDistance > M3OffRouteMeters) {
            if (!self.recalcInFlight) [self.hud setBanner:M3Text(@"hud.offroute")];
        } else if (!self.recalcInFlight) {
            [self.hud setBanner:nil];
        }
    }
    [self.hud setSpeed:speed altitude:altitude remaining:remaining eta:eta];
    [self.hud setManeuver:maneuver distance:distance next:next];
}

- (void)speakProgress:(M3Progress)progress instruction:(NSString *)instruction {
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"m3.voiceEnabled"] || !instruction.length) return;
    if (progress.stepIndex != self.lastManeuverStep) {
        self.lastManeuverStep = progress.stepIndex;
        self.lastManeuverDistance = 1e12;
    }
    double thresholds[] = {400, 150, 40};
    for (int i = 0; i < 3; i++) {
        if (self.lastManeuverDistance > thresholds[i] && progress.maneuverDistance <= thresholds[i]) {
            NSString *text = [NSString stringWithFormat:M3Text(@"voice.prefix"), (long)llround(progress.maneuverDistance), instruction];
            [[M3Voice sharedVoice] speak:text];
            break;
        }
    }
    self.lastManeuverDistance = progress.maneuverDistance;
}

- (void)maybeRecalculate {
    if (!self.navigating || !self.route || !self.lastLocation || self.recalcInFlight) return;
    M3Progress progress = [self.route progressForLatitude:self.lastLocation.coordinate.latitude longitude:self.lastLocation.coordinate.longitude];
    if (progress.pathDistance <= M3OffRouteMeters) return;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - self.lastRecalc < 12) return;
    double lat = self.route.destLat;
    double lon = self.route.destLon;
    NSString *name = self.route.name;
    double fromLat = self.lastLocation.coordinate.latitude;
    double fromLon = self.lastLocation.coordinate.longitude;
    self.recalcInFlight = YES;
    self.lastRecalc = now;
    // Dead zones: never drop the active route. Try the server briefly, then an offline pack
    // graph, and otherwise keep guiding on the saved route until coverage comes back.
    M3Route *active = self.route;
    void (^adopt)(M3Route *) = ^(M3Route *route) {
        self.recalcInFlight = NO;
        if (!self.navigating || self.route != active) return;
        if (!route) {
            [self.hud setBanner:M3Text(@"route.offlineKept")];
            return;
        }
        [self installRoute:route];
        [[M3Database sharedDatabase] setActiveRouteArchive:[route archive]];
        [self.hud setBanner:nil];
        [self updateHUD];
    };
    void (^offline)(void) = ^{
        [M3OfflineRouter routeFromLatitude:fromLat longitude:fromLon toLatitude:lat toLongitude:lon language:M3ResolvedLanguage() completion:^(NSDictionary *payload, NSError *error) {
            M3Route *route = [payload isKindOfClass:[NSDictionary class]] ? [M3Route routeWithPayload:payload name:name destLat:lat destLon:lon] : nil;
            adopt(route);
        }];
    };
    if (![[M3APIClient sharedClient] hasServer] || [[M3APIClient sharedClient] tilesPaused]) {
        [self.hud setBanner:M3Text(@"route.offlineKept")];
        offline();
        return;
    }
    [self.hud setBanner:M3Text(@"hud.recalculating")];
    [[M3APIClient sharedClient] routeFromLatitude:fromLat longitude:fromLon toLatitude:lat longitude:lon timeout:10 completion:^(id json, NSError *error) {
        M3Route *route = [json isKindOfClass:[NSDictionary class]] ? [M3Route routeWithPayload:json name:name destLat:lat destLon:lon] : nil;
        if (route) {
            adopt(route);
            return;
        }
        offline();
    }];
}

- (double)desiredHeading {
    CLLocation *location = self.lastLocation;
    if (location && location.speed > 1.5 && location.course >= 0) return location.course;
    if (self.lastTrueHeading >= 0) return self.lastTrueHeading;
    return self.displayedHeading;
}

- (double)headingDeltaFrom:(double)current to:(double)target {
    return fmod(target - current + 540.0, 360.0) - 180.0;
}

- (void)updateFollowCameraForce:(BOOL)force {
    if (!self.navigating || self.followPaused || !self.lastLocation) return;
    double target = [self desiredHeading];
    if (force && self.lastCameraTime == 0) {
        self.displayedHeading = target;
    } else {
        double delta = [self headingDeltaFrom:self.displayedHeading to:target];
        if (fabs(delta) >= 2.5) {
            self.displayedHeading = fmod(self.displayedHeading + delta * 0.30 + 360.0, 360.0);
        }
    }
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    double headingStep = fabs([self headingDeltaFrom:self.lastAppliedHeading to:self.displayedHeading]);
    CLLocationCoordinate2D here = self.lastLocation.coordinate;
    double moved = 0;
    if (self.hasCameraCenter) {
        double dLat = (here.latitude - self.lastCameraCenter.latitude) * 110540.0;
        double lonScale = 111320.0 * cos(here.latitude * M_PI / 180.0);
        double dLon = (here.longitude - self.lastCameraCenter.longitude) * lonScale;
        moved = hypot(dLat, dLon);
    }
    BOOL due = force || (now - self.lastCameraTime >= 0.45) || headingStep >= 8.0 || moved >= 20.0;
    if (!due) {
        [self updateUserPuck];
        return;
    }
    self.lastCameraTime = now;
    self.lastAppliedHeading = self.displayedHeading;
    self.lastCameraCenter = here;
    self.hasCameraCenter = YES;
    CLLocationCoordinate2D center = here;
    double pitch = 0;
    double heading = 0;
    double distance = 900;
    if (self.headingUp) {
        double speed = self.lastLocation.speed > 0 ? self.lastLocation.speed : 0;
        double ahead = 70;
        if (speed > 5) ahead = MIN(120, 70 + (speed - 5) * 4);
        double radians = self.displayedHeading * M_PI / 180.0;
        center.latitude += (ahead * cos(radians)) / 110540.0;
        double lonScale = 111320.0 * cos(here.latitude * M_PI / 180.0);
        if (fabs(lonScale) < 1) lonScale = 1;
        center.longitude += (ahead * sin(radians)) / lonScale;
        double blend = 0;
        if (speed > 8) blend = MIN(1, (speed - 8) / 17.0);
        distance = 350 + blend * 250;
        pitch = 45;
        heading = self.displayedHeading;
    }
    self.mapView.pitchEnabled = self.headingUp;
    MKMapCamera *camera = [MKMapCamera cameraLookingAtCenterCoordinate:center fromDistance:distance pitch:pitch heading:heading];
    self.suppressCamera = YES;
    self.cameraToken += 1;
    NSUInteger token = self.cameraToken;
    [UIView animateWithDuration:0.55 delay:0 options:(UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveLinear | UIViewAnimationOptionAllowUserInteraction) animations:^{
        [self.mapView setCamera:camera animated:NO];
    } completion:^(BOOL finished) {
        if (token == self.cameraToken) self.suppressCamera = NO;
        [self updateUserPuck];
    }];
    [self updateUserPuck];
}

- (UIImage *)navigationPuckImage {
    if (self.puckImage) return self.puckImage;
    CGSize size = CGSizeMake(40, 40);
    UIGraphicsBeginImageContextWithOptions(size, NO, 2);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGRect halo = CGRectInset(CGRectMake(0, 0, 40, 40), 2, 2);
    [[UIColor colorWithWhite:1 alpha:0.34] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:halo] fill];
    UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(halo, 1.2, 1.2)];
    ring.lineWidth = 1.6;
    [[UIColor whiteColor] setStroke];
    [ring stroke];
    UIBezierPath *arrow = [UIBezierPath bezierPath];
    [arrow moveToPoint:CGPointMake(20, 7)];
    [arrow addLineToPoint:CGPointMake(30, 31)];
    [arrow addLineToPoint:CGPointMake(20, 25)];
    [arrow addLineToPoint:CGPointMake(10, 31)];
    [arrow closePath];
    CGContextSetShadowWithColor(context, CGSizeMake(0, 1.5), 3, [UIColor colorWithWhite:0 alpha:0.35].CGColor);
    [[UIColor colorWithRed:0x0A / 255.0 green:0x84 / 255.0 blue:0xFF / 255.0 alpha:1] setFill];
    [arrow fill];
    self.puckImage = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return self.puckImage;
}

- (void)updateUserPuck {
    MKAnnotationView *view = [self.mapView viewForAnnotation:self.mapView.userLocation];
    if (!view) return;
    double vehicle = [self desiredHeading];
    double delta = [self headingDeltaFrom:self.mapView.camera.heading to:vehicle];
    view.transform = CGAffineTransformMakeRotation((CGFloat)(delta * M_PI / 180.0));
}

- (MKAnnotationView *)mapView:(MKMapView *)mapView viewForAnnotation:(id<MKAnnotation>)annotation {
    if (![annotation isKindOfClass:[MKUserLocation class]]) return nil;
    MKAnnotationView *view = [mapView dequeueReusableAnnotationViewWithIdentifier:@"m3.puck"];
    if (!view) {
        view = [[MKAnnotationView alloc] initWithAnnotation:annotation reuseIdentifier:@"m3.puck"];
        view.canShowCallout = NO;
        view.enabled = NO;
        view.image = [self navigationPuckImage];
        view.bounds = CGRectMake(0, 0, 40, 40);
    } else {
        view.annotation = annotation;
    }
    double delta = [self headingDeltaFrom:mapView.camera.heading to:[self desiredHeading]];
    view.transform = CGAffineTransformMakeRotation((CGFloat)(delta * M_PI / 180.0));
    return view;
}

- (void)mapView:(MKMapView *)mapView didAddAnnotationViews:(NSArray *)views {
    [self updateUserPuck];
}

- (BOOL)mapGestureInProgress {
    NSMutableArray *gestures = [NSMutableArray array];
    if (self.mapView.gestureRecognizers) [gestures addObjectsFromArray:self.mapView.gestureRecognizers];
    for (UIView *subview in self.mapView.subviews) {
        if (subview.gestureRecognizers) [gestures addObjectsFromArray:subview.gestureRecognizers];
    }
    for (UIGestureRecognizer *gesture in gestures) {
        if (gesture.state == UIGestureRecognizerStateBegan || gesture.state == UIGestureRecognizerStateChanged) return YES;
    }
    return NO;
}

- (void)mapView:(MKMapView *)mapView regionWillChangeAnimated:(BOOL)animated {
    if (!self.navigating || self.suppressCamera) return;
    if ([self mapGestureInProgress]) {
        self.followPaused = YES;
        [self.hud setFollowPaused:YES];
    }
}

- (void)recenterNavigation {
    self.followPaused = NO;
    self.lastCameraTime = 0;
    [self.hud setFollowPaused:NO];
    [self updateFollowCameraForce:YES];
}

- (MKOverlayRenderer *)mapView:(MKMapView *)mapView rendererForOverlay:(id<MKOverlay>)overlay {
    if ([overlay isKindOfClass:[M3TileOverlay class]]) {
        return [[MKTileOverlayRenderer alloc] initWithTileOverlay:(MKTileOverlay *)overlay];
    }
    if ([overlay isKindOfClass:[MKPolyline class]]) {
        MKPolylineRenderer *renderer = [[MKPolylineRenderer alloc] initWithPolyline:(MKPolyline *)overlay];
        renderer.strokeColor = [UIColor colorWithRed:0.12 green:0.47 blue:0.95 alpha:0.95];
        renderer.lineWidth = 7;
        renderer.lineCap = kCGLineCapRound;
        renderer.lineJoin = kCGLineJoinRound;
        return renderer;
    }
    return [[MKOverlayRenderer alloc] initWithOverlay:overlay];
}

- (void)alert:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:M3Text(@"app.name") message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:M3Text(@"common.ok") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
