#!/bin/bash
# the Android emulator self-test (see android-emu.yml)
set -x
mkdir -p emu-out
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
adb logcat -c
adb logcat > emu-out/logcat.txt 2>&1 &
adb shell am start -n com.ponpaul.orbit/.MainActivity --ez orbit_selftest true
shot() { adb exec-out screencap -p > "emu-out/$1.png"; }
sleep 25; shot 01-start
sleep 10; shot 02-notebook
sleep 8; shot 03-written
sleep 8; shot 04-erased
sleep 14; shot 05-after-test
# a real S Pen line through Android's input (not the self-test's made-up touches)
size=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1); W=${size%x*}; H=${size#*x}
adb shell input stylus swipe $((W/4)) $((H*3/4)) $((W*3/4)) $((H*3/4)) 600
sleep 3; shot 06-input-stylus
sleep 2
grep -h "ORBITTEST" emu-out/logcat.txt | sed 's/.*ORBITTEST/ORBITTEST/' | tee emu-out/orbittest.txt
grep -c "android editor open" emu-out/orbittest.txt || true
kill %1 || true
exit 0
