// Maps3 — yangrandeza — MIT License

#import <UIKit/UIKit.h>

@interface M3SideButton : UIButton
@property (copy, nonatomic) NSString *titleKey;
@property (copy, nonatomic) NSString *iconName;
- (void)refreshLocale;
- (void)applyTheme;
@end
