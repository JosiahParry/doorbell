#!/usr/bin/env sh
# Stress tests against the router bench app (needs oha and curl).
#   sh bench/stress.sh
set -u

PORT="${PORT:-18900}"
DOORBELL_SOURCE="$(Rscript bench/build.R)"
export DOORBELL_SOURCE
URL="http://127.0.0.1:$PORT"
TMP="$(mktemp -d)"
trap 'pkill -f "server.R --args router $PORT" 2>/dev/null; rm -rf "$TMP"' EXIT

Rscript bench/server.R router "$PORT" service >/dev/null 2>&1 &
until curl -s -o /dev/null "$URL/"; do sleep 0.2; done
PID=$(pgrep -f "server.R --args router $PORT" | head -1)

rss() { ps -o rss= -p "$PID" | awk '{printf "%.1f MB", $1 / 1024}'; }
summary() {
  awk '
    /Success rate:/ {s = $3}
    /Requests\/sec:/ {r = $2}
    /99.00% in/ {p = $3 " " $4}
    /\[[0-9]+\] [0-9]+ responses/ {codes = codes " " $1 "x" $2}
    /Error distribution/ {err = 1}
    END {printf "success %s  %.0f req/s  p99 %s %s\n", s, r, p, codes}
  '
}

echo "== baseline RSS: $(rss)"

echo "== 1000 concurrent keep-alive connections, R handler"
oha --no-tui -z 10s -c 1000 "$URL/" | summary

echo "== 1000 concurrent keep-alive connections, fixed route"
oha --no-tui -z 10s -c 1000 "$URL/fixed" | summary


echo "== 50 MB uploads, 4 at a time"
head -c 52428800 /dev/zero > "$TMP/50mb.bin"
oha --no-tui -n 20 -c 4 -m POST -D "$TMP/50mb.bin" "$URL/echo" | summary
echo "   echoed length: $(curl -s --data-binary @"$TMP/50mb.bin" "$URL/echo")"
echo "   RSS after uploads: $(rss)"

echo "== SSE fan-out: 500 subscribers, 200 events"
i=0
while [ $i -lt 500 ]; do
  curl -s -N "$URL/news" > "$TMP/sub_$i.txt" &
  i=$((i + 1))
done
sleep 3
oha --no-tui -n 200 -c 1 -m POST -d "event payload" "$URL/publish" | summary
sleep 2
pkill -f "curl -s -N $URL/news"; sleep 1
total=$(cat "$TMP"/sub_*.txt | grep -c "^data: event payload")
echo "   events delivered: $total of $((500 * 200))"

echo "== soak: 1,000,000 requests, 64 connections"
before=$(rss)
oha --no-tui -n 1000000 -c 64 "$URL/" | summary
echo "   RSS before: $before  after: $(rss)"

# Last, because every request leaves a client port in TIME_WAIT for ~30 s:
# more than ~16k of them exhausts the client's ports and breaks later tests.
echo "== new connection per request (no keep-alive), 64 at a time, 12,000 requests"
oha --no-tui -n 12000 -c 64 --disable-keepalive "$URL/" | summary
