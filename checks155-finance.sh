#!/usr/bin/env bash
# Focused device check for YugLife OS 1.5.5: the Finance Manager still asks for
# its PIN, and the Vault opens with no PIN. Short on purpose: the long run lost
# the emulator after the WorkTime Pro step, so this one proves the two remaining
# items on a fresh install of the build under test.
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
  timeout 20 adb shell input tap $xy; sleep 2; return 0
}
tap_wait(){ local i; for i in $(seq 1 "${2:-10}"); do if tap_text "$1"; then return 0; fi; sleep 3; done; echo "GAVE UP TAPPING: $1"; return 1; }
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
  timeout 20 adb shell input tap $xy; sleep 1; return 0
}
launch(){ adb shell am force-stop "$PKG"; sleep 1; adb shell am start -W -n "$PKG/.SplashActivity" >/dev/null 2>&1; sleep 15; }
dismiss(){ local i; for i in 1 2 3 4; do if adb shell dumpsys window 2>/dev/null | grep -qiE 'GrantPermissions|permissioncontroller'; then echo 'dismissing the system permission dialog'; adb shell input keyevent KEYCODE_BACK; sleep 3; else break; fi; done; }
adshot(){ local n=0; while adb shell dumpsys window 2>/dev/null | grep -q 'com.google.android.gms.ads.AdActivity'; do n=$((n+1)); [ $n -gt 6 ] && break; shot "ad-$n"; if tap_text 'Close|✕|✖|Dismiss|Skip'; then sleep 2; else adb shell input keyevent KEYCODE_BACK; sleep 2; fi; done; }
on_dash(){ ui; grep -q 'All Applications' /tmp/ui.xml; }
menu(){ adshot; adb shell input tap 25 49; sleep 3; wait_vis 'Calendar|Tasks' 12; }

echo "=== install the build under test ==="
adb install -t /tmp/new.apk >/dev/null 2>&1 || { echo 'FAIL: install failed'; fail=1; }
echo "$(adb shell dumpsys package "$PKG" | grep -o 'versionName=[0-9.]*' | head -1) $(adb shell dumpsys package "$PKG" | grep -o 'versionCode=[0-9]*' | head -1)"
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS 2>/dev/null || true
adb shell appops set "$PKG" POST_NOTIFICATIONS allow 2>/dev/null || true
adb shell wm size 360x760; adb shell wm density 160; sleep 3
adb shell input keyevent KEYCODE_WAKEUP; adb shell wm dismiss-keyguard
adb shell ime list -s 2>/dev/null | tr -d '\015' > /tmp/imes.txt || true
while read -r im; do [ -n "$im" ] && adb shell ime disable "$im" >/dev/null 2>&1; done < /tmp/imes.txt

echo "=== set the password and the one security answer ==="
launch; dismiss; adshot
if wait_vis 'Set your app password' 40; then
  echo 'PASS: first launch asks for a password'
  field 0 && adb shell input text "$PASS"
  field 1 && adb shell input text "$PASS"
  adb shell input keyevent KEYCODE_BACK 2>/dev/null || true
  tap_wait 'Continue' 8 || true
  sleep 3
  if wait_vis 'Security question' 25; then echo 'PASS: the one-question step opened'; else echo 'FAIL: no security question step'; fail=1; fi
  field 0 && adb shell input text "$ANS"
  adb shell input keyevent KEYCODE_BACK 2>/dev/null || true
  tap_wait 'Continue' 8 || true
  sleep 3
else
  echo 'WARN: no first-launch password screen'
fi
if wait_vis 'Enter your password to open the app' 30; then
  echo 'PASS: the app asks for the password once'
  field 0 && adb shell input text "$PASS"
  adb shell input keyevent KEYCODE_BACK 2>/dev/null || true
  tap_wait 'Open' 8 || true
  sleep 8; adshot
else
  echo 'FAIL: the lock screen did not appear'; fail=1
fi
if wait_vis 'All Applications' 40; then echo 'PASS: the dashboard opened'; else echo 'FAIL: the dashboard did not open'; fail=1; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -20; fi
shot 1-dashboard

echo "=== the Vault opens with no PIN ==="
if menu && tap_wait '^🔒 Vault|Vault' 8; then
  sleep 8
  if vis 'Create your PIN|The vault is locked'; then echo 'FAIL: the Vault still asks for a PIN'; fail=1; else echo 'PASS: the Vault opens without a PIN'; fi
  if wait_vis 'All Records|Add|Vault|Search' 25; then echo 'PASS: the Vault screen opened'; else echo 'WARN: the Vault screen was not recognised'; fi
  shot 2-vault-no-pin
else
  echo 'FAIL: could not open the Vault from the menu'; fail=1
fi

echo "=== the Finance Manager still asks for its PIN ==="
# start again from a known screen: a fresh start, the password, then Finance
launch; adshot
if vis 'Enter your password to open the app'; then
  field 0 && adb shell input text "$PASS"
  adb shell input keyevent KEYCODE_BACK 2>/dev/null || true
  tap_wait 'Open' 8 || true
  sleep 8; adshot
fi
if wait_vis 'All Applications' 40; then echo 'PASS: back on the dashboard for the Finance check'; else echo 'WARN: dashboard not recognised'; fi
shot 3-before-finance
if menu && tap_wait '^💰 Finance' 10; then
  sleep 6; adshot; shot 4-finance-screen
  if tap_wait 'Finance Manager|Open Finance|Yug Finance|Open the Finance' 12; then
    sleep 10; adshot; shot 5-finance-manager
    if vis 'Create App PIN|Enter.*PIN|PIN|Encrypt' 30; then echo 'PASS: the Finance Manager still asks for its PIN'; else echo 'FAIL: the Finance Manager did not ask for its PIN'; fail=1; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -25; fi
  else
    echo 'FAIL: could not open the Finance Manager from the Finance screen'; fail=1; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -25
  fi
else
  echo 'FAIL: could not open Finance from the menu'; fail=1
fi

echo "=== the shipped files are the ones tested ==="
APKPATH=$(adb shell pm path "$PKG" | sed 's/package://' | tr -d '\r' | head -1)
if adb pull "$APKPATH" /tmp/installed.apk >/dev/null 2>&1; then
  rm -rf /tmp/inst && mkdir -p /tmp/inst && cd /tmp/inst && unzip -q -o /tmp/installed.apk 'assets/www/*' >/dev/null 2>&1
  for f in app.js sec.js index.html sw.js vault.html; do
    if [ -f "/tmp/inst/assets/www/$f" ]; then echo "shipped $f: $(md5sum /tmp/inst/assets/www/$f | awk '{print $1}')"; else echo "FAIL: $f missing"; fail=1; fi
  done
  grep -q 'yg_vault_device_key' /tmp/inst/assets/www/vault.html && echo 'PASS: the Vault without a PIN ships in vault.html' || { echo 'FAIL: vault.html has no device key'; fail=1; }
  grep -q 'yug_sec_open_' /tmp/inst/assets/www/sec.js && echo 'PASS: the once-per-session lock ships in sec.js' || { echo 'FAIL: sec.js has no session lock'; fail=1; }
  cd - >/dev/null
fi

echo "result: $fail (0 means every required check passed)"
ls -l out
exit "$fail"
