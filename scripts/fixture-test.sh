#!/bin/zsh
# Drives Chrome through the local chat fixture, selecting a known element each time, and checks
# that notchy-probe returns exactly that text. Requires Accessibility permission for the app
# running this script (Terminal, iTerm, VS Code…). Opens one Chrome tab per case.
#
#   scripts/fixture-test.sh [repeats]     default 2 → 22 captures

set -u
cd "${0:A:h}/.."

REPEATS=${1:-2}
PORT=8765
OUT=.build/fixture-results
PROBE=.build/debug/notchy-probe
CASES=(m1p m2p1 m2p2 m4code m5h m5li m6p m8p m10p m12p none)

swift build --product notchy-probe >/dev/null || exit 1
mkdir -p "$OUT"
rm -f "$OUT"/*(N)

python3 -I -m http.server "$PORT" --bind 127.0.0.1 --directory Fixtures >/dev/null 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
sleep 0.5

front_is_chrome() {
  lsappinfo info -only bundleid "$(lsappinfo front)" | grep -q '"com.google.Chrome"'
}

# Launch Chrome up front: opening a URL while Chrome is still starting fails with -1712.
open -a "Google Chrome"
for _ in {1..20}; do front_is_chrome && break; sleep 0.5; done
sleep 2

# pass: exact match. fail: the probe got it wrong while Chrome was verifiably frontmost on the
# right tab. harness: the script couldn't set the scene (Chrome not frontmost, or a stale tab),
# which says nothing about the probe.
pass=0; fail=0; harness=0
for round in $(seq 1 "$REPEATS"); do
  for id in $CASES; do
    query=""; [[ $id != none ]] && query="?select=$id"
    log="$OUT/$id-$round.log"
    open -a "Google Chrome" "http://127.0.0.1:$PORT/chat-fixture.html$query"
    for _ in {1..10}; do front_is_chrome && break; sleep 0.5; done
    sleep 1.5
    if ! front_is_chrome; then
      harness=$((harness + 1)); echo "· $id (round $round): Chrome did not come to the front — skipped"; continue
    fi

    $PROBE capture --delay 0 --include-text \
      --expect-selection-file "Fixtures/expected/$id.txt" \
      --json "$OUT/$id-$round.json" > "$log" 2>&1
    code=$?

    if [[ $code == 2 ]]; then
      harness=$((harness + 1)); echo "· $id (round $round): another app took focus before capture; probe correctly refused — skipped"; continue
    fi
    url_line=$(grep '^URL' "$log")
    if [[ $id != none && $url_line != *"select=$id "* ]] || [[ $id == none && $url_line == *"select="* ]]; then
      harness=$((harness + 1)); echo "· $id (round $round): captured a different tab (${url_line#URL }) — skipped"; continue
    fi
    case $code in
      0) pass=$((pass + 1)); echo "✓ $id (round $round)" ;;
      3) echo "✗ Accessibility not granted to this terminal — see README"; exit 3 ;;
      *) fail=$((fail + 1)); echo "✗ $id (round $round): exit $code — see $log" ;;
    esac
  done
done

total=$((pass + fail))
echo "\nSelection cases: $pass/$total exact normalised matches, $fail probe failures, $harness skipped (scene not set up)"
echo "Don't touch the keyboard or mouse during a run: switching apps causes skips."

python3 -I - "$OUT" <<'EOF'
import json, pathlib, statistics, sys
reports = [json.loads(p.read_text()) for p in sorted(pathlib.Path(sys.argv[1]).glob("*.json"))]
if not reports: sys.exit()
r = reports[0]
print(f"Web AX activation: {r['activation']['method'] if r.get('activation') else 'n/a'}; URL source: {r['snapshot']['urlSource']}")
strategies = {}
for rep in reports:
    s = (rep.get("selection") or {}).get("strategy") or "none"
    strategies[s] = strategies.get(s, 0) + 1
print("Selection strategies:", strategies)
w = [rep["windowText"] for rep in reports if rep.get("windowText")]
if w:
    print(f"Window text: spans {w[0]['spanCount']} ({w[0]['onScreenSpanCount']} on screen), "
          f"nodes {w[0]['nodesVisited']}, depth {w[0]['maxDepthSeen']}, stop {w[0]['stopReason']}, landmarks {w[0]['landmarkCounts']}")
    print(f"Window traversal ms: median {statistics.median(x['durationMs'] for x in w):.0f}, max {max(x['durationMs'] for x in w):.0f}")
print(f"Total capture ms: median {statistics.median(x['totalMs'] for x in reports):.0f}, max {max(x['totalMs'] for x in reports):.0f}")
EOF

[[ $fail -eq 0 && $pass -gt 0 ]]
