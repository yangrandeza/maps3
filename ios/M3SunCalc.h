// Maps3 — yangrandeza — MIT License
// Mirrors backend/app/geo.py is_daytime.

#import <Foundation/Foundation.h>

BOOL M3IsDaytime(double latitude, double longitude, NSDate *date);
NSString *M3EffectiveTheme(double latitude, double longitude, BOOL hasLocation);
