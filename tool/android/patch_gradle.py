"""Adjusts the generated android/app/build.gradle.kts for release.

- App ID com.castledangermusic.tempustuner (matches the iOS bundle ID)
- compile/target Android 16 (API 36), which Google Play requires for new apps
- minimum Android 6.0 (API 23), which the audio engine needs
- release signing from android/key.properties when it exists (CI writes it
  from repo secrets); otherwise falls back to the debug key so local builds work
"""
import pathlib, re, sys

p = pathlib.Path("android/app/build.gradle.kts")
if not p.exists():
    sys.exit("android/app/build.gradle.kts not found (run flutter create first)")
s = p.read_text()
if "keystorePropertiesFile" in s:
    print("build.gradle.kts already patched")
    sys.exit(0)

s = re.sub(r'applicationId\s*=\s*"[^"]+"', 'applicationId = "com.castledangermusic.tempustuner"', s)
s = re.sub(r'compileSdk\s*=\s*flutter\.compileSdkVersion', 'compileSdk = maxOf(flutter.compileSdkVersion, 36)', s)
s = re.sub(r'targetSdk\s*=\s*flutter\.targetSdkVersion', 'targetSdk = maxOf(flutter.targetSdkVersion, 36)', s)
s = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = maxOf(flutter.minSdkVersion, 23)', s)

s = "import java.io.FileInputStream\nimport java.util.Properties\n\n" + s
loader = '''val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {'''
assert "\nandroid {" in s, "android block not found"
s = s.replace("\nandroid {", "\n" + loader, 1)

signing = '''    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {'''
assert "    buildTypes {" in s, "buildTypes block not found"
s = s.replace("    buildTypes {", signing, 1)
s = re.sub(r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
           'signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")', s)
p.write_text(s)
print("patched build.gradle.kts")
