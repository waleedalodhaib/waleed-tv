#!/bin/bash
# Walks the TV app with the remote's keys and takes pictures of each screen.
# Steps come from ci/tour.txt:  k <KEY> [times] | s <name> | w <seconds>
set +e
mkdir -p shots
adb install -r app.apk
adb logcat -b all -c || true
adb shell am start -W -n com.waleed.waleed_tv/.MainActivity || true
sleep 40
n=0
while read -r cmd a b; do
  case "$cmd" in
    k) for i in $(seq 1 "${b:-1}"); do adb shell input keyevent "KEYCODE_$a" < /dev/null; sleep 0.8; done ;;
    s) n=$((n+1)); adb exec-out screencap -p < /dev/null > "shots/$(printf %02d $n)_$a.png" ;;
    w) sleep "$a" ;;
    t) adb shell input text "$a" < /dev/null ;;
  esac
done < ci/tour.txt
adb logcat -b all -d > logcat.txt || true
grep -E "E flutter|FATAL EXCEPTION|Fatal signal" logcat.txt | tail -40 || true
adb shell pidof com.waleed.waleed_tv && echo APP_RUNNING || echo APP_NOT_RUNNING
