"""Localization parity and the iOS 9 Theos recipe. Author: yangrandeza. MIT License."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
IOS = ROOT / "ios"
LANGS = ["en", "pt-BR", "es", "fr", "de", "zh-Hans", "ja"]
LINE = re.compile(r'^"([^"]+)" = "(.*)";$')
SPEC = re.compile(r"%(?:\d+\$)?[-+0-9.]*[a-zA-Z@]")


def parse_strings(path: Path) -> dict:
    found = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        match = LINE.match(line)
        if match:
            found[match.group(1)] = match.group(2)
    return found


def test_license_and_credits():
    license_text = (ROOT / "LICENSE").read_text(encoding="utf-8")
    assert "MIT License" in license_text
    assert "Copyright (c) 2026 yangrandeza" in license_text
    credits = (ROOT / "THIRD_PARTY_LICENSES.md").read_text(encoding="utf-8")
    for name in ("OpenStreetMap", "ODbL", "OpenTopoMap", "CC-BY-SA", "Nominatim", "Overpass", "OSRM", "BSD-2-Clause", "Lucide", "ISC", "FastAPI", "Pillow", "SQLite"):
        assert name in credits
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    assert "assets/icon.png" in readme
    assert "1.2.2" in readme
    assert (ROOT / "assets" / "icon.png").is_file()


def test_locale_tables_match():
    english = parse_strings(IOS / "Resources" / "en.lproj" / "Localizable.strings")
    assert english
    english_specs = {key: SPEC.findall(value) for key, value in english.items()}
    for code in LANGS:
        table = parse_strings(IOS / "Resources" / f"{code}.lproj" / "Localizable.strings")
        assert set(table) == set(english)
        for key, specs in english_specs.items():
            assert SPEC.findall(table[key]) == specs
        plist = parse_strings(IOS / "Resources" / f"{code}.lproj" / "InfoPlist.strings")
        assert set(plist) == {
            "NSLocationWhenInUseUsageDescription",
            "NSLocationAlwaysUsageDescription",
        }


def test_source_keys_exist():
    english = parse_strings(IOS / "Resources" / "en.lproj" / "Localizable.strings")
    prefixes = (
        "app.",
        "sidebar.",
        "hud.",
        "theme.",
        "settings.",
        "lang.",
        "search.",
        "fav.",
        "packs.",
        "cat.",
        "route.",
        "common.",
        "dist.",
        "alt.",
        "eta.",
        "voice.",
        "about.",
        "map.",
    )
    used = set()
    for path in IOS.glob("*.m"):
        text = path.read_text(encoding="utf-8")
        for key in re.findall(r'@"([a-z]+\.[A-Za-z][A-Za-z0-9]*)"', text):
            if key.startswith(prefixes):
                used.add(key)
    missing = sorted(used - set(english))
    assert missing == []


def test_theos_recipe_and_identity():
    makefile = (IOS / "Makefile").read_text(encoding="utf-8")
    assert "ARCHS = armv7" in makefile
    assert "TARGET = iphone:clang:9.3:9.0" in makefile
    assert "APPLICATION_NAME = Maps3" in makefile
    assert "Maps3_FRAMEWORKS = UIKit Foundation CFNetwork CoreGraphics CoreLocation MapKit AVFoundation QuartzCore SystemConfiguration" in makefile
    assert "Maps3_LIBRARIES = sqlite3" in makefile
    assert "Maps3_CFLAGS = -fobjc-arc -fno-modules -Wno-deprecated-declarations -miphoneos-version-min=9.0" in makefile
    assert "Maps3_CODESIGN_FLAGS = -S" in makefile
    assert "\nMODULESFLAGS =\n" in makefile or makefile.rstrip().endswith("MODULESFLAGS =")
    listed = set()
    for line in makefile.splitlines():
        token = line.strip().rstrip("\\").strip().split()[-1] if line.strip() else ""
        if token.endswith(".m") and not token.endswith(".mm"):
            listed.add(token)
    assert "M3OfflineRouter.mm" in makefile
    assert "M3RouterCore.cpp" in makefile
    assert "-std=c++11" in makefile
    on_disk = {path.name for path in IOS.glob("*.m")}
    assert listed == on_disk
    control = (IOS / "control").read_text(encoding="utf-8")
    assert "Package: com.yangrandeza.maps3" in control
    assert "Author: yangrandeza" in control
    assert "Maintainer: yangrandeza" in control
    assert "Section: Navigation" in control
    plist = (IOS / "Resources" / "Info.plist").read_text(encoding="utf-8")
    assert "com.yangrandeza.maps3" in plist
    assert "NSAllowsArbitraryLoads" in plist
    assert "<string>location</string>" in plist
    assert "<string>audio</string>" in plist
    assert "UIRequiresFullScreen" in plist
    assert "NSLocationWhenInUseUsageDescription" in plist
    assert "NSLocationAlwaysUsageDescription" in plist
