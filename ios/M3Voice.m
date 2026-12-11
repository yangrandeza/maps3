// Maps3 — yangrandeza — MIT License

#import "M3Voice.h"
#import "M3Locale.h"
#import <AVFoundation/AVFoundation.h>

@interface M3Voice ()
@property (strong, nonatomic) AVSpeechSynthesizer *synth;
@end

@implementation M3Voice

+ (instancetype)sharedVoice {
    static M3Voice *voice;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ voice = [[M3Voice alloc] init]; });
    return voice;
}

- (instancetype)init {
    self = [super init];
    if (self) self.synth = [[AVSpeechSynthesizer alloc] init];
    return self;
}

- (BOOL)enabled {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"m3.voiceEnabled"];
}

- (AVSpeechSynthesisVoice *)voice {
    for (NSString *code in M3SpeechFallbacks()) {
        AVSpeechSynthesisVoice *voice = [AVSpeechSynthesisVoice voiceWithLanguage:code];
        if (voice) return voice;
    }
    return nil;
}

- (void)speak:(NSString *)text {
    if (![self enabled] || !text.length) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self speak:text]; });
        return;
    }
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback withOptions:AVAudioSessionCategoryOptionDuckOthers error:nil];
    [session setActive:YES error:nil];
    if (self.synth.speaking) [self.synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    AVSpeechUtterance *utterance = [[AVSpeechUtterance alloc] initWithString:text];
    AVSpeechSynthesisVoice *voice = [self voice];
    if (voice) utterance.voice = voice;
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate;
    [self.synth speakUtterance:utterance];
}

- (void)stop {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self stop]; });
        return;
    }
    if (self.synth.speaking) [self.synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
}

@end
