#!/bin/bash
# Starts a debug build in simulators with the made-up year of SampleData, once per screen, and takes a picture of each.
# Usage: Tools/run-simulator.sh path/to/Threshold.app [iPhone|iPad]    Leaves build/shots/ and, after a crash, build/crash/.
set -uo pipefail
cd "$(dirname "$0")/.."
app=$1 kind=${2:-iPhone}
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
# screen[:dark][:fr][:big]
screens="home home:dark:fr calendar calendar:dark map map:dark limits limits:fr day/2026-10-14 day/2026-04-29 review catalog settings:fr onboarding onboarding:dark:fr home:big limits:big
  export export:dark:fr export:big export/report export/report:dark:fr export/report:big export/sheet export/sheet:fr export/calendar export/picture export/picture:dark"
[ "$kind" = iPad ] && screens="home calendar map:dark limits export/report"
mkdir -p build/shots
id=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
d = json.load(sys.stdin)["devices"]
newest = sorted((k for k in d if ".iOS-" in k), key=lambda k: [int(n) for n in re.findall(r"\d+", k)], reverse=True)
want = {"iPhone": r"iPhone \d+ Pro$", "iPad": r"iPad Air 13"}[sys.argv[1]]
found = [x for k in newest for x in d[k] if sys.argv[1] in x["name"]]
print(next((x for x in found if re.search(want, x["name"])), found[0])["udid"])' "$kind") || exit 1
xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" -b | tail -1
xcrun simctl status_bar "$id" override --time 9:41 --batteryState charged --batteryLevel 100
xcrun simctl install "$id" "$app" || exit 1
for screen in $screens; do
  look=light lang=en region=en_GB size=large
  case $screen in *:dark*) look=dark ;; esac
  case $screen in *:fr*) lang=fr region=fr_CH ;; esac
  case $screen in *:big*) size=accessibility-large ;; esac
  xcrun simctl ui "$id" appearance $look; xcrun simctl ui "$id" content_size $size
  for try in 1 2 3; do SIMCTL_CHILD_THRESHOLD_DEMO=${screen%%:*} xcrun simctl launch --terminate-running-process "$id" "$bundle" -AppleLanguages "($lang)" -AppleLocale $region >/dev/null && break; sleep 3; done
  case $screen in map*) sleep 7 ;; *) sleep 3 ;; esac
  xcrun simctl io "$id" screenshot "build/shots/$kind-$(echo "$screen" | tr ':/' '--').png" >/dev/null 2>&1
done
if [ "$kind" = iPhone ]; then
  # A sample of every file that the app exports.
  SIMCTL_CHILD_THRESHOLD_DEMO=export/files xcrun simctl launch --terminate-running-process "$id" "$bundle" -AppleLanguages '(en)' -AppleLocale en_GB >/dev/null
  files=$(xcrun simctl get_app_container "$id" "$bundle" data)/Documents/export
  for try in $(seq 30); do [ -e "$files/done" ] && break; sleep 1; done
  cp -R "$files" build/shots/
fi
xcrun simctl shutdown "$id"
reports=$(find ~/Library/Logs/DiagnosticReports -name 'Threshold*' -mmin -20 2>/dev/null)
if [ -n "$reports" ]; then mkdir -p build/crash; echo "$reports" | while read -r f; do cp "$f" build/crash/; head -c 5000 "$f"; done; exit 1; fi
ls build/shots
