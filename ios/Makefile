ARCHS = armv7
TARGET = iphone:clang:9.3:9.0

INSTALL_TARGET_PROCESSES = Maps3

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Maps3

Maps3_FILES = main.m \
	M3AppDelegate.m \
	M3Locale.m \
	M3Theme.m \
	M3Geo.m \
	M3SunCalc.m \
	M3APIClient.m \
	M3Database.m \
	M3TileStore.m \
	M3TileOverlay.m \
	M3Route.m \
	M3RouterCore.cpp \
	M3OfflineRouter.mm \
	M3Voice.m \
	M3SideButton.m \
	M3NavigationHUD.m \
	M3MapViewController.m \
	M3SearchViewController.m \
	M3FavoritesViewController.m \
	M3PacksViewController.m \
	M3SettingsViewController.m \
	M3AboutViewController.m \
	M3LanguageViewController.m
Maps3_FRAMEWORKS = UIKit Foundation CFNetwork CoreGraphics CoreLocation MapKit AVFoundation QuartzCore SystemConfiguration
Maps3_LIBRARIES = sqlite3
Maps3_CFLAGS = -fobjc-arc -fno-modules -Wno-deprecated-declarations -miphoneos-version-min=9.0
Maps3_CCFLAGS = -std=c++11 -stdlib=libc++
Maps3_CXXFLAGS = -std=c++11 -stdlib=libc++
Maps3_LDFLAGS = -stdlib=libc++ -lc++ -lc++abi
Maps3_CODESIGN_FLAGS = -S

include $(THEOS_MAKE_PATH)/application.mk

# The iOS 9.3 SDK injects -fmodules after CFLAGS. Those module maps break Linux clang.
MODULESFLAGS =
