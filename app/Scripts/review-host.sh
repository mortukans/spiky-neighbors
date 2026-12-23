#!/bin/bash
# Usage: Scripts/review-host.sh <simulator id> <SpikyNeighbors.app> <output folder>
# Runs on the Mac next to `xcodebuild test`. ReviewUITests asks for things a test cannot do itself.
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
      pull) cp "$(xcrun simctl get_app_container "$UDID" $ID data)/Documents/review-perf.csv" "$OUT/perf/$ARG" ;;
      offline)
        { for net in 17.0.0.0/8 142.250.0.0/15 172.217.0.0/16 216.58.192.0/19 172.253.0.0/16 74.125.0.0/16 64.233.160.0/19 \
                     108.177.0.0/17 173.194.0.0/16 209.85.128.0/17 192.178.0.0/15 142.251.0.0/16; do
            echo "block return out quick proto { tcp udp } from any to $net"; done
          echo "block return out quick inet6 proto tcp from any to 2001:4860::/32"; echo "block return out quick inet6 proto tcp from any to 2607:f8b0::/32"; } | sudo pfctl -ef - ;;
      online) sudo pfctl -d ;;
    esac
    touch "$R/done-$N"
  fi
  sleep 0.05
done
[ -n "$REC" ] && kill -INT "$REC"
cp "$R"/video/*.txt "$OUT/video/" 2>/dev/null
cp "$R/results.txt" "$OUT/" 2>/dev/null
exit 0
