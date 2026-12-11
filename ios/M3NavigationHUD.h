// Maps3 — yangrandeza — MIT License

#import <UIKit/UIKit.h>

@interface M3NavigationHUD : UIView
@property (copy, nonatomic) void (^onVoice)(void);
@property (copy, nonatomic) void (^onEnd)(void);
@property (copy, nonatomic) void (^onTracking)(void);
@property (copy, nonatomic) void (^onStart)(void);
@property (copy, nonatomic) void (^onCancelPreview)(void);
@property (copy, nonatomic) void (^onRecenter)(void);
- (void)setNavigating:(BOOL)navigating;
- (void)setSpeed:(NSString *)speed altitude:(NSString *)altitude remaining:(NSString *)remaining eta:(NSString *)eta;
- (void)setManeuver:(NSString *)maneuver distance:(NSString *)distance next:(NSString *)next;
- (void)setBanner:(NSString *)text;
- (void)setVoiceOn:(BOOL)on;
- (void)setHeadingUp:(BOOL)headingUp;
- (void)showPreviewName:(NSString *)name distance:(NSString *)distance duration:(NSString *)duration offline:(BOOL)offline;
- (void)hidePreview;
- (void)setFollowPaused:(BOOL)paused;
- (void)refreshLocale;
- (void)applyTheme;
@end
