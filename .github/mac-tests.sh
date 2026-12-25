#!/bin/bash
# Review recordings on the owner's Mac mini. The part to run is the first word of .github/mac-part.txt:
#   tests | screens | start | videos-a | videos-b | clips-a | clips-b | retest | extra <tests>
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
  git worktree remove --force "$R/old" 2>/dev/null
  rm -rf "$R" "$OUT/raw"
  find "$OUT" -type f \( -name '*.txt' -o -name '*.csv' \) -exec sed -i '' "s#$HOME#~#g" {} \; 2>/dev/null
}
trap cleanup EXIT
rm -rf "$R"; mkdir -p "$R/video"

RUNTIME=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x.get('isAvailable') and x.get('platform')=='iOS']; r.sort(key=lambda x:[int(p) for p in x['version'].split('.')]); print(r[-1]['identifier'])")
{ echo "part: $PART"; echo "commit: $(git rev-parse HEAD)"; echo "game sources: $(git rev-parse HEAD:app/Game)"; xcodebuild -version; echo "runtime: $RUNTIME"; echo "macOS $(sw_vers -productVersion), $(uname -m), shared Mac mini"; } | tee "$OUT/logs/machine.txt"

say "project"; xcodegen generate || exit 1
BUILD=(-project SpikyNeighbors.xcodeproj -configuration Debug -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$PACKAGES_DIR" CODE_SIGNING_ALLOWED=NO)
release() {
  # What the owner gets: the Release build starts, plays, and ignores the test switches (R01-20).
  xcodebuild build -project SpikyNeighbors.xcodeproj -configuration Release -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$PACKAGES_DIR" \
    CODE_SIGNING_ALLOWED=NO ALLOW_TEST_ADS=YES -scheme SpikyNeighbors -destination "generic/platform=iOS Simulator" 2>&1 | tail -40 | tee "$OUT/logs/release-build.txt"
  [ "${PIPESTATUS[0]}" = 0 ] || return 1
  local id P s
  id=$(xcrun simctl create "SN-release-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-16e "$RUNTIME") || return 1
  SIMS+=("$id"); mkdir -p "$OUT/screens"
  xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" -b > /dev/null
  xcrun simctl install "$id" "$DERIVED_DATA/Build/Products/Release-iphonesimulator/SpikyNeighbors.app"
  P=$(xcrun simctl launch "$id" $ID -preview -play 5 -reviewstart 40 | awk '{print $2}')
  for s in 3 6 20; do sleep $((s == 20 ? 14 : 3)); xcrun simctl io "$id" screenshot --type=png "$OUT/screens/release-${s}s.png" > /dev/null 2>&1; done
  ps -p "$P" > /dev/null && say "still running after 20 s" || { say "the Release build is gone"; return 1; }
}
if [ "$PART" = release ]; then release; exit $?; fi
if [ "$PART" = tests ]; then
  xcodebuild test "${BUILD[@]}" -scheme SpikyNeighbors -destination "id=$SIMULATOR_ID" 2>&1 | tee "$OUT/logs/tests.txt"
  exit "${PIPESTATUS[0]}"
fi
say "build"
xcodebuild build-for-testing "${BUILD[@]}" -scheme Review -destination "id=$SIMULATOR_ID" 2>&1 | tee "$OUT/logs/build.txt"
[ "${PIPESTATUS[0]}" = 0 ] || { say "build failed"; exit 1; }
APP="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/SpikyNeighbors.app"

# The app of round R01 (9883c9c), to update from and to compare with.
build_old() {
  say "build of round R01"
  git fetch -q --depth 1 origin 9883c9c132fea8864c165b7b75a6303ae10bbe44 && git worktree add -q --detach "$R/old" FETCH_HEAD || return 1
  (cd "$R/old/app" && xcodegen generate > /dev/null && xcodebuild build -project SpikyNeighbors.xcodeproj -configuration Debug -derivedDataPath "$R/old-data" \
    -clonedSourcePackagesDirPath "$PACKAGES_DIR" CODE_SIGNING_ALLOWED=NO -scheme SpikyNeighbors -destination "id=$SIMULATOR_ID" 2>&1 | tail -5) | tee "$OUT/logs/build-old.txt"
  cp -R "$R/old-data/Build/Products/Debug-iphonesimulator/SpikyNeighbors.app" "$R/old.app"
}
make_sim() { # name, device types...
  local name=$1 id type; shift
  for type in "$@"; do
    id=$(xcrun simctl create "$name-$$" "com.apple.CoreSimulator.SimDeviceType.$type" "$RUNTIME" 2>/dev/null) && { echo "$name: $type" >> "$OUT/logs/machine.txt"; echo "$id"; return; }
  done
}
if [ "$PART" = screens ]; then
  A=$(make_sim SN-390 iPhone-16e iPhone-17e iPhone-14); B=$(make_sim SN-375 iPhone-SE-3rd-generation); C=$(make_sim SN-440 iPhone-17-Pro-Max iPhone-16-Pro-Max)
  SIMS+=("$A" "$B" "$C")
  shoot_all() { # id, width, sets...
    local id=$1 w=$2 set; shift 2
    [ -n "$id" ] || { echo "no simulator for $w"; return; }
    xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" -b > /dev/null; sleep 20
    for set in "$@"; do
      [ "$set" = bigtext ] && xcrun simctl ui "$id" content_size accessibility-extra-large
      bash Scripts/review-tour.sh "$id" "$APP" "$OUT/screens/$w" "$set"
    done
    # The first pictures after a tap on the icon.
    xcrun simctl ui "$id" content_size large
    xcrun simctl terminate "$id" $ID; xcrun simctl uninstall "$id" $ID; xcrun simctl install "$id" "$APP"
    xcrun simctl launch "$id" $ID > /dev/null &
    for i in 1 2 3 4 5 6 7 8; do xcrun simctl io "$id" screenshot --type=png "$OUT/screens/$w/launch-$i.png" > /dev/null 2>&1; done
    xcrun simctl shutdown "$id"
  }
  shoot_all "$A" 390 main levels states bigtext & P1=$!
  (shoot_all "$B" 375 key bigtext; shoot_all "$C" 440 key) & P2=$!
  wait $P1 $P2
  find "$OUT/screens" -name '*.png' | wc -l
  grep -hiE "FAIL|stopped" "$OUT"/screens/log-*.txt
  say "done"; exit 0
fi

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

if [ "$PART" = retest ] || [ "$PART" = start ] || [ "$PART" = hang ] || [ "$PART" = r3all ]; then build_old || say "no old build"; fi
if [ "$PART" = start ]; then
  # Cold starts, old and new in turn on the same machine: seconds from the start of the process to Home.
  for round in 1 2 3 4 5 6; do
    for which in old new; do
      [ $which = old ] && A="$R/old.app" || A="$APP"
      xcrun simctl terminate "$U" $ID 2>/dev/null; xcrun simctl uninstall "$U" $ID; xcrun simctl install "$U" "$A"
      xcrun simctl launch "$U" $ID -reviewstart 40 > /dev/null; sleep 8; xcrun simctl terminate "$U" $ID; sleep 2
      xcrun simctl launch "$U" $ID -reviewprobe > /dev/null; sleep 10
      F="$(xcrun simctl get_app_container "$U" $ID data)/Documents/review-perf.csv"
      echo "$round $which $(grep OPENED "$F" | tr '\n' ' ')" | tee -a "$OUT/logs/start-times.txt"
      cp "$F" "$OUT/logs/start-$which-$round.csv"
    done
  done
  cp "$R/console.txt" "$OUT/logs/console.txt"; say "done"; exit 0
fi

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
# Starts while iOS's notification service stands still, old build (R01) and this one: is the main thread waiting for it?
hang() {
  local which k p file d
  services() { xcrun simctl spawn "$U" launchctl list | awk 'tolower($3) ~ /usernotif/ && $1 ~ /^[0-9]+$/ {print $1}'; }
  mkdir -p "$OUT/logs/samples" "$OUT/screens"
  for which in old new; do
    xcrun simctl terminate "$U" $ID 2>/dev/null
    [ $which = old ] && xcrun simctl install "$U" "$R/old.app" || xcrun simctl install "$U" "$APP"
    for k in normal frozen1 frozen2; do
      xcrun simctl terminate "$U" $ID 2>/dev/null; sleep 1
      [ $k = frozen1 ] && for d in $(services); do kill -STOP "$d"; done
      p=$(xcrun simctl launch "$U" $ID | awk '{print $2}'); sleep 9
      file="$OUT/logs/samples/hang-$which-$k.txt"
      sample "$p" 1 -file "$file" > /dev/null 2>&1
      xcrun simctl io "$U" screenshot --type=png "$OUT/screens/hang-$which-$k.png" > /dev/null 2>&1
      d=$(awk '/^Call graph/{on=1;next} on&&/^    [0-9]+ Thread_/{n++} n>1{exit} on' "$file" | grep -c -iE 'UNUserNotification|removePending')
      echo "RESULT hang $which $k: main thread in the notification service: $d" | tee -a "$OUT/logs/hang.txt"
      [ $which = new ] && [ "$d" != 0 ] && BAD=$((BAD + 1))
    done
    for d in $(services); do kill -CONT "$d"; done; sleep 2
  done
  xcrun simctl terminate "$U" $ID 2>/dev/null
}
# After everything else: it builds the app again, without the shop tests inside.
unit() {
  xcodebuild test "${BUILD[@]}" -scheme SpikyNeighbors -destination "id=$SIMULATOR_ID" > "$OUT/logs/tests.txt" 2>&1 || BAD=$((BAD + 1))
}
store() {
  # The first start on a new simulator fetches Apple's test certificate; until the next start no purchase counts as genuine.
  local t code
  for t in StoreTests/testWarmUp ""; do
    say "store ${t:-all}"
    perl -e 'alarm shift; exec @ARGV' 600 xcodebuild test-without-building "${BUILD[@]}" -scheme Review -destination "id=$U" \
      -parallel-testing-enabled NO -only-testing:"SpikyStoreTests${t:+/$t}" > "$OUT/logs/store${t:+-warmup}.txt" 2>&1
    code=$?
  done
  grep -E "Test Case|error:" "$OUT/logs/store.txt" | tee "$OUT/logs/store-results.txt"
  [ $code = 0 ] || BAD=$((BAD + 1))
}
case "$PART" in
  smoke)
    xcrun simctl launch "$U" $ID -preview -shot home > /dev/null
    mkdir -p "$OUT/screens"
    for s in 8 25; do sleep $((s == 8 ? 8 : 17)); xcrun simctl io "$U" screenshot --type=png "$OUT/screens/smoke-home-${s}s.png" >/dev/null 2>&1; done
    play ReviewBugs testB008TwoHeartsForOneDoubleTap ;;
  videos-a) play ReviewVideos test01FirstStart test02AdsLevels4To8 test03NewRules test04HardLevel test05FailAndRevive ;;
  videos-b) play ReviewVideos test06Modes test07AllMenus test08Stress test09Performance ;;
  retest) play ReviewBugs testR01CoinsTenTimes testR02PauseTenTimes testR03KillFiveTimes testR04ThreeOpenBoards testR05UpdateFromTheOldBuild testR06NoAdAfterTheExtraHeart testR07DoubleTapsOnPaidButtons testR08SniffLeftHalfWay ;;
  clips-a) play ReviewBugs testB003PreferNoAdsRestartsTheLevel testB004DailyAfterMidnight testB005QuickRunLostOnHome testB006AdInsideTheNextLevel testB008TwoHeartsForOneDoubleTap testB009PauseEscapesTheLoss
    play ReviewVideos test07AllMenus ;;
  clips-b) play ReviewBugs testB010NeighborTap testB011OtherBoardDeletesTheOpenOne testB012ShopLosesTheHint testB013KeepGoingTwice testB014DoneForTodayTomorrow testB015MessageOutOfSight testZ1DoublePayment testZ2LessMotion testZ3RefuseConsent ;;
  hang) hang ;;
  store) store ;;
  r3all) hang; store
    play ReviewR03 testC1ConsentFormNeverArrives testA1AdWhenComingBack testA2Rating testA3AdsThatRanOut testB1SniffUnderPause testB2Fog testB3LastHeartThenWin testB4OneGarden
    release || BAD=$((BAD + 1)) ;;
  final) # the version for TestFlight: unit tests, shop, the ad rounds, revive, and the Release build
    store
    play ReviewVideos test02AdsLevels4To8 test05FailAndRevive test08Stress
    play ReviewR03 testA1AdWhenComingBack testH3FirstAdsAfterTheDailyGarden
    unit; release || BAD=$((BAD + 1)) ;;
  final2) store; play ReviewR03 testA1AdWhenComingBack; unit ;;
  r3b) play ReviewR03 testB1SniffUnderPause testC1ConsentFormNeverArrives testA3AdsThatRanOut testA1AdWhenComingBack
    play ReviewVideos test07AllMenus ;;
  second) # the second look of 25 December: windows without an answer, no pictures, and the ad rounds again
    store
    play ReviewR03 testS1NoPicturesUnderTheWinPanel testS2WindowsThatNeverAnswer testS3BoardIsDrawnAfterPause testB1SniffUnderPause testC1ConsentFormNeverArrives testA1AdWhenComingBack testH3FirstAdsAfterTheDailyGarden
    play ReviewVideos test02AdsLevels4To8 test05FailAndRevive test08Stress
    unit; release || BAD=$((BAD + 1)) ;;
  ads) store; play ReviewBugs testR15EveryFifthLevel; unit ;;
  r3) play ReviewR03 $(awk 'NR==1{$1="";print}' ../.github/mac-part.txt) ;;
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
