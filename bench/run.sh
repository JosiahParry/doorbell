#!/usr/bin/env sh
# Compare doorbell and httpuv with oha (cargo install oha).
#   sh bench/run.sh [requests] [concurrency]
# RUNS=3 repeats each throughput measurement and reports the median.
set -eu

N="${1:-20000}"
C="${2:-32}"
PORT="${PORT:-18765}"
DOORBELL_SOURCE="$(Rscript bench/build.R)"
export DOORBELL_SOURCE
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
head -c 10240 /dev/zero > "$TMP/body.bin"
URL="http://127.0.0.1:$PORT"

wait_for_port() {
  i=0
  until curl -s -o /dev/null "$URL/"; do
    i=$((i + 1))
    [ "$i" -gt 100 ] && { echo "server did not start" >&2; return 1; }
    sleep 0.1
  done
}

# The median of RUNS measurements (default 1).
rps() {
  r=0
  while [ $r -lt "${RUNS:-1}" ]; do
    oha --no-tui -n "$N" -c "$C" "$@" | awk '/Requests\/sec:/ {printf "%.0f\n", $2}'
    r=$((r + 1))
  done | sort -n | awk '{v[NR] = $1} END {printf "%s", v[int((NR + 1) / 2)]}'
}

# Median latency in microseconds over one connection.
p50() {
  oha --no-tui -n 2000 -c 1 "$@" | awk '/50.00% in/ {m = ($4 == "ms") ? 1000 : ($4 == "s") ? 1e6 : 1; printf "%.0f", $3 * m}'
}

printf "%-7s %-8s %8s %8s %8s %8s %8s %8s %8s %9s\n" \
  impl mode hello header big10k post10k json static fixed "p50(us)"
for impl in ${IMPLS:-httpuv doorbell}; do
  for mode in service later; do
    Rscript bench/server.R "$impl" "$PORT" "$mode" 2>/dev/null &
    pid=$!
    wait_for_port
    rps "$URL/" > /dev/null
    hello=$(rps "$URL/")
    header=$(rps -H "User-Agent: bench" "$URL/header")
    big=$(rps "$URL/big")
    post=$(rps -m POST -D "$TMP/body.bin" "$URL/echo")
    json=$(rps "$URL/json")
    static=$(rps "$URL/static/index.html")
    fixed=$(rps "$URL/fixed")
    lat=$(p50 "$URL/")
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    printf "%-7s %-8s %8s %8s %8s %8s %8s %8s %8s %9s\n" \
      "$impl" "$mode" "$hello" "$header" "$big" "$post" "$json" "$static" "$fixed" "$lat"
  done
done
