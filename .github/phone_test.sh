#!/usr/bin/env bash
# The chat outlives the app: `integration_test/phone_test.dart` on the Android that is connected. Each part installs yfme, and the
# app is deleted with all its data after it, as a person would.
set -euo pipefail
trap 'adb logcat -d | grep -iE "yfme|flutter|AndroidRuntime" | tail -80' ERR
app=io.github.qap1.yfme
adb shell rm -rf /sdcard/Documents/yfme '/sdcard/Documents/yfme\ 2' /sdcard/Documents/yfme-asks
flutter test integration_test/phone_test.dart -d emulator-5554 --dart-define=PART=1
adb uninstall "$app" > /dev/null 2>&1 || true
if adb shell pm list packages | grep -q "$app"; then echo "yfme is still installed"; exit 1; fi
adb shell ls -R /sdcard/Documents/yfme
# Part 2 makes this folder when it wants the right to all files. A person gives it on a page of Android's settings.
(until adb shell ls -d /sdcard/Documents/yfme-asks > /dev/null 2>&1; do sleep 1; done
  adb shell appops set --uid "$app" MANAGE_EXTERNAL_STORAGE allow) &
asks=$!
trap 'kill $asks 2> /dev/null || true' EXIT
flutter test integration_test/phone_test.dart -d emulator-5554 --dart-define=PART=2
