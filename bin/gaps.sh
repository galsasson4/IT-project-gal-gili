#!/bin/bash
# gaps.sh - lists the samples that should be in raw/ but are missing.
# collect.sh runs from cron on the course server every 2 hours, at even UTC hours
# (00, 02, ..., 22 - see SOURCE.md and README). So from the first sample on the server
# until now, there should be one file raw/YYYY-MM-DD/HH00.json for every even hour.
# It also lists the Apple samples that are missing: Apple is due at 00/06/12/18 UTC, and
# if that run failed, the run 2 hours later tries again.
# No parameters. Prints the missing date+hour (UTC), one per line, or "no gaps".
set -euo pipefail

cd "$(dirname "$0")/.."            # the project folder (this script lives in bin/)

STEP=$((2 * 60 * 60))              # every 2 hours, like the cron line
SERVER_START_DAY="2026-12-01"      # cron on the course server started on 1.12.2026

# The first expected run: the first file on the server, rounded down to its even hour
# (manual samples from before the server, like raw/2026-11-20/1336.json, don't count).
FIRST=$(ls raw/*/*.json 2>/dev/null | awk -F/ -v d="$SERVER_START_DAY" '$2 >= d' | sort | head -1)
if [ -z "$FIRST" ]; then
    echo "no samples from the server in raw/ yet"
    exit 0
fi
day=$(basename "$(dirname "$FIRST")"); hh=$(basename "$FIRST" .json | cut -c1-2)
hh=$(printf '%02d' $(( 10#$hh - 10#$hh % 2 )))
START=$(date -u -d "$day $hh:00" +%s)

# The last expected run: the last even hour that is at least 10 minutes in the past
# (a run can take a few minutes because of curl's retries).
NOW=$(date -u +%s)
END=$(( (NOW - 10 * 60) / STEP * STEP ))

has_sample() {   # has_sample <day> <hour>: a file from that run (cron can be a minute or two late)
    ls "raw/$1/$2"0[0-9].json > /dev/null 2>&1
}
has_apple() {    # has_apple <day> <hour>: that run saved Apple data
    local f
    f=$(ls "raw/$1/$2"0[0-9].json 2>/dev/null | head -1 || true)
    [ -n "$f" ] && jq -e '.apple != null' "$f" > /dev/null 2>&1
}

MISSING=0
for (( t = START; t <= END; t += STEP )); do
    d=$(date -u -d "@$t" +%Y-%m-%d)
    h=$(date -u -d "@$t" +%H)
    if ! has_sample "$d" "$h"; then
        echo "missing: $d $h:00 UTC (raw/$d/${h}00.json)"
        MISSING=$((MISSING + 1))
    fi
    # Apple: due at 00/06/12/18; it counts as there if that run or the retry 2 hours later has it
    if (( 10#$h % 6 == 0 )) && (( t + STEP <= END )); then
        h2=$(date -u -d "@$((t + STEP))" +%H)
        if ! has_apple "$d" "$h" && ! has_apple "$d" "$h2"; then
            echo "missing Apple: $d $h:00 UTC (and the retry at $h2:00)"
            MISSING=$((MISSING + 1))
        fi
    fi
done

if (( MISSING == 0 )); then
    echo "no gaps from $(date -u -d "@$START" '+%Y-%m-%d %H:%M') to $(date -u -d "@$END" '+%Y-%m-%d %H:%M') UTC"
fi
