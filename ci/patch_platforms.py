"""Patch the platform folders that `flutter create` generates in CI.

Android: internet permission, cleartext, Android TV launcher (leanback).
iOS: allow any HTTP(S) stream host, file sharing, background audio.
"""
import pathlib
import re

root = pathlib.Path(__file__).resolve().parent.parent

# ---------- Android ----------
manifest = root / "android/app/src/main/AndroidManifest.xml"
m = manifest.read_text()

features = (
    '    <uses-permission android:name="android.permission.INTERNET"/>\n'
    '    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>\n'
    '    <uses-permission android:name="android.permission.RECORD_AUDIO"/>\n'
    '    <uses-feature android:name="android.hardware.microphone" android:required="false"/>\n'
    '    <queries><intent><action android:name="android.speech.RecognitionService"/></intent>'
    '<intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent></queries>\n'
    '    <uses-feature android:name="android.software.leanback" android:required="false"/>\n'
    '    <uses-feature android:name="android.hardware.touchscreen" android:required="false"/>\n'
)
if "android.permission.INTERNET" not in m:
    m = re.sub(r"(<manifest[^>]*>\n)", r"\1" + features, m, count=1)

m = m.replace(
    'android:label="waleed_tv"',
    'android:label="Waleed TV"\n        android:banner="@mipmap/ic_launcher"\n'
    '        android:usesCleartextTraffic="true"',
)

if "LEANBACK_LAUNCHER" not in m:
    m = m.replace(
        '<category android:name="android.intent.category.LAUNCHER"/>',
        '<category android:name="android.intent.category.LAUNCHER"/>\n'
        '                <category android:name="android.intent.category.LEANBACK_LAUNCHER"/>',
    )
manifest.write_text(m)
print("AndroidManifest patched")

# ---------- iOS ----------
plist = root / "ios/Runner/Info.plist"
p = plist.read_text()
extra = """	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsArbitraryLoads</key>
		<true/>
	</dict>
	<key>UIBackgroundModes</key>
	<array>
		<string>audio</string>
	</array>
	<key>UIFileSharingEnabled</key>
	<true/>
	<key>NSLocalNetworkUsageDescription</key>
	<string>لربط التطبيق مع تلفزيونك تلقائيًا على نفس الشبكة</string>
	<key>NSMicrophoneUsageDescription</key>
	<string>للبحث بالصوت</string>
	<key>NSSpeechRecognitionUsageDescription</key>
	<string>لتحويل كلامك إلى نص في البحث</string>
"""
if "NSAppTransportSecurity" not in p:
    idx = p.rfind("</dict>")
    p = p[:idx] + extra + p[idx:]
p = re.sub(
    r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)", r"\1Waleed TV\2", p
)
plist.write_text(p)
print("Info.plist patched")

# media_kit needs iOS 13+
podfile = root / "ios/Podfile"
if podfile.exists():
    pf = podfile.read_text()
    pf = re.sub(r"^#?\s*platform :ios, '[^']*'", "platform :ios, '15.0'", pf, flags=re.M)
    podfile.write_text(pf)
    print("Podfile patched")

# Core library desugaring (needed by the in-app updater plugin)
kts = root / "android/app/build.gradle.kts"
groovy = root / "android/app/build.gradle"
if kts.exists():
    g = kts.read_text()
    if "isCoreLibraryDesugaringEnabled" not in g:
        g = g.replace("compileOptions {", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", 1)
        g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    kts.write_text(g)
    print("build.gradle.kts patched")
elif groovy.exists():
    g = groovy.read_text()
    if "coreLibraryDesugaringEnabled" not in g:
        g = g.replace("compileOptions {", "compileOptions {\n        coreLibraryDesugaringEnabled true", 1)
        g += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
    groovy.write_text(g)
    print("build.gradle patched")

# In-app updater (ota_update): file provider + install result receiver
m = manifest.read_text()
if "OtaUpdateFileProvider" not in m:
    block = (
        '        <provider\n'
        '            android:name="sk.fourq.otaupdate.OtaUpdateFileProvider"\n'
        '            android:authorities="${applicationId}.ota_update_provider"\n'
        '            android:exported="false"\n'
        '            android:grantUriPermissions="true">\n'
        '            <meta-data\n'
        '                android:name="android.support.FILE_PROVIDER_PATHS"\n'
        '                android:resource="@xml/filepaths" />\n'
        '        </provider>\n'
        '        <receiver\n'
        '            android:name="sk.fourq.otaupdate.InstallResultReceiver"\n'
        '            android:exported="false">\n'
        '            <intent-filter>\n'
        '                <action android:name="${applicationId}.ACTION_INSTALL_COMPLETE" />\n'
        '            </intent-filter>\n'
        '        </receiver>\n'
    )
    m = m.replace("    </application>", block + "    </application>", 1)
    manifest.write_text(m)
xml_dir = root / "android/app/src/main/res/xml"
xml_dir.mkdir(parents=True, exist_ok=True)
(xml_dir / "filepaths.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<paths xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <files-path name="internal_apk_storage" path="ota_update/"/>\n'
    '</paths>\n'
)
print("updater provider added")

# ---------- App icon + Android TV banner ----------
import json, shutil
icons = root / "ci/icons"
res = root / "android/app/src/main/res"
for folder, px in {"mipmap-mdpi": 48, "mipmap-hdpi": 72, "mipmap-xhdpi": 96,
                   "mipmap-xxhdpi": 144, "mipmap-xxxhdpi": 192}.items():
    (res / folder).mkdir(parents=True, exist_ok=True)
    shutil.copy(icons / f"icon_{px}.png", res / folder / "ic_launcher.png")
(res / "drawable-xhdpi").mkdir(parents=True, exist_ok=True)
shutil.copy(icons / "banner_640.png", res / "drawable-xhdpi" / "banner.png")
m = manifest.read_text().replace('android:banner="@mipmap/ic_launcher"', 'android:banner="@drawable/banner"')
manifest.write_text(m)

appicon = root / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
contents = appicon / "Contents.json"
if contents.exists():
    data = json.loads(contents.read_text())
    for img in data.get("images", []):
        name = img.get("filename")
        if not name:
            continue
        size = float(img["size"].split("x")[0])
        scale = int(img.get("scale", "1x").replace("x", ""))
        px = int(round(size * scale))
        src = icons / f"icon_{px}.png"
        if not src.exists():
            src = icons / "icon_1024.png"
        shutil.copy(src, appicon / name)
print("icons installed")

# Faster rendering on low-power TV GPUs: use the Skia renderer where Flutter still allows it.
m = manifest.read_text()
if "EnableImpeller" not in m:
    m = m.replace("    </application>",
        '        <meta-data android:name="io.flutter.embedding.android.EnableImpeller" android:value="false" />\n    </application>', 1)
    manifest.write_text(m)
print("renderer flag set")

# ---------- Android: keep classes the code shrinker must not strip ----------
# WorkManager (pulled in by the downloads library) builds its Room database by
# reflection; without these rules the app crashes on launch.
rules = root / "android/app/proguard-rules.pro"
keep = """
-keep class androidx.work.** { *; }
-keep class androidx.room.** { *; }
-keep class * extends androidx.room.RoomDatabase { *; }
-keep class * extends androidx.work.ListenableWorker { *; }
-keep class com.bbflight.background_downloader.** { *; }
"""
old = rules.read_text() if rules.exists() else ""
if "androidx.work" not in old:
    rules.write_text(old + keep)
for g in [root / "android/app/build.gradle.kts", root / "android/app/build.gradle"]:
    if not g.exists():
        continue
    t = g.read_text()
    if "proguard-rules.pro" not in t:
        if g.suffix == ".kts":
            t = t.replace(
                'buildTypes {\n        release {',
                'buildTypes {\n        release {\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                1,
            )
        else:
            t = t.replace(
                "buildTypes {\n        release {",
                "buildTypes {\n        release {\n            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'",
                1,
            )
        g.write_text(t)
print("proguard keep rules added")


# ---------- App typeface (bundled, so text looks the same on every device) ----------
# IBM Plex Sans Arabic (open licence, OFL). If it can't be fetched the build
# still works and the app uses the device's own font.
import urllib.request

def _fetch_fonts():
    sets = [
        ("ibmplexsansarabic", "IBMPlexSansArabic", [("Regular", 400), ("Medium", 500), ("SemiBold", 600), ("Bold", 700)]),
        ("tajawal", "Tajawal", [("Regular", 400), ("Medium", 500), ("Bold", 700)]),
    ]
    out = root / "assets/fonts"
    out.mkdir(parents=True, exist_ok=True)
    for folder, name, weights in sets:
        files = []
        try:
            for w, n in weights:
                url = f"https://github.com/google/fonts/raw/main/ofl/{folder}/{name}-{w}.ttf"
                data = urllib.request.urlopen(url, timeout=60).read()
                if len(data) < 30000 or data[:4] not in (b"\x00\x01\x00\x00", b"OTTO", b"true"):
                    raise ValueError(f"bad font file {url}")
                f = out / f"{name}-{w}.ttf"
                f.write_bytes(data)
                files.append((f"assets/fonts/{name}-{w}.ttf", n))
        except Exception as e:  # noqa: BLE001
            print(f"font {name}: {e}")
            continue
        return name, files
    return None, []

name, files = _fetch_fonts()
if files:
    pub = root / "pubspec.yaml"
    y = pub.read_text()
    if "family: App" not in y:
        block = "  fonts:\n    - family: App\n      fonts:\n" + "".join(
            f"        - asset: {a}\n          weight: {w}\n" for a, w in files
        )
        y = y.replace("  uses-material-design: true\n", "  uses-material-design: true\n" + block, 1)
        pub.write_text(y)
    print(f"FONT_BUNDLED {name} ({len(files)} weights)")
else:
    print("FONT_NOT_BUNDLED")
