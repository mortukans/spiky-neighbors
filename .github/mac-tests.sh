#!/bin/bash
# Review recordings on the owner's Mac mini. The part to run is the first word of .github/mac-part.txt:
#   smoke | videos-a | videos-b | clips-a | clips-b | tests
# Uses only simulators made here (by ID) and removes them, its helper processes and /tmp/sn-review at the end.
# Everything in $RESULTS_DIR becomes public: only this app's log lines are kept and the home folder is cut out.
set -uo pipefail
cd "$(dirname "$0")/../app" || exit 1
PART=$(awk 'NR==1{print $1}' ../.github/mac-part.txt 2>/dev/null); PART=${PART:-smoke}
OUT="$RESULTS_DIR"; R=/tmp/sn-review; ID=lv.spikyneighbors.app
mkdir -p "$OUT/logs"
say() { echo "== $(date -u '+%H:%M:%S') $*" | tee -a "$OUT/logs/timeline.txt"; }

SIMS=(); HOST=""; LOG=""
cleanup() {
  [ -n "$HOST" ] && { mkdir -p "$R"; touch "$R/quit"; sleep 1; kill "$HOST" 2>/dev/null; }
  [ -n "$LOG" ] && kill "$LOG" 2>/dev/null
  for id in "${SIMS[@]:-}"; do
    [ -n "$id" ] || continue
    pkill -f "simctl io $id recordVideo" 2>/dev/null
    xcrun simctl shutdown "$id" >/dev/null 2>&1; xcrun simctl delete "$id" >/dev/null 2>&1
  done
  rm -rf "$R" "$OUT/raw"
  find "$OUT" -type f \( -name '*.txt' -o -name '*.csv' \) -exec sed -i '' "s#$HOME#~#g" {} \; 2>/dev/null
}
trap cleanup EXIT
rm -rf "$R"; mkdir -p "$R/video"

RUNTIME=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x.get('isAvailable') and x.get('platform')=='iOS']; r.sort(key=lambda x:[int(p) for p in x['version'].split('.')]); print(r[-1]['identifier'])")
{ echo "part: $PART"; echo "commit: $(git rev-parse HEAD)"; echo "game sources: $(git rev-parse HEAD:app/Game)"; xcodebuild -version; echo "runtime: $RUNTIME"; echo "macOS $(sw_vers -productVersion), $(uname -m), shared Mac mini"; } | tee "$OUT/logs/machine.txt"

say "project"; xcodegen generate || exit 1
BUILD=(-project SpikyNeighbors.xcodeproj -configuration Debug -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$PACKAGES_DIR" CODE_SIGNING_ALLOWED=NO)
if [ "$PART" = tests ]; then
  xcodebuild test "${BUILD[@]}" -scheme SpikyNeighbors -destination "id=$SIMULATOR_ID" 2>&1 | tee "$OUT/logs/tests.txt"
  exit "${PIPESTATUS[0]}"
fi
say "build"
xcodebuild build-for-testing "${BUILD[@]}" -scheme Review -destination "id=$SIMULATOR_ID" 2>&1 | tee "$OUT/logs/build.txt"
[ "${PIPESTATUS[0]}" = 0 ] || { say "build failed"; exit 1; }
APP="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/SpikyNeighbors.app"

U=""
for type in iPhone-16e iPhone-17e iPhone-14 iPhone-13; do
  U=$(xcrun simctl create "SN-390-$$" "com.apple.CoreSimulator.SimDeviceType.$type" "$RUNTIME" 2>/dev/null) && { echo "390 x 844: $type $RUNTIME" >> "$OUT/logs/machine.txt"; break; }
done
[ -n "$U" ] || { say "no 390 x 844 simulator"; exit 1; }
SIMS+=("$U")
xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b > /dev/null
xcrun simctl install "$U" "$APP"
xcrun simctl status_bar "$U" override --time 9:41 --batteryState charged --batteryLevel 100 >/dev/null 2>&1
xcrun simctl spawn "$U" log stream --style compact --level info --predicate 'process == "SpikyNeighbors" AND (subsystem BEGINSWITH "lv.spikyneighbors" OR messageType == error OR messageType == fault)' > "$R/console.txt" 2>&1 & LOG=$!
mkdir -p "$OUT/raw"
bash Scripts/review-host.sh "$U" "$APP" "$OUT/raw" > "$OUT/logs/host.txt" 2>&1 & HOST=$!
say "simulator ready"

BAD=0
play() { # class, tests...
  local class=$1; shift
  for t in "$@"; do
    say "$t"
    local code=0 try
    for try in 1 2 3; do
      perl -e 'alarm shift; exec @ARGV' 1500 xcodebuild test-without-building "${BUILD[@]}" -scheme Review -destination "id=$U" \
        -parallel-testing-enabled NO -only-testing:"ReviewUITests/$class/$t" > "$OUT/logs/uitest-$t.txt" 2>&1
      code=$?
      grep -qE "Test Case .* started" "$OUT/logs/uitest-$t.txt" && break
      # A fresh simulator may not know the test app yet ("Unknown application display identifier").
      [ $try = 3 ] && break
      say "$t did not start (try $try), again in 20 s"; sleep 20
    done
    grep -E "REVIEW|Test Case|error:" "$OUT/logs/uitest-$t.txt" | tail -60
    [ $code = 0 ] || { BAD=$((BAD + 1)); say "$t ended with $code"; }
    # The first video is the check of everything else: without a win on level 3 the rest would only waste time.
    if [ "$t" = test01FirstStart ] && ! grep -q "win panel (level 3)" "$OUT/logs/uitest-$t.txt"; then say "first video did not reach the end, stopping"; BAD=99; return; fi
    # A test that died leaves its recording running.
    pkill -INT -f "simctl io $U recordVideo" 2>/dev/null; rm -f "$R/cmd"
  done
}
case "$PART" in
  smoke)
    xcrun simctl launch "$U" $ID -preview -shot home > /dev/null
    mkdir -p "$OUT/screens"
    for s in 8 25; do sleep $((s == 8 ? 8 : 17)); xcrun simctl io "$U" screenshot --type=png "$OUT/screens/smoke-home-${s}s.png" >/dev/null 2>&1; done
    play ReviewBugs testB008TwoHeartsForOneDoubleTap ;;
  videos-a) play ReviewVideos test01FirstStart test02AdsLevels4To8 test03NewRules test04HardLevel test05FailAndRevive ;;
  videos-b) play ReviewVideos test06Modes test07AllMenus test08Stress test09Performance ;;
  clips-a) play ReviewBugs testB001CoinsTapLosesTheWin testB002QuitDuringCelebration testB003PreferNoAdsRestartsTheLevel testB004DailyAfterMidnight testB005QuickRunLostOnHome testB006AdInsideTheNextLevel testB008TwoHeartsForOneDoubleTap testB009PauseEscapesTheLoss
    play ReviewVideos test07AllMenus ;;
  clips-b) play ReviewBugs testB009PauseEscapesTheLoss testB010NeighborTap testB011OtherBoardDeletesTheOpenOne testB012ShopLosesTheHint testB013KeepGoingTwice testB014DoneForTodayTomorrow testB015MessageOutOfSight testZ1DoublePayment testZ2LessMotion testZ3RefuseConsent ;;
  extra) play ReviewBugs $(awk 'NR==1{$1="";print}' ../.github/mac-part.txt) ;;
  *) say "unknown part $PART"; exit 1 ;;
esac

say "pack"
touch "$R/quit"; wait "$HOST" 2>/dev/null; HOST=""
mkdir -p "$OUT/video"
for f in "$OUT"/raw/video/*.mov; do
  [ -f "$f" ] || continue
  n=$(basename "$f" .mov)
  ffmpeg -y -loglevel error -i "$f" -vf "scale=720:-2,fps=30" -c:v libx264 -preset medium -crf 27 -pix_fmt yuv420p -movflags +faststart -an "$OUT/video/$n.mp4"
  echo "$n source: $(ffprobe -v error -select_streams v -show_entries stream=width,height,nb_frames:format=duration -of csv=p=0 "$f" | tr '\n' ' ') mp4: $(ffprobe -v error -show_entries format=duration,size -of csv=p=0 "$OUT/video/$n.mp4")" >> "$OUT/logs/video-facts.txt"
done
cp "$OUT"/raw/video/*.txt "$OUT/video/" 2>/dev/null
[ -d "$OUT/raw/screens" ] && { mkdir -p "$OUT/screens"; cp "$OUT"/raw/screens/*.png "$OUT/screens/" 2>/dev/null; }
[ -d "$OUT/raw/perf" ] && cp -r "$OUT/raw/perf" "$OUT/perf"
cp "$OUT/raw/results.txt" "$OUT/logs/results.txt" 2>/dev/null
cp "$R/console.txt" "$OUT/logs/console.txt" 2>/dev/null
mkdir -p "$OUT/logs/crashes"
find ~/Library/Logs/DiagnosticReports -name 'SpikyNeighbors*' -newer "$OUT/logs/machine.txt" -exec cp {} "$OUT/logs/crashes/" \; 2>/dev/null
echo "crash reports: $(ls "$OUT/logs/crashes" | wc -l)"
say "done, $BAD tests ended badly"
[ "$BAD" = 0 ]
