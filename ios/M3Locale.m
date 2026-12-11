// Maps3 — yangrandeza — MIT License

#import "M3Locale.h"
#import <math.h>

NSString * const M3LanguageDidChangeNotification = @"M3LanguageDidChange";
static NSString *M3LanguageSetting = @"auto";
static NSMutableDictionary *M3Bundles;

static NSArray *M3AllowedLanguages(void) {
    return @[@"auto", @"pt-BR", @"en", @"es", @"fr", @"de", @"zh-Hans", @"ja"];
}

static NSBundle *M3BundleForCode(NSString *code) {
    if (!M3Bundles) M3Bundles = [NSMutableDictionary dictionary];
    NSBundle *cached = M3Bundles[code];
    if (cached) return cached;
    NSString *path = [[NSBundle mainBundle] pathForResource:code ofType:@"lproj"];
    NSBundle *bundle = path.length ? [NSBundle bundleWithPath:path] : nil;
    if (bundle) M3Bundles[code] = bundle;
    return bundle;
}

void M3BootstrapLocale(void) {
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        @"m3.language": @"auto",
        @"m3.theme": @"auto",
        @"m3.voiceEnabled": @NO,
        @"m3.headingUp": @YES
    }];
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:@"m3.language"];
    if ([M3AllowedLanguages() containsObject:saved]) M3LanguageSetting = [saved copy];
    else M3LanguageSetting = @"auto";
}

NSString *M3AppLanguage(void) {
    return M3LanguageSetting ?: @"auto";
}

void M3SetAppLanguage(NSString *setting) {
    if (![M3AllowedLanguages() containsObject:setting]) setting = @"auto";
    M3LanguageSetting = [setting copy];
    [[NSUserDefaults standardUserDefaults] setObject:M3LanguageSetting forKey:@"m3.language"];
    [[NSNotificationCenter defaultCenter] postNotificationName:M3LanguageDidChangeNotification object:nil];
}

NSString *M3ResolvedLanguage(void) {
    NSString *setting = M3AppLanguage();
    if (![setting isEqualToString:@"auto"]) return setting;
    NSString *preferred = [NSLocale preferredLanguages].firstObject ?: @"en";
    if ([preferred hasPrefix:@"pt"]) return @"pt-BR";
    if ([preferred hasPrefix:@"es"]) return @"es";
    if ([preferred hasPrefix:@"fr"]) return @"fr";
    if ([preferred hasPrefix:@"de"]) return @"de";
    if ([preferred hasPrefix:@"zh"]) return @"zh-Hans";
    if ([preferred hasPrefix:@"ja"]) return @"ja";
    return @"en";
}

NSString *M3SpeechLanguage(void) {
    NSString *code = M3ResolvedLanguage();
    if ([code isEqualToString:@"pt-BR"]) return @"pt-BR";
    if ([code isEqualToString:@"es"]) return @"es-ES";
    if ([code isEqualToString:@"fr"]) return @"fr-FR";
    if ([code isEqualToString:@"de"]) return @"de-DE";
    if ([code isEqualToString:@"zh-Hans"]) return @"zh-CN";
    if ([code isEqualToString:@"ja"]) return @"ja-JP";
    return @"en-US";
}

NSArray *M3SpeechFallbacks(void) {
    NSString *code = M3ResolvedLanguage();
    if ([code isEqualToString:@"pt-BR"]) return @[@"pt-BR", @"pt"];
    if ([code isEqualToString:@"es"]) return @[@"es-ES", @"es-MX", @"es"];
    if ([code isEqualToString:@"fr"]) return @[@"fr-FR", @"fr"];
    if ([code isEqualToString:@"de"]) return @[@"de-DE", @"de"];
    if ([code isEqualToString:@"zh-Hans"]) return @[@"zh-CN", @"zh-Hans", @"zh"];
    if ([code isEqualToString:@"ja"]) return @[@"ja-JP", @"ja"];
    return @[@"en-US", @"en-GB", @"en"];
}

NSString *M3Text(NSString *key) {
    if (!key.length) return @"";
    NSBundle *bundle = M3BundleForCode(M3ResolvedLanguage());
    NSString *value = [bundle localizedStringForKey:key value:nil table:nil];
    if (!value.length || [value isEqualToString:key]) {
        NSBundle *english = M3BundleForCode(@"en");
        value = [english localizedStringForKey:key value:key table:nil];
    }
    return value ?: key;
}

NSString *M3FormatDistance(double meters) {
    if (meters < 0) return M3Text(@"common.dash");
    if (meters < 950.0) return [NSString stringWithFormat:M3Text(@"dist.m"), meters];
    return [NSString stringWithFormat:M3Text(@"dist.km"), meters / 1000.0];
}

NSString *M3FormatDuration(NSTimeInterval seconds) {
    if (seconds < 30) return M3Text(@"eta.now");
    long minutes = (long)llround(seconds / 60.0);
    if (minutes < 1) minutes = 1;
    if (minutes < 60) return [NSString stringWithFormat:M3Text(@"eta.min"), minutes];
    return [NSString stringWithFormat:M3Text(@"eta.hourMin"), minutes / 60, minutes % 60];
}

NSString *M3FormatAltitude(double meters, BOOL valid) {
    if (!valid) return M3Text(@"common.dash");
    return [NSString stringWithFormat:M3Text(@"alt.m"), meters];
}

NSArray *M3LanguageChoices(void) {
    return @[
        @[@"auto", @"lang.auto"],
        @[@"pt-BR", @"lang.pt"],
        @[@"en", @"lang.en"],
        @[@"es", @"lang.es"],
        @[@"fr", @"lang.fr"],
        @[@"de", @"lang.de"],
        @[@"zh-Hans", @"lang.zh"],
        @[@"ja", @"lang.ja"]
    ];
}
