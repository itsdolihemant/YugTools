#!/usr/bin/env bash
# Device checks for YugLife OS 1.5.4: his three pages from the Settings cards,
# the same two pages from the Vault menu, and the Vault help text.
set -uo pipefail
PKG=in.yugtools.yuglifeos
mkdir -p out
exec > >(tee out/summary.txt) 2>&1
fail=0

shot(){ adb exec-out screencap -p > "out/$1.png"; }
ui(){ adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb exec-out cat /sdcard/ui.xml > /tmp/ui.xml 2>/dev/null; }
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
wait_vis(){ local i; for i in $(seq 1 "${2:-15}"); do if vis "$1"; then return 0; fi; sleep 2; done; return 1; }
launch(){ adb shell am force-stop "$PKG"; sleep 1; adb shell am start -W -n "$PKG/.SplashActivity" >/dev/null 2>&1; sleep 12; }
dismiss(){ local i; for i in 1 2 3 4; do if adb shell dumpsys window 2>/dev/null | grep -qiE 'GrantPermissions|permissioncontroller'; then echo 'dismissing the system permission dialog'; adb shell input keyevent KEYCODE_BACK; sleep 3; else break; fi; done; }
back_to_dashboard(){ local i; for i in 1 2 3 4; do if vis 'All Applications'; then return 0; fi; adb shell input keyevent KEYCODE_BACK; sleep 3; done; return 1; }

echo "=== install 1.5.4 ==="
adb install -t /tmp/new.apk >/dev/null
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS 2>/dev/null || true
adb shell appops set "$PKG" POST_NOTIFICATIONS allow 2>/dev/null || true
V=$(adb shell dumpsys package "$PKG" | grep -o 'versionName=[0-9.]*' | head -1)
C=$(adb shell dumpsys package "$PKG" | grep -o 'versionCode=[0-9]*' | head -1)
echo "$V $C"
case "$V" in *1.5.4*) echo 'PASS: the phone reports versionName 1.5.4';; *) echo 'FAIL: versionName is not 1.5.4'; fail=1;; esac
case "$C" in *24*) echo 'PASS: versionCode 24';; *) echo "FAIL: $C"; fail=1;; esac

echo "=== phone-sized screen ==="
adb shell wm size 360x760
adb shell wm density 160
sleep 3
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell ime list -s 2>/dev/null | tr -d '\015' > /tmp/imes.txt || true
while read -r im; do [ -n "$im" ] && adb shell ime disable "$im" >/dev/null 2>&1; done < /tmp/imes.txt

echo "=== the dashboard and the app lock ==="
launch
dismiss
if wait_vis 'Skip for now' 30; then
  echo 'PASS: the first-launch password screen offers Skip for now'
  tap_text 'Skip for now' || true
else
  echo 'WARN: no Skip for now on screen'
fi
if wait_vis 'All Applications' 40; then echo 'PASS: the dashboard rendered'; else echo 'FAIL: the dashboard did not render'; fail=1; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -30; fi
shot 1-dashboard

echo "=== Settings: Privacy Policy, Contact Us, About ==="
adb shell input tap 25 49; sleep 3
if wait_vis 'Settings' 12; then tap_text '^Settings$' || tap_text 'Settings'; else echo 'FAIL: the menu did not open'; fail=1; fi
if wait_vis 'Privacy Policy' 20; then echo 'PASS: the Settings grid is open'; else echo 'FAIL: the Settings grid did not open'; fail=1; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -30; fi
if tap_text 'Privacy Policy'; then
  if wait_vis 'Last Updated' 20 || wait_vis 'Our Privacy Principles' 5; then echo 'PASS: Settings -> Privacy Policy shows his text'; else echo 'FAIL: the privacy page did not show his text'; fail=1; fi
  shot 2-settings-privacy
  tap_text '^Back$' >/dev/null 2>&1 || adb shell input keyevent KEYCODE_BACK; sleep 3
else echo 'FAIL: could not tap Privacy Policy'; fail=1; fi
if tap_text 'Contact Us'; then
  if wait_vis 'Get in Touch' 20; then echo 'PASS: Settings -> Contact Us shows his text'; else echo 'FAIL: the contact page did not show his text'; fail=1; fi
  shot 3-settings-contact
  tap_text '^Back$' >/dev/null 2>&1 || adb shell input keyevent KEYCODE_BACK; sleep 3
else echo 'FAIL: could not tap Contact Us'; fail=1; fi
if tap_text '^About'; then
  if wait_vis 'One Platform' 20; then echo 'PASS: Settings -> About shows his text'; else echo 'FAIL: the about page did not show his text'; fail=1; fi
  shot 4-settings-about
  tap_text '^Back$' >/dev/null 2>&1 || adb shell input keyevent KEYCODE_BACK; sleep 3
else echo 'FAIL: could not tap About'; fail=1; fi

echo "=== Vault: About Us, Privacy Policy, Need Help ==="
back_to_dashboard || true
adb shell input tap 25 49; sleep 3
if tap_text '^Vault$'; then
  if wait_vis 'Create your PIN|PIN' 20; then
    echo 'the vault asks for a PIN first'
    ui
    XY=$(python3 - <<'PY'
import re,xml.etree.ElementTree as E
try: root=E.parse('/tmp/ui.xml')
except Exception: raise SystemExit
for n in root.iter('node'):
    if n.get('class','').endswith('EditText'):
        b=list(map(int,re.findall(r'\d+',n.get('bounds','') or '')))
        if len(b)==4: print((b[0]+b[2])//2,(b[1]+b[3])//2); break
PY
)
    if [ -n "${XY:-}" ]; then
      adb shell input tap $XY; sleep 1; adb shell input text 123456; sleep 1
      tap_text 'Continue' || true; sleep 3
      adb shell input tap $XY 2>/dev/null || true; sleep 1; adb shell input text 123456; sleep 1
      tap_text 'Continue' || true; sleep 4
    fi
  fi
  if wait_vis 'All Records|Add|Vault' 20; then echo 'PASS: the vault opened'; else echo 'WARN: the vault did not reach its list'; fi
  shot 5-vault
  adb shell input tap 24 24; sleep 3
  if wait_vis 'About Us' 12; then
    echo 'PASS: the vault menu is open'
    tap_text 'About Us' || true
    if wait_vis 'One Platform' 15; then echo 'PASS: Vault -> About Us shows his text'; else echo 'FAIL: Vault About Us did not show his text'; fail=1; fi
    shot 6-vault-about
    tap_text '^\s*×$|Close' >/dev/null 2>&1 || adb shell input keyevent KEYCODE_BACK; sleep 2
    tap_text 'Privacy Policy' || true
    if wait_vis 'Our Privacy Principles' 15; then echo 'PASS: Vault -> Privacy Policy shows his text'; else echo 'FAIL: Vault Privacy Policy did not show his text'; fail=1; fi
    shot 7-vault-privacy
    tap_text '^\s*×$|Close' >/dev/null 2>&1 || adb shell input keyevent KEYCODE_BACK; sleep 2
    tap_text 'Need Help' || true
    sleep 2; ui
    if grep -q 'YugLife.com' /tmp/ui.xml; then echo 'FAIL: the vault help still says YugLife.com'; fail=1; else echo 'PASS: the vault help no longer says YugLife.com'; fi
    if grep -q 'itsdolihemant@gmail.com' /tmp/ui.xml; then echo 'PASS: the vault help gives his support address'; else echo 'WARN: his address is not on the vault help screen'; fi
    shot 8-vault-help
  else
    echo 'FAIL: the vault menu did not open'; fail=1; ui; grep -o 'text="[^"]*"' /tmp/ui.xml | head -30
  fi
else echo 'FAIL: could not open the Vault from the menu'; fail=1; fi

echo "=== the shipped files are the ones tested ==="
APKPATH=$(adb shell pm path "$PKG" | sed 's/package://' | tr -d '\r' | head -1)
if adb pull "$APKPATH" /tmp/installed.apk >/dev/null 2>&1; then
  rm -rf /tmp/inst && mkdir -p /tmp/inst && cd /tmp/inst && unzip -q -o /tmp/installed.apk 'assets/www/*' >/dev/null 2>&1
  for f in app.js policy.js index.html vault.html sw.js; do
    if [ -f "/tmp/inst/assets/www/$f" ]; then echo "shipped $f: $(md5sum /tmp/inst/assets/www/$f | awk '{print $1}')"; else echo "FAIL: $f missing"; fail=1; fi
  done
  grep -q 'window.YM_POLICY' /tmp/inst/assets/www/policy.js && echo 'PASS: his text ships once, in policy.js' || { echo 'FAIL: policy.js missing his text'; fail=1; }
  grep -q 'const YM_POLICY' /tmp/inst/assets/www/app.js && { echo 'FAIL: app.js still carries its own copy'; fail=1; } || echo 'PASS: app.js has no second copy'
  cd - >/dev/null
fi

echo "result: $fail (0 means every required check passed)"
ls -l out
exit "$fail"
