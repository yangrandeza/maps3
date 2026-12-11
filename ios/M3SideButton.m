// Maps3 — yangrandeza — MIT License

#import "M3SideButton.h"
#import "M3Locale.h"
#import "M3Theme.h"
#import <QuartzCore/QuartzCore.h>

@implementation M3SideButton

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.cornerRadius = 12;
        self.clipsToBounds = YES;
        self.titleLabel.textAlignment = NSTextAlignmentCenter;
        self.titleLabel.numberOfLines = 2;
        self.titleLabel.adjustsFontSizeToFitWidth = YES;
        self.titleLabel.minimumScaleFactor = 0.65;
        self.titleLabel.font = [M3Theme captionFont];
        self.imageView.contentMode = UIViewContentModeScaleAspectFit;
        [self setTitleColor:[M3Theme textColor] forState:UIControlStateNormal];
        self.tintColor = [M3Theme textColor];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    self.imageView.frame = CGRectMake((width - 24) / 2.0, 8, 24, 24);
    self.titleLabel.frame = CGRectMake(2, 34, width - 4, height - 38);
}

- (void)refreshLocale {
    NSString *title = M3Text(self.titleKey);
    [self setTitle:title forState:UIControlStateNormal];
    [self setTitleColor:[M3Theme textColor] forState:UIControlStateNormal];
    self.tintColor = [M3Theme textColor];
    self.accessibilityLabel = title;
    if (self.iconName.length) {
        UIImage *icon = [[UIImage imageNamed:self.iconName] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        [self setImage:icon forState:UIControlStateNormal];
    }
}

- (void)applyTheme {
    [self refreshLocale];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? [[M3Theme accentColor] colorWithAlphaComponent:0.22] : [UIColor clearColor];
}

@end
