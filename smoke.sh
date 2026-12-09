#!/usr/bin/env bash
set -u
APK=proj/app/build/outputs/apk/debug/app-debug.apk
MISS=""

check() { if grep -q "$2" "$1" 2>/dev/null; then echo "OK $3"; else echo "MISSING $3"; MISS=1; fi; }
shot() { adb shell screencap -p /sdcard/"$1".png && adb pull /sdcard/"$1".png "$1".png >/dev/null; }
dump() { adb shell uiautomator dump /sdcard/"$1".xml >/dev/null 2>&1; adb pull /sdcard/"$1".xml "$1".xml >/dev/null 2>&1 || true; }

dismiss_dialogs() {
  for i in 1 2 3 4; do
    dump dlg
    if grep -q "isn't responding" dlg.xml 2>/dev/null; then
      coords=$(python3 - <<'PY'
import re, io
s = io.open('dlg.xml', encoding='utf-8').read()
m = None
for node in re.findall(r'<node[^>]*>', s):
    if 'text="Wait"' in node:
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node)
        if b:
            x = (int(b.group(1)) + int(b.group(3))) // 2
            y = (int(b.group(2)) + int(b.group(4))) // 2
            m = "%d %d" % (x, y)
            break
print(m or "")
PY
)
      if [ -n "$coords" ]; then
        echo "tapping Wait at $coords"
        adb shell input tap $coords
      else
        adb shell input keyevent 4
      fi
      sleep 2
    else
      return
    fi
  done
}

foreground_ok() {
  adb shell dumpsys activity activities | grep -q "com.ahmed.asdl/.MainActivity" && return 0 || return 1
}

adb install -r "$APK"
adb shell pm grant com.ahmed.asdl android.permission.POST_NOTIFICATIONS || true
adb shell wm size
sleep 4
adb logcat -c
adb shell am start -W -n com.ahmed.asdl/.MainActivity
sleep 10
dismiss_dialogs
if ! foreground_ok; then
  adb shell am start -W -n com.ahmed.asdl/.MainActivity
  sleep 5
  dismiss_dialogs
fi
adb shell dumpsys activity activities | grep -E "mResumedActivity|topResumedActivity" > focus.txt || true

shot smoke-1-home
dump u1
check u1.xml "الصق رابط الفيديو هنا" home

adb shell input tap 405 2240
sleep 5
dismiss_dialogs
shot smoke-2-downloads
dump u2
check u2.xml "عرض المواقع" downloads

adb shell input tap 675 2240
sleep 5
dismiss_dialogs
shot smoke-3-tools
dump u3
check u3.xml "حفظ حالات واتساب" tools

adb shell input tap 945 2240
sleep 5
dismiss_dialogs
shot smoke-4-settings
dump u4
check u4.xml "مكان التخزين" settings

adb shell dumpsys activity activities | grep -E "mResumedActivity|topResumedActivity" >> focus.txt || true
adb logcat -d > logcat.txt

if grep -i "FATAL EXCEPTION" logcat.txt; then echo "CRASH FOUND"; MISS=1; fi
if [ -n "$MISS" ]; then echo "SMOKE FAILED"; exit 1; fi
echo "SMOKE PASSED"
