// Maps3 — yangrandeza — MIT License

#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString * const M3LanguageDidChangeNotification;

void M3BootstrapLocale(void);
void M3SetAppLanguage(NSString *setting);
NSString *M3AppLanguage(void);
NSString *M3ResolvedLanguage(void);
NSString *M3SpeechLanguage(void);
NSArray *M3SpeechFallbacks(void);
NSString *M3Text(NSString *key);
NSString *M3FormatDistance(double meters);
NSString *M3FormatDuration(NSTimeInterval seconds);
NSString *M3FormatAltitude(double meters, BOOL valid);
NSArray *M3LanguageChoices(void);
