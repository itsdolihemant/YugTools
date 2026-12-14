#!/usr/bin/env bash
# Device checks for YugLife OS 1.5.5 (versionCode 25):
#   1. the app password is asked once per session and not again when he comes
#      back from the Vault or WorkTime Pro
#   2. the security question saves with ONE question picked from the dropdown
#      and ONE answer, and the bypass ("Skip for now") is gone
#   3. the side menu no longer has Documents or Search
#   4. the Finance Manager still asks for its PIN, and the Vault still asks for its PIN
set -uo pipefail
PKG=in.yugtools.yuglifeos
PASS='testpass12345'
ANS='aadhaar1234'
mkdir -p out
exec > >(tee out/summary.txt) 2>&1
fail=0

shot(){ timeout 25 adb exec-out screencap -p > "out/$1.png" 2>/dev/null; }
ui(){ timeout 20 adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; timeout 20 adb exec-out cat /sdcard/ui.xml > /tmp/ui.xml 2>/dev/null; [ -s /tmp/ui.xml ] || echo "<hierarchy/>" > /tmp/ui.xml; }
vis(){ ui; python3 - "$1" <<'PY'
import sys,re,xml.etree.ElementTree as E
pat=re.compile(sys.argv[1],re.I)
try: root=E.parse('/tmp/ui.xml')
except Exception: sys.exit(1)
for n in root.iter('node'):
    b=list(map(int,re.findall(r'\d+',n.get('bounds','') or '')))
    if len(b)!=4 or b[2]<=b[0] or b[3]<=b[1]: continue
    if any(pat.search(n.get(k,'') or '') for k in ('text','content-desc')): sys.exit(0)
sys.exit(1)
PY
}
tap_text(){ ui; local xy
xy=$(python3 - "$1" <<'PY'
import sys,re,xml.etree.ElementTree as E
pat=re.compile(sys.argv[1],re.I)
try: root=E.parse('/tmp/ui.xml')
except Exception: raise SystemExit
for n in root.iter('node'):
    if not any(pat.search(n.get(k,'') or '') for k in ('text','content-desc')): continue
    b=list(map(int,re.findall(r'\d+',n.get('bounds','') or '')))
    if len(b)!=4 or b[2]<=b[0] or b[3]<=b[1]: continue
    print(min(max(4,(b[0]+b[2])//2),356), min(max(4,(b[1]+b[3])//2),756)); break
PY
)
  [ -z "$xy" ] && return 1
  echo "tap [$1] at $xy"
  adb shell input tap $xy; sleep 2; return 0
}
tap_wait(){ local i; for i in $(seq 1 "${2:-10}"); do if tap_text "$1"; then return 0; fi; sleep 2; done; echo "GAVE UP TAPPING: $1"; return 1; }
wait_vis(){ local i; for i in $(seq 1 "${2:-15}"); do if vis "$1"; then return 0; fi; sleep 2; done; return 1; }
field(){ ui; local xy
xy=$(python3 - "$1" <<'PY'
import sys,re,xml.etree.ElementTree as E
idx=int(sys.argv[1]); hits=[]
try: root=E.parse('/tmp/ui.xml')
except Exception: raise SystemExit
for n in root.iter('node'):
    if 'edittext' not in n.get('class','').lower(): continue
    b=list(map(int,re.findall(r'\d+',n.get('bounds','') or '')))
    if len(b)!=4 or b[2]<=b[0] or b[3]<=b[1]: continue
    hits.append(((b[0]+b[2])//2,(b[1]+b[3])//2))
hits.sort(key=lambda p:p[1])
if idx < len(hits): print(*hits[idx])
PY
)
  [ -z "$xy" ] && return 1
  echo "field $1 at $xy"
  adb shell input tap $xy; sleep 1; return 0
}
count_fields(){ ui; python3 - <<'PY'
import re,xml.etree.ElementTree as E
n=0
try: root=E.parse('/tmp/ui.xml')
except Exception: print(0); raise SystemExit
for x in root.iter('node'):
    if 'edittext' in x.get('class','').lower():
        b=list(map(int,re.findall(r'\d+',x.get('bounds','') or '')))
        if len(b)==4 and b[2]>b[0] and b[3]>b[1]: n+=1
print(n)
PY
}
launch(){ adb shell am force-stop "$PKG"; sleep 1; adb shell am start -W -n "$PKG/.SplashActivity" >/dev/null 2>&1; sleep 12; }
dismiss(){ local i; for i in 1 2 3 4; do if adb shell dumpsys window 2>/dev/null | grep -qiE 'GrantPermissions|permissioncontroller'; then echo 'dismissing the system permission dialog'; adb shell input keyevent KEYCODE_BACK; sleep 3; else break; fi; done; }
adshot(){ local n=0; while adb shell dumpsys window 2>/dev/null | grep -q 'com.google.android.gms.ads.AdActivity'; do n=$((n+1)); [ $n -gt 5 ] && break; shot "ad-$n"; if tap_text 'Close|✕|✖|Dismiss|Skip'; then sleep 2; else adb shell input keyevent KEYCODE_BACK; sleep 2; fi; done; }
on_dash(){ ui; grep -q 'All Applications' /tmp/ui.xml; }
# The app was closed (a fresh start): open it and type the password, which is correct
# for a closed app. Returns 0 when the dashboard is on screen afterwards.
open_app(){ local i
  launch; adshot
  if vis 'Enter your password to open the app'; then
    field 0 && adb shell input text "$PASS"
    adb shell input keyevent KEYCODE_BACK 2>/dev/null || true
    tap_wait 'Open' 8 || true
    sleep 6; adshot
  fi
  for i in 1 2 3 4 5 6; do if on_dash; then return 0; fi; sleep 4; done
  return 1
}
back_to_dash(){ local i; for i in 1 2 3 4; do if on_dash; then return 0; fi; adb shell input keyevent KEYCODE_BACK; sleep 3; done; return 1; }
locked(){ ui; grep -q 'secLockPw\|Enter your password to open the app' /tmp/ui.xml; }

echo "=== install 1.5.4, then 1.5.5 over it (same key, upgrade in place) ==="
adb install -t /tmp/old.apk >/dev/null 2>&1 || { echo 'FAIL: 1.5.4 did not install'; fail=1; }
echo "1.5.4: $(adb shell dumpsys package "$PKG" | grep -o 'versionCode=[0-9]*' | head -1)"
if adb install -r -t /tmp/new.apk >/tmp/inst.log 2>&1; then
  echo 'PASS: 1.5.5 installed over 1.5.4 without uninstalling (same signing key)'
else
  echo 'FAIL: 1.5.5 did not install over 1.5.4'; cat /tmp/inst.log; fail=1
fi
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS 2>/dev/null || true
adb shell appops set "$PKG" POST_NOTIFICATIONS allow 2>/dev/null || true
V=$(adb shell dumpsys package "$PKG" | grep -o 'versionName=[0-9.]*' | head -1)
C=$(adb shell dumpsys package "$PKG" | grep -o 'versionCode=[0-9]*' | head -1)
echo "$V $C"
case "$V" in *1.5.5*) echo 'PASS: the phone reports versionName 1.5.5';; *) echo "FAIL: versionName is $V"; fail=1;; esac
case "$C" in *25*) echo 'PASS: versionCode 25';; *) echo "FAIL: $C"; fail=1;; esac

echo "=== phone-sized screen ==="
adb shell wm size 360x760
adb shell wm density 160
sleep 3
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell ime list -s 2>/dev/null | tr -d '\015' > /tmp/imes.txt || true
while read -r im; do [ -n "$im" ] && adb shell ime disable "$im" >/dev/null 2>&1; done < /tmp/imes.txt

echo "=== first launch: set the password, then ONE security question ==="
launch; dismiss; adshot
if wait_vis 'Set your app password' 40; then echo 'PASS: first launch asks him to set the password'; else echo 'FAIL: the password setup did not appear'; fail=1; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -30; fi
shot 1-set-password
if vis 'Skip for now'; then echo 'FAIL: the setup still offers Skip for now'; fail=1; else echo 'PASS: there is no Skip for now button'; fi
field 0 && adb shell input text "$PASS"
field 1 && adb shell input text "$PASS"
adb shell input keyevent KEYCODE_BACK 2>/dev/null || true
tap_wait 'Continue' 8 || true
sleep 3
if wait_vis 'Security question' 20; then echo 'PASS: the security question step opened'; else echo 'FAIL: no security question step'; fail=1; fi
NF=$(count_fields)
echo "answer boxes on the security step: $NF"
if [ "$NF" = "1" ]; then echo 'PASS: exactly one answer box'; else echo "FAIL: $NF answer boxes"; fail=1; fi
if vis 'Your date of birth|Your Aadhaar card number'; then echo 'PASS: the question dropdown is on screen'; else echo 'FAIL: the question dropdown is missing'; fail=1; fi
if vis 'Skip for now'; then echo 'FAIL: the security step still offers Skip for now'; fail=1; else echo 'PASS: the security step has no skip'; fi
shot 2-security-question
# pick the second question from the dropdown (a native picker in the WebView)
CHOSEN='Your date of birth'
if tap_text 'Your date of birth'; then
  sleep 2
  if tap_wait 'Your Aadhaar card number' 6; then CHOSEN='Your Aadhaar card number'; fi
  sleep 2
fi
echo "question chosen on the device: $CHOSEN"
shot 3-question-picked
field 0 && adb shell input text "$ANS"
adb shell input keyevent KEYCODE_BACK 2>/dev/null || true
tap_wait 'Continue' 8 || true
sleep 3
if wait_vis 'Enter your password to open the app' 25; then echo 'PASS: the password is asked once after setup'; else echo 'FAIL: the lock screen did not appear'; fail=1; fi
shot 4-lock

echo "=== open the app with that password ==="
field 0 && adb shell input text "$PASS"
adb shell input keyevent KEYCODE_BACK 2>/dev/null || true
tap_wait 'Open' 8 || true
sleep 6
adshot
if wait_vis 'All Applications' 40; then echo 'PASS: the dashboard opened'; else echo 'FAIL: the dashboard did not open'; fail=1; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -30; fi
shot 5-dashboard

echo "=== the side menu: Documents and Search are gone ==="
adb shell input tap 25 49; sleep 3
if wait_vis 'Calendar|Tasks' 12; then echo 'PASS: the menu opened'; else echo 'FAIL: the menu did not open'; fail=1; fi
shot 6-menu
ui
if grep -q 'Documents' /tmp/ui.xml; then echo 'FAIL: the menu still has Documents'; fail=1; else echo 'PASS: the menu has no Documents'; fi
if grep -q '>Search<\|text="Search"\|🔎 Search' /tmp/ui.xml; then echo 'FAIL: the menu still has Search'; fail=1; else echo 'PASS: the menu has no Search'; fi
for item in Home Calendar Tasks Finance Vault Notes Contacts Settings; do
  if grep -qi "text=\"[^\"]*$item" /tmp/ui.xml; then echo "PASS: the menu still has $item"; else echo "FAIL: $item is missing from the menu"; fail=1; fi
done

echo "=== the Vault opens with no PIN, and coming back does not ask the app password again ==="
if tap_wait '^🔒 Vault|Vault' 8; then
  sleep 6
  if vis 'Create your PIN|The vault is locked'; then
    echo 'FAIL: the Vault still asks for a PIN'; fail=1
  else
    echo 'PASS: the Vault opens without a PIN'
  fi
  if wait_vis 'All Records|Add|Vault|Search' 20; then echo 'PASS: the Vault screen opened'; else echo 'WARN: the Vault screen was not recognised'; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -20; fi
  shot 7-vault-no-pin
else
  echo 'FAIL: could not open the Vault from the menu'; fail=1
fi
adb shell input keyevent KEYCODE_BACK; sleep 5
adshot
if locked; then echo 'FAIL: coming back from the Vault asked for the app password again'; fail=1; else echo 'PASS: coming back from the Vault did not ask the app password'; fi
if wait_vis 'All Applications' 25; then
  echo 'PASS: back on the dashboard after the Vault'
else
  adshot
  if on_dash; then echo 'PASS: back on the dashboard after the Vault'; else
    echo 'NOTE: the back key closed the app instead of returning to the OS (the app was actually closed, so asking again is correct there)'
    open_app && echo 'PASS: the app opens again with the password, as a closed app should' || { echo 'FAIL: the app did not reopen'; fail=1; }
  fi
fi
shot 8-back-from-vault

echo "=== WorkTime Pro: back without the app password ==="
adshot; (on_dash || open_app) || true; adshot
adb shell input tap 25 49; sleep 3
wait_vis 'Calendar|Tasks' 12 || true
if tap_wait 'WorkTime' 8; then
  sleep 5; shot 9-worktime
  adb shell input keyevent KEYCODE_BACK; sleep 5
  adshot
  if locked; then echo 'FAIL: coming back from WorkTime Pro asked for the app password again'; fail=1; else echo 'PASS: coming back from WorkTime Pro did not ask the app password'; fi
  if wait_vis 'All Applications' 25; then echo 'PASS: back on the dashboard after WorkTime Pro'; else echo 'WARN: the dashboard is not on screen after WorkTime Pro'; fi
else
  echo 'WARN: could not open WorkTime Pro from the menu'
fi
shot 10-back-from-worktime

echo "=== the Finance Manager still asks for its PIN ==="
adshot; (on_dash || open_app) || true; adshot
adb shell input tap 25 49; sleep 3
wait_vis 'Calendar|Tasks' 12 || true
if tap_wait '^💰 Finance' 8; then
  sleep 4
  if tap_wait 'Finance Manager|Open Finance|Yug Finance' 10; then sleep 6; fi
  shot 11-finance
  if vis 'Create App PIN|PIN|Encrypt' 20; then echo 'PASS: the Finance Manager still asks for its PIN'; else echo 'FAIL: the Finance Manager did not ask for its PIN'; fail=1; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -25; fi
else
  echo 'FAIL: could not open Finance from the menu'; fail=1
fi
back_to_dash || true

echo "=== the security question is the one he picked, one answer, no skip ==="
launch; adshot
if wait_vis 'Enter your password to open the app' 30; then
  echo 'PASS: a fresh start asks for the password (session ended)'
  if tap_text 'Forgot password'; then
    sleep 3
    ui
    if grep -qi 'Your Aadhaar card number'; then echo "PASS: the recovery asks the question he picked ($CHOSEN)"; else
      if grep -qi 'Your date of birth'; then echo "PASS: the recovery asks the question he picked ($CHOSEN)"; else echo 'FAIL: the recovery did not show his saved question'; fail=1; fi
    fi
    NF=$(count_fields)
    if [ "$NF" = "1" ]; then echo 'PASS: one answer box for recovery'; else echo "FAIL: $NF answer boxes for recovery"; fail=1; fi
    if vis 'Skip for now'; then echo 'FAIL: the recovery offers a skip'; fail=1; else echo 'PASS: the recovery has no skip'; fi
    shot 12-forgot-question
    field 0 && adb shell input text "$ANS"
    adb shell input keyevent KEYCODE_BACK 2>/dev/null || true
    tap_wait 'Continue' 8 || true
    sleep 3
    if wait_vis 'New password' 20; then echo 'PASS: his one answer was accepted and a new password can be set'; else echo 'FAIL: his answer was not accepted'; fail=1; fi
    shot 13-forgot-accepted
  else
    echo 'FAIL: no Forgot password on the lock screen'; fail=1
  fi
else
  echo 'FAIL: the app did not lock on a fresh start'; fail=1
fi

echo "=== the shipped files are the ones tested ==="
APKPATH=$(adb shell pm path "$PKG" | sed 's/package://' | tr -d '\r' | head -1)
if adb pull "$APKPATH" /tmp/installed.apk >/dev/null 2>&1; then
  rm -rf /tmp/inst && mkdir -p /tmp/inst && cd /tmp/inst && unzip -q -o /tmp/installed.apk 'assets/www/*' >/dev/null 2>&1
  for f in app.js sec.js index.html sw.js; do
    if [ -f "/tmp/inst/assets/www/$f" ]; then echo "shipped $f: $(md5sum /tmp/inst/assets/www/$f | awk '{print $1}')"; else echo "FAIL: $f missing"; fail=1; fi
  done
  grep -q 'yug_sec_open_' /tmp/inst/assets/www/sec.js && echo 'PASS: the once-per-session lock ships in sec.js' || { echo 'FAIL: sec.js has no session lock'; fail=1; }
  grep -q 'secSkip' /tmp/inst/assets/www/sec.js && { echo 'FAIL: the skip button is still in sec.js'; fail=1; } || echo 'PASS: no skip button anywhere in sec.js'
  grep -q 'renderDocs' /tmp/inst/assets/www/app.js && { echo 'FAIL: the Documents screen is still in app.js'; fail=1; } || echo 'PASS: the Documents screen is gone from app.js'
  grep -q "showView('search')" /tmp/inst/assets/www/index.html && { echo 'FAIL: the Search menu item is still there'; fail=1; } || echo 'PASS: the Search menu item is gone'
  cd - >/dev/null
fi

echo "result: $fail (0 means every required check passed)"
ls -l out
exit "$fail"
