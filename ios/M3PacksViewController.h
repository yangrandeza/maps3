// Maps3 — yangrandeza — MIT License

#import <MapKit/MapKit.h>
#import <UIKit/UIKit.h>

@interface M3PacksViewController : UITableViewController
- (instancetype)initWithRegion:(MKCoordinateRegion)region routePoints:(NSArray *)routePoints;
- (instancetype)initWithRegion:(MKCoordinateRegion)region routePoints:(NSArray *)routePoints maneuverPoints:(NSArray *)maneuverPoints;
@end
