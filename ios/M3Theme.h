// Maps3 — yangrandeza — MIT License

#import <UIKit/UIKit.h>

extern NSString * const M3ThemeDidChangeNotification;

@interface M3Theme : NSObject
+ (BOOL)isDark;
+ (UIColor *)baseColor;
+ (UIColor *)cardColor;
+ (UIColor *)textColor;
+ (UIColor *)secondaryTextColor;
+ (UIColor *)borderColor;
+ (UIColor *)accentColor;
+ (UIColor *)successColor;
+ (UIStatusBarStyle)statusBarStyle;
+ (void)applyNavigationBar:(UINavigationBar *)bar;
+ (void)applyTableView:(UITableView *)tableView;
+ (void)applyCell:(UITableViewCell *)cell;
+ (void)applyTextField:(UITextField *)field;
+ (void)applySearchBar:(UISearchBar *)searchBar;
+ (void)applySectionChrome:(UIView *)view;
+ (UIFont *)digitFontOfSize:(CGFloat)size;
+ (UIFont *)titleFont;
+ (UIFont *)bodyFont;
+ (UIFont *)captionFont;
+ (void)applyCard:(UIView *)view;
+ (void)applyPrimaryButton:(UIButton *)button title:(NSString *)title;
+ (void)applySecondaryButton:(UIButton *)button title:(NSString *)title;
+ (CGFloat)footerHeight;
@end
