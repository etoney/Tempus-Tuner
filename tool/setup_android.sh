#!/usr/bin/env bash
# Android settings on top of `flutter create` (run by setup_platforms.sh and CI).
set -euo pipefail
cd "$(dirname "$0")/.."
# App icons (adaptive foreground/background + legacy sizes).
cp -R tool/android/res/. android/app/src/main/res/
# App name under the icon.
perl -pi -e 's/android:label="cd_tuner_app"/android:label="Tempus Tuner"/' android/app/src/main/AndroidManifest.xml
# App ID, Android 16 target, minimum Android 6.0, release signing.
python3 tool/android/patch_gradle.py
