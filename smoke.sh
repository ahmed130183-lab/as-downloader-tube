#!/usr/bin/env bash
set -u
APK=proj/app/build/outputs/apk/debug/app-debug.apk
MISS=""

check() { if grep -q "$2" "$1" 2>/dev/null; then echo "OK $3"; else echo "MISSING $3"; MISS=1; fi; }
shot() { adb shell screencap -p /sdcard/"$1".png && adb pull /sdcard/"$1".png "$1".png >/dev/null; }
dump() { adb shell uiautomator dump /sdcard/"$1".xml >/dev/null 2>&1; adb pull /sdcard/"$1".xml "$1".xml >/dev/null 2>&1 || true; }

tap_text() {   # tap the button with this text inside the last dump, print "x y"
  python3 - "$1" <<'PY'
import re, io, sys
want = sys.argv[1]
try:
    s = io.open('dlg.xml', encoding='utf-8').read()
except Exception:
    print(""); raise SystemExit
for node in re.findall(r'<node[^>]*>', s):
    if 'text="%s"' % want in node:
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node)
        if b:
            print("%d %d" % ((int(b.group(1)) + int(b.group(3))) // 2, (int(b.group(2)) + int(b.group(4))) // 2))
            raise SystemExit
print("")
PY
}

dismiss_dialogs() {
  for i in 1 2 3 4 5; do
    dump dlg
    if ! grep -q "isn't responding\|has stopped\|keeps stopping" dlg.xml 2>/dev/null; then return 0; fi
    coords=$(tap_text "Wait")
    if [ -n "$coords" ]; then
      echo "tapping Wait at $coords"
      adb shell input tap $coords
    else
      coords=$(tap_text "Close app")
      if [ -n "$coords" ]; then
        echo "tapping Close app at $coords"
        adb shell input tap $coords
      else
        adb shell input keyevent 4
      fi
    fi
    sleep 3
  done
  # still there: kill the launcher so its dialog cannot come back over the app
  adb shell am force-stop com.google.android.apps.nexuslauncher >/dev/null 2>&1 || true
  adb shell am start -n com.ahmed.asdl/.MainActivity >/dev/null 2>&1 || true
  sleep 3
}

foreground_ok() {
  adb shell dumpsys activity activities | grep -q "com.ahmed.asdl/.MainActivity" && return 0 || return 1
}

visit() {   # $1 tab x, $2 marker, $3 label, $4 shot, $5 dump
  adb shell input tap "$1" 2240
  sleep 5
  dismiss_dialogs
  shot "$4"
  dump "$5"
  if ! grep -q "$2" "$5".xml 2>/dev/null; then
    dismiss_dialogs
    dump "$5"
  fi
  check "$5".xml "$2" "$3"
}

adb install -r "$APK"
adb shell pm grant com.ahmed.asdl android.permission.POST_NOTIFICATIONS || true
adb shell settings put global hide_error_dialogs 1 || true
adb shell settings put secure anr_show_background 0 || true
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
if ! grep -q "الصق رابط الفيديو هنا" u1.xml 2>/dev/null; then dismiss_dialogs; dump u1; fi
check u1.xml "الصق رابط الفيديو هنا" home

visit 405 "عرض المواقع" downloads smoke-2-downloads u2
visit 675 "حفظ حالات واتساب" tools smoke-3-tools u3
visit 945 "مكان التخزين" settings smoke-4-settings u4

# ---------- bubble switch ----------
tap_bubble_row() {
  dump dlg
  coords=$(python3 - <<'PYX'
import re, io
s = io.open('dlg.xml', encoding='utf-8').read()
out = ""
for node in re.findall(r'<node[^>]*>', s):
    if 'text="فقاعة التحميل"' in node:
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node)
        if b:
            out = "150 %d" % ((int(b.group(2)) + int(b.group(4))) // 2)
            break
print(out)
PYX
)
  if [ -n "$coords" ]; then adb shell input tap $coords; fi
}

# first press with no permission: opens the phone's accessibility screen once
tap_bubble_row
sleep 4
dismiss_dialogs
dump sw1
if grep -qi "accessibility" sw1.xml; then echo "OK switch-first-press-opens-accessibility"; else echo "MISSING switch-first-press-opens-accessibility"; MISS=1; fi

# grant the service the way the phone would, then the switch must just toggle
adb shell settings put secure enabled_accessibility_services com.ahmed.asdl/com.ahmed.asdl.ClipAccessibilityService || true
adb shell settings put secure accessibility_enabled 1 || true
sleep 3
adb shell am start -n com.ahmed.asdl/.MainActivity >/dev/null 2>&1 || true
sleep 5
dismiss_dialogs
adb shell input tap 945 2240
sleep 5
dismiss_dialogs
dump sw2
if grep -q "بتظهر لما تنسخ لينك فيديو" sw2.xml; then echo "OK switch-on-after-permission"; else echo "MISSING switch-on-after-permission"; MISS=1; fi

# pressing it now must flip it off and stay inside the app
tap_bubble_row
sleep 4
dump sw3
if grep -qi "accessibility" sw3.xml; then echo "MISSING switch-toggles-without-settings"; MISS=1; else echo "OK switch-toggles-without-settings"; fi
if grep -q "مقفولة" sw3.xml; then echo "OK switch-off"; else echo "MISSING switch-off"; MISS=1; fi
shot smoke-5-switch-off

adb shell dumpsys activity activities | grep -E "mResumedActivity|topResumedActivity" >> focus.txt || true
adb logcat -d > logcat.txt

if grep -i "FATAL EXCEPTION" logcat.txt; then echo "CRASH FOUND"; MISS=1; fi
if [ -n "$MISS" ]; then echo "SMOKE FAILED"; exit 1; fi
echo "SMOKE PASSED"
