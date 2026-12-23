#!/bin/bash
# Usage: Scripts/tour.sh "<simulator name>" <output folder> [-short]
# Starts the Debug app with -preview -tour and photographs every stop. See Game/App/ScreenTour.swift.
set -u
DEV="$1"; OUT="$2"; APP=lv.spikyneighbors.app
mkdir -p "$OUT"
DATA=$(xcrun simctl get_app_container "$DEV" $APP data)
NOW="$DATA/Documents/tour/now.txt"
rm -rf "$DATA/Documents/tour"
xcrun simctl terminate "$DEV" $APP 2>/dev/null || true
xcrun simctl launch "$DEV" $APP -preview -tour ${3:-} || exit 1
IDLE=0; COUNT=0
while [ $IDLE -lt 600 ]; do            # 600 x 0.2 s without a new stop: the app hangs or crashed
  if [ -s "$NOW" ]; then
    NAME=$(cat "$NOW")
    [ "$NAME" = "END" ] && { echo "Tour finished, $COUNT pictures"; break; }
    xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/$NAME.jpg" > /dev/null 2>&1
    COUNT=$((COUNT + 1)); IDLE=0
    cp "$DATA/Documents/tour/log.txt" "$OUT/log.txt" 2>/dev/null   # kept even when the step runs out of time
    rm -f "$NOW"
  else
    IDLE=$((IDLE + 1)); sleep 0.2
  fi
done
cp "$DATA/Documents/tour/log.txt" "$OUT/log.txt" 2>/dev/null
cat "$OUT/log.txt" 2>/dev/null
if [ $IDLE -ge 600 ]; then
  echo "::warning::Tour stopped after $COUNT pictures on $DEV"
  xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/zz_stopped_here.jpg" > /dev/null 2>&1
fi
grep "^FAIL" "$OUT/log.txt" 2>/dev/null | sed 's/^/::warning::Tour /'
exit 0
