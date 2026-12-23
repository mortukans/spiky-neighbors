#!/bin/bash
# Usage: Scripts/review-tour.sh <simulator id> <SpikyNeighbors.app> <output folder> <main|levels|states|key|bigtext>
# PNG straight from the simulator, one for every stop of Game/App/ReviewTour.swift.
UDID="$1"; APPFILE="$2"; OUT="$3"; SET="$4"; ID=lv.spikyneighbors.app
mkdir -p "$OUT"
xcrun simctl terminate "$UDID" $ID 2>/dev/null
xcrun simctl install "$UDID" "$APPFILE"
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 2>/dev/null
DATA=$(xcrun simctl get_app_container "$UDID" $ID data); NOW="$DATA/Documents/tour/now.txt"
rm -rf "$DATA/Documents/tour"
xcrun simctl launch "$UDID" $ID -preview -tour -reviewset "$SET" || exit 1
IDLE=0; COUNT=0
while [ $IDLE -lt 1200 ]; do
  if [ -s "$NOW" ]; then
    NAME=$(cat "$NOW")
    [ "$NAME" = "END" ] && break
    for _ in 1 2 3 4; do
      xcrun simctl io "$UDID" screenshot --type=png "$OUT/$NAME.png" >/dev/null 2>&1
      [ -s "$OUT/$NAME.png" ] && break; sleep 1
    done
    [ -s "$OUT/$NAME.png" ] && COUNT=$((COUNT + 1)) || echo "::warning::no picture $NAME"
    IDLE=0; rm -f "$NOW"
  else
    IDLE=$((IDLE + 1)); sleep 0.1
  fi
done
echo "$SET: $COUNT pictures"
cat "$DATA/Documents/tour/log.txt" | tee "$OUT/../log-$(basename "$OUT")-$SET.txt"
[ $IDLE -ge 1200 ] && { echo "::warning::$SET stopped early"; xcrun simctl io "$UDID" screenshot --type=png "$OUT/zz_${SET}_stopped_here.png"; }
exit 0
