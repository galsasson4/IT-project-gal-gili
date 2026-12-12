#!/bin/bash
# collect.sh - saves one sample to raw/YYYY-MM-DD/HHMM.json (UTC), as described in SOURCE.md:
# YouTube (most popular music videos, IL) every run, Apple Music (top 100, IL) every 6 hours
# (00/06/12/18 UTC), or 2 hours later if that Apple run failed. In other runs "apple" is null.
# Every download: curl retries temporary errors (--retry), stops if stuck (--max-time),
# introduces itself (--user-agent), and must return HTTP 200 and valid JSON. Files are
# downloaded to a temp folder outside raw/ and moved into raw/ only after all checks pass.
set -euo pipefail

cd "$(dirname "$0")/.."            # the project folder (this script lives in bin/)

log() { echo "$(date -u '+%Y-%m-%dT%H:%M:%SZ') $*"; }   # every log line starts with the UTC time

USER_AGENT="IT-project-gal-gili/1.0 (Gili Barak, Gal Sasson; gili.barak@post.runi.ac.il, gal.sasson@post.runi.ac.il; +https://github.com/galsasson4/IT-project-gal-gili) curl"

# fetch <url> <output file>: downloads with the course's curl options and prints the HTTP code.
# --retry 2: up to 3 tries in total, only on temporary errors (timeout, 408, 429, 5xx such as 504).
# The URL is passed through curl's input (-K -), not as an argument, so the YouTube key
# doesn't show up in the process list (ps) on the shared server.
fetch() {
    curl -sSL --retry 2 --retry-delay 30 --max-time 60 \
         --user-agent "$USER_AGENT" \
         -o "$2" -w '%{http_code}' -K - <<< "url = \"$1\"" || true
}

KEY=$(cat "$HOME/.secrets/youtube_key")   # the API key is kept outside the project
read -r DAY TIME HOUR <<< "$(date -u '+%Y-%m-%d %H%M %H')"   # one clock reading for all three
OUT="raw/$DAY/$TIME.json"

if [ -e "$OUT" ]; then             # raw/ is append-only: never overwrite an existing sample
    log "ERROR: $OUT already exists" >&2
    exit 1
fi

YT_URL="https://www.googleapis.com/youtube/v3/videos?part=snippet,statistics&chart=mostPopular&regionCode=IL&videoCategoryId=10&maxResults=50&fields=items(id,snippet(publishedAt,channelId,channelTitle,title,defaultAudioLanguage),statistics(viewCount,likeCount,commentCount))&key=$KEY"
APPLE_URL="https://rss.marketingtools.apple.com/api/v2/il/music/most-played/100/songs.json"

TMP=$(mktemp -d)                   # outside raw/
trap 'rm -rf "$TMP"' EXIT          # delete the temp files when the script ends

# --- YouTube: must work, otherwise there is no sample at all ---
CODE=$(fetch "$YT_URL" "$TMP/yt.json")
if [ "$CODE" != "200" ]; then
    MSG=$(jq -r '.error.message // empty' "$TMP/yt.json" 2>/dev/null || true)
    log "ERROR: YouTube answered HTTP $CODE${MSG:+ ($MSG)}, nothing saved" >&2
    exit 1
fi
# valid JSON, at least one video, and every video has an id, a title and a view count
if [ ! -s "$TMP/yt.json" ] || ! jq -e '(.items | length > 0)
        and all(.items[]; .id and .snippet.title and .statistics.viewCount)' \
        "$TMP/yt.json" > /dev/null 2>&1; then
    log "ERROR: YouTube answered 200 but the data is empty or not in the expected format, nothing saved" >&2
    exit 1
fi

# --- Is Apple due? ---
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

# --- Apple: if it fails, the YouTube data is still saved, with an "apple_error" field ---
APPLE_ERROR=""
echo null > "$TMP/apple.json"
if (( APPLE_DUE )); then
    CODE=$(fetch "$APPLE_URL" "$TMP/apple.json")
    if [ "$CODE" != "200" ]; then
        case "$CODE" in   # curl retries only temporary errors (timeout, 408, 429, 5xx)
            000|408|429|5??) APPLE_ERROR="failed after 3 tries (HTTP $CODE)" ;;
            *)               APPLE_ERROR="failed (HTTP $CODE)" ;;
        esac
    elif [ ! -s "$TMP/apple.json" ] || ! jq -e '(.feed.country == "il")
            and (.feed.results | length > 0)
            and all(.feed.results[]; .id and .name)' "$TMP/apple.json" > /dev/null 2>&1; then
        APPLE_ERROR="HTTP 200 but the data is empty or not in the expected format"
    fi
    if [ -n "$APPLE_ERROR" ]; then
        log "WARNING: Apple $APPLE_ERROR"
        echo null > "$TMP/apple.json"
    fi
fi

# --- Put both answers in one file, check it, and only then move it into raw/ ---
jq -n --slurpfile yt "$TMP/yt.json" --slurpfile ap "$TMP/apple.json" --arg err "$APPLE_ERROR" \
    '{youtube: $yt[0], apple: $ap[0]} + (if $err != "" then {apple_error: $err} else {} end)' \
    > "$TMP/sample.json"
if ! jq -e '.youtube.items | length > 0' "$TMP/sample.json" > /dev/null 2>&1; then
    log "ERROR: the combined sample failed the final check, nothing saved" >&2
    exit 1
fi
mkdir -p "raw/$DAY"
mv "$TMP/sample.json" "$OUT"

if [ -n "$APPLE_ERROR" ]; then
    log "saved $OUT without Apple (Apple $APPLE_ERROR)"
else
    log "saved $OUT"
fi
