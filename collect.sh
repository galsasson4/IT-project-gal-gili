#!/bin/bash
# collect.sh - saves one sample to raw/YYYY-MM-DD/HHMM.json (UTC), as described in SOURCE.md:
# YouTube (most popular music videos, IL) every run, Apple Music (top 100, IL) only when
# the UTC hour divides by 6. In other runs "apple" is null.
# Apple often answers "504 Gateway Time-out", so it gets 3 tries. If all 3 fail, the
# YouTube data is saved anyway, with "apple": null and an "apple_error" field, and the
# next run (2 hours later) tries Apple again.
set -euo pipefail

cd "$(dirname "$0")/.."            # the project folder (this script lives in bin/)

log() { echo "$(date -u '+%Y-%m-%dT%H:%M:%SZ') $*"; }   # every log line starts with the UTC time

KEY=$(cat "$HOME/.secrets/youtube_key")   # the API key is kept outside the project
read -r DAY TIME HOUR <<< "$(date -u '+%Y-%m-%d %H%M %H')"   # one clock reading for all three
OUT="raw/$DAY/$TIME.json"

if [ -e "$OUT" ]; then             # raw/ is append-only: never overwrite an existing sample
    log "ERROR: $OUT already exists" >&2
    exit 1
fi

YT_URL="https://www.googleapis.com/youtube/v3/videos?part=snippet,statistics&chart=mostPopular&regionCode=IL&videoCategoryId=10&maxResults=50&fields=items(id,snippet(publishedAt,channelId,channelTitle,title,defaultAudioLanguage),statistics(viewCount,likeCount,commentCount))&key=$KEY"
APPLE_URL="https://rss.marketingtools.apple.com/api/v2/il/music/most-played/100/songs.json"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT          # delete the temp files when the script ends

# YouTube must work, otherwise there is no sample at all.
# The URL (with the key) goes to curl through its input (-K -), not as an argument,
# so other users on the server can't see the key in the process list (ps).
if ! curl -sSf --max-time 60 -K - <<< "url = \"$YT_URL\"" > "$TMP/yt.json"; then
    log "ERROR: YouTube download failed, nothing saved" >&2
    exit 1
fi
if ! jq -e '.items | length > 0' "$TMP/yt.json" > /dev/null; then
    log "ERROR: YouTube returned no videos, nothing saved" >&2
    exit 1
fi

# Is Apple due? Every 6 hours (00/06/12/18 UTC), or 2 hours later (02/08/14/20 UTC)
# if that run failed on Apple or is missing.
APPLE_DUE=0
if (( 10#$HOUR % 6 == 0 )); then
    APPLE_DUE=1
elif (( 10#$HOUR % 6 == 2 )); then
    PREV_HOUR=$(printf '%02d' $((10#$HOUR - 2)))
    PREV=$(ls "raw/$DAY/$PREV_HOUR"*.json 2>/dev/null | head -1 || true)
    if [ -z "$PREV" ] || jq -e 'has("apple_error")' "$PREV" > /dev/null; then
        APPLE_DUE=1
        log "Apple failed or is missing at $PREV_HOUR UTC, trying again now"
    fi
fi

# Apple: up to 3 tries, 30 seconds apart
APPLE_ERROR=""
echo null > "$TMP/apple.json"
if (( APPLE_DUE )); then
    APPLE_OK=0
    for try in 1 2 3; do
        # -L: the Apple URL redirects. -w prints the HTTP code (000 = no answer at all)
        CODE=$(curl -sSL --max-time 45 -o "$TMP/apple.json" -w '%{http_code}' "$APPLE_URL" || true)
        if [ "$CODE" = "200" ] && jq -e '.feed.results | length > 0' "$TMP/apple.json" > /dev/null 2>&1; then
            APPLE_OK=1
            break
        fi
        log "WARNING: Apple try $try failed (HTTP $CODE)"
        if [ "$try" -lt 3 ]; then
            sleep 30
        fi
    done
    if (( ! APPLE_OK )); then
        APPLE_ERROR="failed after 3 tries"
        echo null > "$TMP/apple.json"
    fi
fi

# put both answers in one file; add "apple_error" only when Apple was due but failed
jq -n --slurpfile yt "$TMP/yt.json" --slurpfile ap "$TMP/apple.json" --arg err "$APPLE_ERROR" \
    '{youtube: $yt[0], apple: $ap[0]} + (if $err != "" then {apple_error: $err} else {} end)' \
    > "$TMP/sample.json"
mkdir -p "raw/$DAY"
mv "$TMP/sample.json" "$OUT"

if [ -n "$APPLE_ERROR" ]; then
    log "saved $OUT without Apple (Apple $APPLE_ERROR)"
else
    log "saved $OUT"
fi
