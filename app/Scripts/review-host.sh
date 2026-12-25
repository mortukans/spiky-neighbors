#!/bin/bash
# Usage: Scripts/review-host.sh <simulator id> <SpikyNeighbors.app> <output folder>
# Starts nothing that needs sudo. Runs on the Mac next to `xcodebuild test`. ReviewUITests asks for things a test cannot do itself.
UDID="$1"; APPFILE="$2"; OUT="$3"; R=/tmp/sn-review; ID=lv.spikyneighbors.app
mkdir -p "$R/video" "$OUT/video" "$OUT/screens" "$OUT/perf"
REC=""
while [ ! -f "$R/quit" ]; do
  if [ -f "$R/cmd" ]; then
    read -r N VERB ARG < "$R/cmd"; rm -f "$R/cmd"
    case "$VERB" in
      rec)
        xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/video/$ARG.mov" 2> "$R/rec.log" & REC=$!
        for _ in $(seq 1 150); do grep -q "Recording started" "$R/rec.log" && break; sleep 0.1; done ;;
      stop) [ -n "$REC" ] && { kill -INT "$REC"; wait "$REC"; REC=""; } ;;
      shot) for _ in 1 2 3; do xcrun simctl io "$UDID" screenshot --type=png "$OUT/screens/$ARG.png" >/dev/null 2>&1; [ -s "$OUT/screens/$ARG.png" ] && break; done ;;
      reinstall) xcrun simctl terminate "$UDID" $ID 2>/dev/null; xcrun simctl uninstall "$UDID" $ID; xcrun simctl install "$UDID" "$APPFILE" ;;
      # The build of round R01, and this build installed over it.
      old) xcrun simctl terminate "$UDID" $ID 2>/dev/null; xcrun simctl uninstall "$UDID" $ID; xcrun simctl install "$UDID" "$R/old.app" ;;
      new) xcrun simctl terminate "$UDID" $ID 2>/dev/null; xcrun simctl install "$UDID" "$APPFILE" ;;
      pull) cp "$(xcrun simctl get_app_container "$UDID" $ID data)/Documents/review-perf.csv" "$OUT/perf/$ARG" ;;
      # iOS's notification service stands still (only in this simulator), and what the main thread of the app does then.
      freeze|thaw)
        S=STOP; [ "$VERB" = thaw ] && S=CONT
        for p in $(xcrun simctl spawn "$UDID" launchctl list | awk 'tolower($3) ~ /usernotif/ && $1 ~ /^[0-9]+$/ {print $1}'); do kill -$S "$p" && echo "$VERB $p $(ps -o comm= -p "$p")"; done ;;
      sample)
        mkdir -p "$OUT/../logs/samples"
        p=$(xcrun simctl spawn "$UDID" launchctl list | awk '/UIKitApplication:lv.spikyneighbors.app\[/ && $1 ~ /^[0-9]+$/ {print $1; exit}')
        sample "$p" 1 -file "$OUT/../logs/samples/$ARG.txt" >/dev/null 2>&1 || echo "no sample of $p" ;;
      offline|online) echo "$VERB: not done, it needs the firewall of the Mac" ;;
    esac
    touch "$R/done-$N"
  fi
  sleep 0.05
done
[ -n "$REC" ] && kill -INT "$REC"
cp "$R"/video/*.txt "$OUT/video/" 2>/dev/null
cp "$R/results.txt" "$OUT/" 2>/dev/null
exit 0
