// Maps3 — yangrandeza — MIT License

#import <CoreLocation/CoreLocation.h>
#import <UIKit/UIKit.h>

@protocol M3SearchDelegate <NSObject>
- (void)searchDidPickPlace:(NSDictionary *)place;
@end

@interface M3SearchViewController : UITableViewController
@property (weak, nonatomic) id<M3SearchDelegate> delegate;
@property (assign, nonatomic) CLLocationCoordinate2D origin;
@property (copy, nonatomic) NSString *category;
@end
