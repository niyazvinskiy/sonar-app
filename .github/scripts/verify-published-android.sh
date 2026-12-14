#!/usr/bin/env bash
set -eu
pkg=app.sonar.vpn
target=$(cat /tmp/expected)
[[ "$target" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$target" != 1.6.2 ]]
version() { adb shell dumpsys package "$pkg" | sed -n 's/^ *versionName=//p' | tr -d '\r'; }
adb install /tmp/baseline.apk
test "$(version)" = 1.6.2
# Represent a device on which the user already granted the OS permission.
adb shell appops set "$pkg" REQUEST_INSTALL_PACKAGES allow
adb shell pm grant "$pkg" android.permission.POST_NOTIFICATIONS
activity=$(adb shell cmd package resolve-activity --brief "$pkg" | tail -1 | tr -d '\r')
adb shell am start -W -n "$activity" --ez enable-impeller false
for i in $(seq 1 48); do
  current=$(version)
  echo "Android version $current, expected $target"
  if [ "$current" = "$target" ]; then
    echo "Verified automatic Android update 1.6.2 -> $target"
    exit 0
  fi
  sleep 5
done
adb shell dumpsys activity activities | grep -m1 'mResumedActivity' || true
adb logcat -d -s 'A/SonarUpdate:I' 'AndroidRuntime:E' | tail -25
exit 1
