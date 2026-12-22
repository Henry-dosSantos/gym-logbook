set -eu
# Synthetic log only, in the isolated simulator.
[ "$QA_UDID" = "41C9BF7E-5E25-4664-9575-08B04D96984A" ]
app=com.henrydossantos.dossier.tap
xcrun simctl install "$QA_UDID" "$(cat qa/app)"
data=$(xcrun simctl get_app_container "$QA_UDID" "$app" data)
mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
python3 tools/LaunchTour/make-log.py "$data/Documents/Dossier log.txt"
echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true}' > "$data/Library/Application Support/Dossier/prefs.json"
for kind in side bottom; do
  args=''
  if [ "$kind" = bottom ]; then args='-QABottom'; fi
  xcrun simctl launch --terminate-running-process "$QA_UDID" "$app" $args
  sleep 6
  xcrun simctl io "$QA_UDID" screenshot --display=3 "qa/shots/$kind-home.png"
  xcrun simctl openurl "$QA_UDID" dossier://start
  sleep 5
  xcrun simctl io "$QA_UDID" screenshot --display=3 "qa/shots/$kind-workout.png"
done
