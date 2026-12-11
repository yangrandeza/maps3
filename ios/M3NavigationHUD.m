// Maps3 — yangrandeza — MIT License

#import "M3NavigationHUD.h"
#import "M3Locale.h"
#import "M3Theme.h"
#import <QuartzCore/QuartzCore.h>

@interface M3NavigationHUD ()
@property (strong, nonatomic) UIView *bannerView;
@property (strong, nonatomic) UILabel *maneuverLabel;
@property (strong, nonatomic) UILabel *distanceLabel;
@property (strong, nonatomic) UILabel *nextLabel;
@property (strong, nonatomic) UILabel *statusLabel;
@property (strong, nonatomic) UIView *tripBar;
@property (strong, nonatomic) UILabel *speedLabel;
@property (strong, nonatomic) UILabel *speedUnit;
@property (strong, nonatomic) UILabel *altitudeLabel;
@property (strong, nonatomic) UILabel *altitudeCaption;
@property (strong, nonatomic) UILabel *remainingLabel;
@property (strong, nonatomic) UILabel *remainingCaption;
@property (strong, nonatomic) UILabel *etaLabel;
@property (strong, nonatomic) UILabel *etaCaption;
@property (strong, nonatomic) UIButton *voiceButton;
@property (strong, nonatomic) UIButton *endButton;
@property (strong, nonatomic) UIButton *trackButton;
@property (strong, nonatomic) UIView *previewCard;
@property (strong, nonatomic) UILabel *previewName;
@property (strong, nonatomic) UILabel *previewDistance;
@property (strong, nonatomic) UILabel *previewDuration;
@property (strong, nonatomic) UIButton *startButton;
@property (strong, nonatomic) UIButton *cancelButton;
@property (strong, nonatomic) UIButton *recenterButton;
@property (assign, nonatomic) BOOL navigating;
@property (assign, nonatomic) BOOL voiceOn;
@property (assign, nonatomic) BOOL headingUp;
@property (strong, nonatomic) UILabel *previewBadge;
@property (strong, nonatomic) UIView *tripHairline;
@property (assign, nonatomic) BOOL previewVisible;
@property (assign, nonatomic) BOOL previewOffline;
@end

@implementation M3NavigationHUD

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.bannerView = [[UIView alloc] init];
        self.bannerView.layer.cornerRadius = 12;
        self.bannerView.userInteractionEnabled = NO;
        [self addSubview:self.bannerView];
        self.maneuverLabel = [self labelWithSize:20 bold:YES];
        self.distanceLabel = [self labelWithSize:28 bold:YES];
        self.nextLabel = [self labelWithSize:14 bold:NO];
        [self.bannerView addSubview:self.maneuverLabel];
        [self.bannerView addSubview:self.distanceLabel];
        [self.bannerView addSubview:self.nextLabel];
        self.statusLabel = [self labelWithSize:15 bold:YES];
        self.statusLabel.backgroundColor = [UIColor colorWithRed:0.75 green:0.42 blue:0.05 alpha:0.94];
        self.statusLabel.textAlignment = NSTextAlignmentCenter;
        self.statusLabel.layer.cornerRadius = 8;
        self.statusLabel.clipsToBounds = YES;
        self.statusLabel.hidden = YES;
        [self addSubview:self.statusLabel];
        self.tripBar = [[UIView alloc] init];
        self.tripBar.userInteractionEnabled = NO;
        self.tripHairline = [[UIView alloc] init];
        [self.tripBar addSubview:self.tripHairline];
        [self addSubview:self.tripBar];
        self.speedLabel = [self labelWithSize:48 bold:YES];
        self.speedUnit = [self labelWithSize:13 bold:YES];
        self.altitudeLabel = [self labelWithSize:20 bold:YES];
        self.altitudeCaption = [self caption];
        self.remainingLabel = [self labelWithSize:20 bold:YES];
        self.remainingCaption = [self caption];
        self.etaLabel = [self labelWithSize:20 bold:YES];
        self.etaCaption = [self caption];
        for (UILabel *label in @[self.speedLabel, self.speedUnit, self.altitudeLabel, self.altitudeCaption, self.remainingLabel, self.remainingCaption, self.etaLabel, self.etaCaption]) {
            [self.tripBar addSubview:label];
        }
        self.voiceButton = [self toolButton];
        self.endButton = [self toolButton];
        self.trackButton = [self toolButton];
        [self.voiceButton addTarget:self action:@selector(voiceTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.endButton addTarget:self action:@selector(endTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.trackButton addTarget:self action:@selector(trackTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:self.voiceButton];
        [self addSubview:self.endButton];
        [self addSubview:self.trackButton];
        self.previewCard = [[UIView alloc] init];
        self.previewName = [self labelWithSize:20 bold:YES];
        self.previewDistance = [self labelWithSize:28 bold:YES];
        self.previewDuration = [self labelWithSize:18 bold:NO];
        self.startButton = [self toolButton];
        self.cancelButton = [self toolButton];
        self.recenterButton = [self toolButton];
        self.recenterButton.hidden = YES;
        self.previewBadge = [self labelWithSize:12 bold:YES];
        self.previewBadge.textAlignment = NSTextAlignmentCenter;
        self.previewBadge.layer.cornerRadius = 10;
        self.previewBadge.clipsToBounds = YES;
        self.previewCard.hidden = YES;
        [self.startButton addTarget:self action:@selector(startTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.cancelButton addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.recenterButton addTarget:self action:@selector(recenterTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.previewCard addSubview:self.previewBadge];
        [self.previewCard addSubview:self.previewName];
        [self.previewCard addSubview:self.previewDistance];
        [self.previewCard addSubview:self.previewDuration];
        [self.previewCard addSubview:self.startButton];
        [self.previewCard addSubview:self.cancelButton];
        [self addSubview:self.previewCard];
        [self addSubview:self.recenterButton];
        [self refreshLocale];
        [self applyTheme];
    }
    return self;
}

- (UILabel *)labelWithSize:(CGFloat)size bold:(BOOL)bold {
    UILabel *label = [[UILabel alloc] init];
    label.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.6;
    label.backgroundColor = [UIColor clearColor];
    return label;
}

- (UILabel *)caption {
    return [self labelWithSize:11 bold:NO];
}

- (UIButton *)toolButton {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    button.titleLabel.numberOfLines = 2;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    return button;
}

- (void)styleFloatingButton:(UIButton *)button active:(BOOL)active {
    button.backgroundColor = [M3Theme cardColor];
    button.layer.cornerRadius = 12;
    button.layer.borderWidth = 1;
    button.layer.borderColor = [M3Theme borderColor].CGColor;
    button.layer.masksToBounds = NO;
    button.layer.shadowColor = [UIColor colorWithWhite:0 alpha:0.28].CGColor;
    button.layer.shadowOpacity = 1;
    button.layer.shadowRadius = 4;
    button.layer.shadowOffset = CGSizeMake(0, 2);
    if (!CGRectIsEmpty(button.bounds)) {
        button.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:button.bounds cornerRadius:12].CGPath;
    }
    button.tintColor = active ? [M3Theme accentColor] : [M3Theme textColor];
    [button setTitleColor:[M3Theme textColor] forState:UIControlStateNormal];
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.bannerView || hit == self.tripBar || hit == self.statusLabel || hit == self.previewCard) return nil;
    return hit;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    CGFloat footer = [M3Theme footerHeight];
    self.bannerView.hidden = !self.navigating;
    self.voiceButton.hidden = !self.navigating;
    self.endButton.hidden = !self.navigating;
    self.previewCard.hidden = !self.previewVisible;
    self.trackButton.hidden = self.previewVisible;
    self.bannerView.frame = CGRectMake(8, 8, width - 16, 92);
    self.distanceLabel.frame = CGRectMake(12, 8, width - 180, 34);
    self.maneuverLabel.frame = CGRectMake(12, 40, width - 180, 24);
    self.nextLabel.frame = CGRectMake(12, 64, width - 180, 20);
    self.voiceButton.frame = CGRectMake(width - 80, 18, 64, 64);
    self.endButton.frame = CGRectMake(width - 152, 28, 64, 44);
    CGFloat statusTop = self.navigating ? 108 : 8;
    self.statusLabel.frame = CGRectMake(8, statusTop, width - 16, 34);
    self.tripBar.frame = CGRectMake(0, height - footer, width, footer);
    [M3Theme applyCard:self.previewCard];
    self.previewCard.frame = CGRectMake(12, height - footer - 176, width - 24, 164);
    self.previewBadge.hidden = !self.previewOffline;
    self.previewBadge.text = M3Text(@"route.offlineBadge");
    self.previewBadge.backgroundColor = [M3Theme successColor];
    self.previewBadge.textColor = [UIColor whiteColor];
    self.previewBadge.frame = CGRectMake(16, 10, 148, 22);
    self.previewName.frame = CGRectMake(16, self.previewOffline ? 36 : 12, width - 56, 28);
    self.previewName.textColor = [M3Theme textColor];
    self.previewDistance.frame = CGRectMake(16, 42, (width - 56) / 2, 34);
    self.previewDistance.font = [M3Theme digitFontOfSize:26];
    self.previewDistance.textColor = [M3Theme textColor];
    self.previewDuration.frame = CGRectMake(16 + (width - 56) / 2, 46, (width - 56) / 2, 28);
    self.previewDuration.font = [M3Theme digitFontOfSize:18];
    self.previewDuration.textColor = [M3Theme secondaryTextColor];
    self.startButton.frame = CGRectMake(16, 92, (width - 72) * 0.58, 52);
    self.cancelButton.frame = CGRectMake(CGRectGetMaxX(self.startButton.frame) + 8, 92, (width - 72) * 0.42, 52);
    [M3Theme applyPrimaryButton:self.startButton title:M3Text(@"nav.start")];
    [M3Theme applySecondaryButton:self.cancelButton title:M3Text(@"common.cancel")];
    self.recenterButton.frame = CGRectMake(width - 148, height - footer - 68, 132, 52);
    [M3Theme applyPrimaryButton:self.recenterButton title:M3Text(@"hud.recenter")];
    self.distanceLabel.font = [M3Theme digitFontOfSize:28];
    self.speedLabel.font = [M3Theme digitFontOfSize:40];
    self.altitudeLabel.font = [M3Theme digitFontOfSize:20];
    self.remainingLabel.font = [M3Theme digitFontOfSize:20];
    self.etaLabel.font = [M3Theme digitFontOfSize:20];
    self.speedLabel.frame = CGRectMake(12, 8, 120, 52);
    self.speedUnit.frame = CGRectMake(12, 60, 120, 18);
    CGFloat column = 150;
    self.altitudeCaption.frame = CGRectMake(column, 10, 110, 16);
    self.altitudeLabel.frame = CGRectMake(column, 28, 110, 28);
    self.remainingCaption.frame = CGRectMake(column + 120, 10, 120, 16);
    self.remainingLabel.frame = CGRectMake(column + 120, 28, 120, 28);
    self.etaCaption.frame = CGRectMake(column + 250, 10, 120, 16);
    self.etaLabel.frame = CGRectMake(column + 250, 28, 140, 28);
    self.trackButton.frame = CGRectMake(width - 80, height - footer - 76, 64, 64);
    self.tripHairline.frame = CGRectMake(0, 0, width, 1);
    [self applyTheme];
}

- (void)setNavigating:(BOOL)navigating {
    _navigating = navigating;
    [self setNeedsLayout];
}

- (void)setSpeed:(NSString *)speed altitude:(NSString *)altitude remaining:(NSString *)remaining eta:(NSString *)eta {
    self.speedLabel.text = speed;
    self.altitudeLabel.text = altitude;
    self.remainingLabel.text = remaining;
    self.etaLabel.text = eta;
}

- (void)setManeuver:(NSString *)maneuver distance:(NSString *)distance next:(NSString *)next {
    self.maneuverLabel.text = maneuver;
    self.distanceLabel.text = distance;
    self.nextLabel.text = next.length ? [NSString stringWithFormat:@"%@ %@", M3Text(@"hud.then"), next] : @"";
}

- (void)setBanner:(NSString *)text {
    self.statusLabel.hidden = !text.length;
    self.statusLabel.text = text;
}

- (void)applyIcon:(NSString *)name toButton:(UIButton *)button label:(NSString *)label {
    UIImage *icon = [[UIImage imageNamed:name] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [button setImage:icon forState:UIControlStateNormal];
    [button setTitle:@"" forState:UIControlStateNormal];
    button.accessibilityLabel = label;
}

- (void)applyTheme {
    self.bannerView.backgroundColor = [UIColor colorWithRed:0x0F / 255.0 green:0x29 / 255.0 blue:0x42 / 255.0 alpha:1];
    self.maneuverLabel.textColor = [UIColor whiteColor];
    self.distanceLabel.textColor = [UIColor whiteColor];
    self.nextLabel.textColor = [UIColor colorWithWhite:1 alpha:0.82];
    self.statusLabel.textColor = [UIColor whiteColor];
    self.tripBar.backgroundColor = [M3Theme cardColor];
    self.tripHairline.backgroundColor = [M3Theme borderColor];
    for (UILabel *metric in @[self.speedLabel, self.altitudeLabel, self.remainingLabel, self.etaLabel]) {
        metric.textColor = [M3Theme textColor];
    }
    for (UILabel *caption in @[self.speedUnit, self.altitudeCaption, self.remainingCaption, self.etaCaption]) {
        caption.textColor = [M3Theme secondaryTextColor];
    }
    [self styleFloatingButton:self.voiceButton active:self.voiceOn];
    [self styleFloatingButton:self.endButton active:NO];
    [self styleFloatingButton:self.trackButton active:self.headingUp];
    [self styleFloatingButton:self.recenterButton active:NO];
    [M3Theme applyCard:self.previewCard];
    self.previewName.textColor = [M3Theme textColor];
    self.previewDistance.textColor = [M3Theme textColor];
    self.previewDuration.textColor = [M3Theme secondaryTextColor];
    self.previewBadge.backgroundColor = [M3Theme successColor];
    self.previewBadge.textColor = [UIColor whiteColor];
}

- (void)setVoiceOn:(BOOL)on {
    _voiceOn = on;
    [self applyIcon:(on ? @"icon_volume" : @"icon_volume_off") toButton:self.voiceButton label:M3Text(on ? @"hud.voiceOn" : @"hud.voiceOff")];
}

- (void)setHeadingUp:(BOOL)headingUp {
    _headingUp = headingUp;
    [self applyIcon:(headingUp ? @"icon_navigation" : @"icon_compass") toButton:self.trackButton label:M3Text(headingUp ? @"hud.trackingHeading" : @"hud.trackingNorth")];
}

- (void)showPreviewName:(NSString *)name distance:(NSString *)distance duration:(NSString *)duration offline:(BOOL)offline {
    self.previewVisible = YES;
    self.previewOffline = offline;
    self.previewName.text = name.length ? name : M3Text(@"pin.dropped");
    self.previewDistance.text = distance;
    self.previewDuration.text = duration;
    [self setNeedsLayout];
}

- (void)hidePreview {
    self.previewVisible = NO;
    self.previewOffline = NO;
    [self setNeedsLayout];
}

- (void)setFollowPaused:(BOOL)paused {
    self.recenterButton.hidden = !paused;
    [self setNeedsLayout];
}

- (void)startTapped { if (self.onStart) self.onStart(); }
- (void)cancelTapped { if (self.onCancelPreview) self.onCancelPreview(); }
- (void)recenterTapped { if (self.onRecenter) self.onRecenter(); }

- (void)refreshLocale {
    self.speedUnit.text = M3Text(@"hud.speedUnit");
    self.altitudeCaption.text = M3Text(@"hud.altitude");
    self.remainingCaption.text = M3Text(@"hud.remaining");
    self.etaCaption.text = M3Text(@"hud.eta");
    [self applyIcon:@"icon_close" toButton:self.endButton label:M3Text(@"hud.end")];
    [self applyIcon:@"icon_locate" toButton:self.recenterButton label:M3Text(@"hud.recenter")];
    [self setVoiceOn:self.voiceOn];
    [self setHeadingUp:self.headingUp];
}

- (void)voiceTapped { if (self.onVoice) self.onVoice(); }
- (void)endTapped { if (self.onEnd) self.onEnd(); }
- (void)trackTapped { if (self.onTracking) self.onTracking(); }

@end
