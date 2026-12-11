// Maps3 — yangrandeza — MIT License

#import "M3Theme.h"
#import <QuartzCore/QuartzCore.h>

NSString * const M3ThemeDidChangeNotification = @"M3ThemeDidChangeNotification";

@implementation M3Theme

+ (BOOL)isDark {
    return ![[[NSUserDefaults standardUserDefaults] stringForKey:@"m3.effectiveTheme"] isEqualToString:@"light"];
}

+ (UIColor *)hex:(unsigned)value {
    return [UIColor colorWithRed:((value >> 16) & 255) / 255.0
                           green:((value >> 8) & 255) / 255.0
                            blue:(value & 255) / 255.0
                           alpha:1];
}

+ (UIColor *)baseColor {
    return [self isDark] ? [self hex:0x0F141B] : [self hex:0xF4F6F9];
}

+ (UIColor *)cardColor {
    return [self isDark] ? [self hex:0x18202B] : [UIColor whiteColor];
}

+ (UIColor *)textColor {
    return [self isDark] ? [self hex:0xF4F7FB] : [self hex:0x0F141B];
}

+ (UIColor *)secondaryTextColor {
    return [self isDark] ? [UIColor colorWithWhite:1 alpha:0.62] : [self hex:0x5C6B7A];
}

+ (UIColor *)borderColor {
    return [self isDark] ? [UIColor colorWithWhite:1 alpha:0.10] : [self hex:0xDCE2EA];
}

+ (UIStatusBarStyle)statusBarStyle {
    return [self isDark] ? UIStatusBarStyleLightContent : UIStatusBarStyleDefault;
}

+ (UIColor *)accentColor {
    return [self isDark] ? [self hex:0x0A84FF] : [self hex:0x007AFF];
}

+ (UIColor *)successColor {
    return [self hex:0x22C55E];
}

+ (UIFont *)digitFontOfSize:(CGFloat)size {
    return [UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightSemibold];
}

+ (UIFont *)titleFont {
    return [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
}

+ (UIFont *)bodyFont {
    return [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
}

+ (UIFont *)captionFont {
    return [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
}

+ (void)applyCard:(UIView *)view {
    view.backgroundColor = [self cardColor];
    view.layer.cornerRadius = 16;
    view.layer.borderWidth = 1;
    view.layer.borderColor = [self borderColor].CGColor;
    view.clipsToBounds = YES;
}

+ (void)applyPrimaryButton:(UIButton *)button title:(NSString *)title {
    button.backgroundColor = [self accentColor];
    button.layer.cornerRadius = 12;
    button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
}

+ (void)applySecondaryButton:(UIButton *)button title:(NSString *)title {
    button.backgroundColor = [UIColor clearColor];
    button.layer.cornerRadius = 12;
    button.layer.borderWidth = 1;
    button.layer.borderColor = [self accentColor].CGColor;
    button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[self accentColor] forState:UIControlStateNormal];
}

+ (CGFloat)footerHeight {
    return 104;
}

+ (void)applyNavigationBar:(UINavigationBar *)bar {
    if (!bar) return;
    bar.barTintColor = [self cardColor];
    bar.tintColor = [self accentColor];
    bar.titleTextAttributes = @{NSForegroundColorAttributeName: [self textColor]};
    bar.barStyle = [self isDark] ? UIBarStyleBlack : UIBarStyleDefault;
    bar.translucent = NO;
}

+ (void)applyTableView:(UITableView *)tableView {
    if (!tableView) return;
    tableView.backgroundColor = [self baseColor];
    tableView.separatorColor = [self borderColor];
    if (!tableView.backgroundView) tableView.backgroundView = [[UIView alloc] init];
    tableView.backgroundView.backgroundColor = [self baseColor];
}

+ (void)applyCell:(UITableViewCell *)cell {
    if (!cell) return;
    cell.backgroundColor = [self cardColor];
    cell.textLabel.textColor = [self textColor];
    cell.detailTextLabel.textColor = [self secondaryTextColor];
    cell.tintColor = [self accentColor];
    UIView *selected = [[UIView alloc] init];
    selected.backgroundColor = [[self accentColor] colorWithAlphaComponent:0.16];
    cell.selectedBackgroundView = selected;
}

+ (void)applyTextField:(UITextField *)field {
    if (!field) return;
    field.textColor = [self textColor];
    field.tintColor = [self accentColor];
    field.backgroundColor = [self cardColor];
    field.keyboardAppearance = [self isDark] ? UIKeyboardAppearanceDark : UIKeyboardAppearanceLight;
    if (field.placeholder.length) {
        field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:field.placeholder attributes:@{NSForegroundColorAttributeName: [self secondaryTextColor]}];
    }
}

+ (UITextField *)embeddedTextFieldInView:(UIView *)view {
    if ([view isKindOfClass:[UITextField class]]) return (UITextField *)view;
    for (UIView *subview in view.subviews) {
        UITextField *found = [self embeddedTextFieldInView:subview];
        if (found) return found;
    }
    return nil;
}

+ (void)applySearchBar:(UISearchBar *)searchBar {
    if (!searchBar) return;
    searchBar.barTintColor = [self cardColor];
    searchBar.backgroundColor = [self baseColor];
    searchBar.tintColor = [self accentColor];
    searchBar.searchBarStyle = UISearchBarStyleMinimal;
    searchBar.keyboardAppearance = [self isDark] ? UIKeyboardAppearanceDark : UIKeyboardAppearanceLight;
    UITextField *field = [self embeddedTextFieldInView:searchBar];
    if (!field) return;
    field.textColor = [self textColor];
    field.backgroundColor = [self cardColor];
    field.keyboardAppearance = searchBar.keyboardAppearance;
    NSString *placeholder = searchBar.placeholder.length ? searchBar.placeholder : field.placeholder;
    if (placeholder.length) {
        field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholder attributes:@{NSForegroundColorAttributeName: [self secondaryTextColor]}];
    }
}

+ (void)applySectionChrome:(UIView *)view {
    if (![view isKindOfClass:[UITableViewHeaderFooterView class]]) return;
    UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
    header.textLabel.textColor = [self secondaryTextColor];
    header.contentView.backgroundColor = [self baseColor];
    if (!header.backgroundView) header.backgroundView = [[UIView alloc] init];
    header.backgroundView.backgroundColor = [self baseColor];
}

@end
