// Maps3 — yangrandeza — MIT License

#import <UIKit/UIKit.h>

@protocol M3FavoritesDelegate <NSObject>
- (void)favoritesDidPickPlace:(NSDictionary *)place;
- (void)favoritesDidPickArchive:(NSDictionary *)archive;
@end

@interface M3FavoritesViewController : UITableViewController
@property (weak, nonatomic) id<M3FavoritesDelegate> delegate;
@end
