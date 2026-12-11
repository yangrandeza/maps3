// Maps3 — yangrandeza — MIT License

#import <Foundation/Foundation.h>

@interface M3Voice : NSObject
+ (instancetype)sharedVoice;
- (void)speak:(NSString *)text;
- (void)stop;
@end
