#!/bin/bash
# Runs all tests on one simulator with the Thumbless keyboard turned on (shown as Thumbless). Usage: ui_test.sh "iPhone Duo" [TEST]
set -eo pipefail
NAME="$1"
UDID=$(xcrun simctl list devices available -j | NAME="$NAME" python3 -c "
import json, os, sys
d = json.load(sys.stdin)['devices']
found = [x['udid'] for k, v in sorted(d.items(), reverse=True) if 'iOS' in k for x in v if x['name'] == os.environ['NAME']]
print(found[0] if found else '')")
[ -n "$UDID" ] || { echo "No simulator named $NAME"; xcrun simctl list devices available; exit 1; }
# Fast and over 25 seconds, so the text has to be settled in pieces without losing any.
say -v Daniel -r 230 -o /tmp/speech.wav --data-format=LEI16@16000 \
  "Yo, I'm gonna push the fix to GitHub tonight, then we'll ship it on TestFlight. Can you ask Claude to look at the API, because it keeps throwing errors every time somebody signs in. After that we need to call the restaurant about Saturday, order more coffee for the office, and remind everybody that the parking lot is closed until Monday. Then I want to go through the budget line by line, figure out what we can cut, and send a short summary to the whole team before lunch. The last thing on my list is to water the plants and feed the elephant."
FLAGS=(-project Thumbless.xcodeproj -scheme Thumbless -destination "id=$UDID" -derivedDataPath build/sim -skipPackagePluginValidation -skipMacroValidation)
xcrun simctl boot "$UDID" || true
xcodebuild build-for-testing "${FLAGS[@]}" CODE_SIGN_IDENTITY=- -quiet
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl install "$UDID" build/sim/Build/Products/Debug-iphonesimulator/Thumbless.app
sim() { xcrun simctl spawn "$UDID" "$@"; }
sim defaults write -g AppleKeyboards -array "en_US@sw=QWERTY;hw=Automatic" com.alexmagri.utter.keyboard
sim defaults write -g AppleKeyboardsExpanded -int 1
sim defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
# Allow Full Access is a privacy grant; simctl has no command for this one.
TCC="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/TCC/TCC.db"
sqlite3 "$TCC" ".schema access" | head -20
sqlite3 "$TCC" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags) VALUES ('kTCCServiceKeyboardNetwork', 'com.alexmagri.utter.keyboard', 0, 2, 2, 1, 0), ('kTCCServiceKeyboardNetwork', 'com.alexmagri.utter', 0, 2, 2, 1, 0);"
run() { xcodebuild test-without-building "${FLAGS[@]}" "$@" 2>&1 | grep -vE "^\s+(Attributes|→)|^ +t = +[0-9.]+s     |CoreData|IDETest" | tail -400; }
DARK=ThumblessUITests/DictationUITests/testDarkKeyboards
STATUS=0
if [ -n "$2" ]; then
  [ "$2" = "$DARK" ] && xcrun simctl ui "$UDID" appearance dark
  run "-only-testing:$2" || STATUS=1
else
  run "-skip-testing:$DARK" || STATUS=1
  xcrun simctl ui "$UDID" appearance dark
  run "-only-testing:$DARK" || STATUS=1
fi
echo "--- keyboard starting"
sim log show --last 30m --style compact --predicate 'process == "ThumblessKeyboard" OR (eventMessage CONTAINS "utter.keyboard" AND NOT process CONTAINS "UITests")' 2>/dev/null \
  | grep -vE "TCC|tccd|CFPrefs|defaults|UITraceManager" | cut -c1-260 | awk '{k=substr($2,1,8)} k!=p{n=0;p=k} ++n<=4' | head -150 || true
for f in ~/Library/Logs/DiagnosticReports/Thumbless*; do [ -f "$f" ] && { echo "--- $f"; head -c 7000 "$f"; echo; }; done
exit $STATUS
