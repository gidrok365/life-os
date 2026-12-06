#!/usr/bin/env bash
set -uo pipefail
PKG=com.lifeos.personal
mkdir -p results
FAILED=0
adb install LIFE-OS.apk 2>&1 | tee results/install.txt
grep -q Success results/install.txt || FAILED=1
adb shell cmd connectivity airplane-mode enable || true
adb logcat -c
adb shell am start -W -n $PKG/.ui.MainActivity | tee results/launch.txt
sleep 8
if adb shell pidof $PKG > /dev/null; then echo "PASS: signed release launches offline" | tee -a results/summary.txt
else echo "FAIL: signed release not running" | tee -a results/summary.txt; FAILED=1; fi
adb exec-out screencap -p > results/release-first-launch.png || true
# Обновление поверх тем же ключом
adb install -r LIFE-OS.apk 2>&1 | tee results/update.txt
grep -q Success results/update.txt && echo "PASS: in-place update accepted" | tee -a results/summary.txt || { echo "FAIL: update rejected" | tee -a results/summary.txt; FAILED=1; }
adb logcat -d -b crash > results/crash-log.txt || true
cat results/summary.txt
exit $FAILED
