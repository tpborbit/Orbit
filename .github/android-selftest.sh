#!/bin/bash
# the Android emulator self-test (see android-emu.yml)
set -x
mkdir -p emu-out
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
adb shell pm grant com.ponpaul.orbit android.permission.RECORD_AUDIO || true
# (the self-test looks for its own reminder in the notification shade)
adb shell pm grant com.ponpaul.orbit android.permission.POST_NOTIFICATIONS || true
# the emulator's own "isn't responding" boxes (its launcher) would cover the pictures
adb shell settings put global hide_error_dialogs 1 || true
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS || true
adb logcat -c
adb logcat > emu-out/logcat.txt 2>&1 &
adb shell am start -n com.ponpaul.orbit/.MainActivity --ez orbit_selftest true
shot() { d=$(adb shell dumpsys SurfaceFlinger --display-id 2>/dev/null | grep -o "Display [0-9]*" | head -1 | grep -o "[0-9]*"); if [ -n "$d" ]; then adb exec-out screencap -p -d "$d" > "emu-out/$1.png"; else adb exec-out screencap -p > "emu-out/$1.png"; fi; }
# a named screenshot whenever the app logs "ORBITTEST snap <name>" (from the start: the editor's own tour, then the pages')
mkdir -p emu-out/tour
watch() { n=0; while true; do
  grep -oE "ORBITTEST:? snap [A-Za-z0-9_-]+" emu-out/logcat.txt 2>/dev/null | awk "{print \$NF}" > /tmp/snaps.txt || true
  while [ "$n" -lt "$(wc -l < /tmp/snaps.txt)" ]; do n=$((n+1)); nm=$(sed -n "${n}p" /tmp/snaps.txt); shot "tour/$(printf %03d $n)-$nm"; done
  sleep 0.3; done; }
set +x; watch & WATCH=$!; set -x
sleep 25; shot 01-start
sleep 10; shot 02-notebook
sleep 8; shot 03-written
sleep 8; shot 04-erased
# after the self-test's own touches (a real line during them would mix with its made-up touches)
for i in $(seq 1 540); do grep -q "android editor checks done" emu-out/logcat.txt && break; sleep 1; done
shot 05-after-test
# a real S Pen line through Android's input (not the self-test's made-up touches)
size=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1); W=${size%x*}; H=${size#*x}
adb shell input stylus swipe $((W/4)) $((H*3/4)) $((W*3/4)) $((H*3/4)) 600
sleep 3; shot 06-input-stylus
sleep 8; shot 07-library
sleep 10; shot 08-notebooks
for i in $(seq 1 200); do grep -q "ORBITTEST tour done" emu-out/logcat.txt && break; sleep 1; done
sleep 4; kill $WATCH || true
grep -h "ORBITTEST" emu-out/logcat.txt | sed 's/.*ORBITTEST/ORBITTEST/' | tee emu-out/orbittest.txt
# no editor at all is a failure too, not just fewer lines
for want in "android editor open" "android editor checks done" "tour done"; do grep -q "$want" emu-out/orbittest.txt || echo "ORBITTEST FAIL never said: $want" | tee -a emu-out/orbittest.txt; done
kill %1 || true
exit 0
