#!/bin/bash
# collect.sh - saves one sample to raw/YYYY-MM-DD/HHMM.json (UTC), as described in SOURCE.md:
# YouTube (most popular music videos, IL) every run, Apple Music (top 100, IL) only when
# the UTC hour divides by 6. In other runs "apple" is null.
set -euo pipefail

cd "$(dirname "$0")/.."            # the project folder (this script lives in bin/)

KEY=$(cat "$HOME/.secrets/youtube_key")   # the API key is kept outside the project
read -r DAY TIME HOUR <<< "$(date -u '+%Y-%m-%d %H%M %H')"   # one clock reading for all three
OUT="raw/$DAY/$TIME.json"

if [ -e "$OUT" ]; then             # raw/ is append-only: never overwrite an existing sample
    echo "$OUT already exists" >&2
    exit 1
fi

YT_URL="https://www.googleapis.com/youtube/v3/videos?part=snippet,statistics&chart=mostPopular&regionCode=IL&videoCategoryId=10&maxResults=50&fields=items(id,snippet(publishedAt,channelId,channelTitle,title,defaultAudioLanguage),statistics(viewCount,likeCount,commentCount))&key=$KEY"
APPLE_URL="https://rss.marketingtools.apple.com/api/v2/il/music/most-played/100/songs.json"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT          # delete the temp files when the script ends

# download (curl -f fails on an HTTP error, --max-time stops it from hanging)
curl -sf --max-time 60 "$YT_URL" > "$TMP/yt.json"
if (( 10#$HOUR % 6 == 0 )); then
    curl -sfL --max-time 60 "$APPLE_URL" > "$TMP/apple.json"   # -L: the Apple URL redirects
    jq -e '.feed.results | length > 0' "$TMP/apple.json" > /dev/null   # Apple really returned songs
else
    echo null > "$TMP/apple.json"
fi

# make sure YouTube actually returned videos (not an empty answer)
jq -e '.items | length > 0' "$TMP/yt.json" > /dev/null

# put both answers in one file; jq fails here if one of them isn't valid JSON
jq -n --slurpfile yt "$TMP/yt.json" --slurpfile ap "$TMP/apple.json" \
    '{youtube: $yt[0], apple: $ap[0]}' > "$TMP/sample.json"
mkdir -p "raw/$DAY"
mv "$TMP/sample.json" "$OUT"
echo "saved $OUT"
