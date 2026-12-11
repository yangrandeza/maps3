// Maps3 — yangrandeza — MIT License

#import "M3SunCalc.h"
#import <math.h>

static double M3PosMod(double value, double divisor) {
    double result = fmod(value, divisor);
    if (result < 0) result += divisor;
    return result;
}

// Returns 1 for daytime, 0 for night, -1 when the caller should compare clock hours.
static int M3SunState(double lat, double lon, int yearDay, BOOL rising, double *hoursOut) {
    double lngHour = lon / 15.0;
    double t = yearDay + (((rising ? 6.0 : 18.0) - lngHour) / 24.0);
    double mean = (0.9856 * t) - 3.289;
    double ecliptic = M3PosMod(mean + (1.916 * sin(mean * M_PI / 180.0)) + (0.020 * sin(2.0 * mean * M_PI / 180.0)) + 282.634, 360.0);
    double safe = ecliptic;
    double edge = fmod(safe, 90.0);
    if (edge < 0.01 || edge > 89.99) safe = M3PosMod(safe + 0.05, 360.0);
    double rightAsc = atan(0.91764 * tan(safe * M_PI / 180.0)) * 180.0 / M_PI;
    double lQuad = floor(safe / 90.0) * 90.0;
    double raQuad = floor(rightAsc / 90.0) * 90.0;
    rightAsc = M3PosMod(rightAsc + (lQuad - raQuad), 360.0) / 15.0;
    double sinDec = 0.39782 * sin(ecliptic * M_PI / 180.0);
    if (sinDec > 1) sinDec = 1;
    if (sinDec < -1) sinDec = -1;
    double cosDec = cos(asin(sinDec));
    double latRad = lat * M_PI / 180.0;
    double cosLat = cos(latRad);
    if (fabs(cosLat) < 1e-6) cosLat = cosLat >= 0 ? 1e-6 : -1e-6;
    double cosH = (cos(90.833 * M_PI / 180.0) - (sinDec * sin(latRad))) / (cosDec * cosLat);
    if (cosH > 1) return 0;
    if (cosH < -1) return 1;
    double acosH = acos(cosH) * 180.0 / M_PI;
    double hourAngle = rising ? (360.0 - acosH) : acosH;
    hourAngle /= 15.0;
    double local = hourAngle + rightAsc - (0.06571 * t) - 6.622;
    if (hoursOut) *hoursOut = M3PosMod(local - lngHour, 24.0);
    return -1;
}

BOOL M3IsDaytime(double latitude, double longitude, NSDate *date) {
    if (!date) date = [NSDate date];
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    NSInteger yearDay = [calendar ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:date];
    double rise = 0;
    double sunset = 0;
    int riseState = M3SunState(latitude, longitude, (int)yearDay, YES, &rise);
    int setState = M3SunState(latitude, longitude, (int)yearDay, NO, &sunset);
    if (riseState == 1 || setState == 1) return YES;
    if (riseState == 0 || setState == 0) return NO;
    NSDateComponents *parts = [calendar components:NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond fromDate:date];
    double hour = parts.hour + parts.minute / 60.0 + parts.second / 3600.0;
    if (rise <= sunset) return rise <= hour && hour <= sunset;
    return hour >= rise || hour <= sunset;
}

NSString *M3EffectiveTheme(double latitude, double longitude, BOOL hasLocation) {
    NSString *mode = [[NSUserDefaults standardUserDefaults] stringForKey:@"m3.theme"] ?: @"auto";
    if ([mode isEqualToString:@"light"] || [mode isEqualToString:@"dark"]) return mode;
    if (!hasLocation) {
        NSInteger hour = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:[NSDate date]];
        return (hour >= 7 && hour < 19) ? @"light" : @"dark";
    }
    return M3IsDaytime(latitude, longitude, [NSDate date]) ? @"light" : @"dark";
}
