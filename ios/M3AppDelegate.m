// Maps3 — yangrandeza — MIT License

#import "M3AppDelegate.h"
#import "M3Locale.h"
#import "M3MapViewController.h"
#import "M3Theme.h"
#import "M3TileStore.h"

@implementation M3AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    M3BootstrapLocale();
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [M3Theme baseColor];
    self.window.rootViewController = [[M3MapViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
    [[M3TileStore sharedStore] trimMemory];
}

@end
