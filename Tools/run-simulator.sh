#!/bin/bash
# Starts a debug build in simulators with the made-up year of SampleData, once per screen, and takes a picture of each.
# Usage: Tools/run-simulator.sh path/to/Threshold.app [iPhone|iPad]    Leaves build/shots/ and, after a crash, build/crash/.
set -uo pipefail
cd "$(dirname "$0")/.."
app=$1 kind=${2:-iPhone}
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
# screen[:dark][:fr][:big], with the screens of App/Core/Demo.swift. Those with the same look stand together, because a change of look takes time.
screens="home calendar stays map limits rule/0 editor/1 day/2026-10-14 day/2026-10-03 day/2026-05-02 review catalog preset/france-183 empty/home empty/limits years/home doubts/home doubts/calendar doubts/review doubts/day months/2026-05-01
  onboarding/welcome onboarding/location onboarding/photos onboarding/found onboarding/limits
  onboarding/welcome:fr onboarding/location:fr onboarding/photos:fr onboarding/found:fr onboarding/limits:fr calendar:fr years/calendar:fr limits:fr rule/0:fr settings:fr doubts/review:fr doubts/journey:fr
  home:dark:fr calendar:dark months/2026-05-01:dark review:dark doubts/review:dark doubts/day:dark:fr map:dark rule/1:dark editor/0:dark settings:dark controls:dark controls/alert:dark
  home:big calendar:big limits:big day/2026-10-03:big onboarding/location:big
  export export/report export/calendar export/picture export/sheet export:dark:fr export/report:dark:fr export/picture:dark export/report:big"
[ "$kind" = iPad ] && screens="home calendar limits widgets widgets/large widgets/states widgets/states:fr widgets:dark:fr widgets/tinted:dark rule/0 editor/0:dark:fr settings:dark:fr map:dark export/report"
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
was=
for screen in $screens; do
  look=light lang=en region=en_GB size=large
  case $screen in *:dark*) look=dark ;; esac
  case $screen in *:fr*) lang=fr region=fr_CH ;; esac
  case $screen in *:big*) size=accessibility-large ;; esac
  [ "$was" = "$look $size" ] || { xcrun simctl ui "$id" appearance $look; xcrun simctl ui "$id" content_size $size; sleep 1; was="$look $size"; }
  name=${screen%%:*} step=
  case $name in onboarding/found) step=photos ;; onboarding/*) step=${name#*/} ;; esac
  for try in 1 2 3; do SIMCTL_CHILD_THRESHOLD_DEMO=$name SIMCTL_CHILD_THRESHOLD_STEP=$step xcrun simctl launch --terminate-running-process "$id" "$bundle" -AppleLanguages "($lang)" -AppleLocale $region >/dev/null && break; sleep 3; done
  case $screen in map*|widgets*) sleep 5 ;; home*|years/home*|limits*) sleep 3.5 ;; *) sleep 2.5 ;; esac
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
