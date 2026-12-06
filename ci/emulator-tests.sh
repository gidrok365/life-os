#!/usr/bin/env bash
# Проверки на эмуляторе: офлайн-работа, UI, сохранение данных, обновление без потери истории.
set -uo pipefail

APK=apks/app-debug.apk
TEST_APK=apks/app-debug-androidTest.apk
PKG=com.lifeos.personal
RUNNER=$PKG.test/androidx.test.runner.AndroidJUnitRunner
mkdir -p results
FAILED=0

run_test() {
  local name="$1" cls="$2"
  echo "=== $name ($cls) ==="
  adb shell am instrument -w -r -e class "$cls" "$RUNNER" > "results/$name.txt" 2>&1
  adb logcat -d -t 400 > "results/$name-logcat.txt" 2>&1 || true
  if grep -q "OK (" "results/$name.txt" && ! grep -qE "FAILURES!!!|Process crashed|INSTRUMENTATION_FAILED" "results/$name.txt"; then
    echo "PASS: $name" | tee -a results/summary.txt
  else
    echo "FAIL: $name" | tee -a results/summary.txt
    head -c 12000 "results/$name.txt"; grep -E "AndroidRuntime|FATAL|lifeos" "results/$name-logcat.txt" | head -40 || true
    FAILED=1
  fi
}

adb install -r "$APK"
adb install -r "$TEST_APK"
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS || true

# 1) Полностью без сети
adb shell cmd connectivity airplane-mode enable || adb shell settings put global airplane_mode_on 1
adb shell svc wifi disable || true
adb shell svc data disable || true
sleep 3
echo "network: $(adb shell dumpsys connectivity | grep -c 'state: CONNECTED') connected interfaces" | tee results/network.txt

run_test 01_seed_offline "$PKG.PersistenceTest#seedData"
run_test 02_ui_smoke_offline "$PKG.UiSmokeTest"

# 2) Обновление приложения поверх установленного (данные должны сохраниться)
adb install -r "$APK"
run_test 03_verify_after_update "$PKG.PersistenceTest#verifyDataAfterUpdate"

# 3) Обычный запуск приложения, отсутствие падений
adb logcat -c
adb shell am start -W -n $PKG/.ui.MainActivity | tee results/04_launch.txt
sleep 6
if adb shell pidof $PKG > /dev/null; then echo "PASS: 04_app_alive_after_launch" | tee -a results/summary.txt
else echo "FAIL: 04_app_alive_after_launch" | tee -a results/summary.txt; FAILED=1; fi
adb logcat -d -b crash > results/crash-log.txt || true
if [ -s results/crash-log.txt ]; then echo "crash buffer not empty"; cat results/crash-log.txt | head -60; fi

# Скриншоты, сделанные UI-тестом
adb pull /sdcard/Android/data/$PKG/files/screens results/screens || true

cat results/summary.txt
exit $FAILED
