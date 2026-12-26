#!/usr/bin/env bash
# Installs an APK on the Android that is connected, starts it, and waits until the core has opened its log. `start.png` and
# `start.log` say what was there.
set -euo pipefail
app=io.github.qap1.yfme
keep() {
  adb exec-out screencap -p > start.png || true
  adb logcat -d > start.log || true
}
trap keep EXIT
adb root && adb wait-for-device
adb install "$1"
adb logcat -c
adb shell am start -W -n "$app/.MainActivity"
for _ in $(seq 60); do
  if adb shell ls "/data/data/$app/files/log.db" > /dev/null 2>&1; then
    sleep 10
    adb shell pidof "$app" > /dev/null || { echo "yfme stopped after its start"; exit 1; }
    echo "yfme runs, and its core has opened the log"
    exit 0
  fi
  sleep 2
done
echo "the core did not start"
adb logcat -d | grep -iE "yfme|flutter|AndroidRuntime|dlopen" | tail -40
exit 1
