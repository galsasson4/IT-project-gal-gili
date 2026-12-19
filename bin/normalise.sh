#!/bin/bash
# normalise.sh - builds data/dataset.csv from all the samples in raw/YYYY-MM-DD/HHMM.json,
# using the schema in SOURCE.md. One row = one video (YouTube) or one song (Apple) in one sample.
# No parameters. It rebuilds the whole file every time, so running it twice gives the same result.
set -euo pipefail

cd "$(dirname "$0")/.."            # the project folder (this script lives in bin/)

OUT="data/dataset.csv"
rm -f "$OUT"                       # (a) start from scratch
mkdir -p data

TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT

# The jq program: turns one raw file into CSV rows (without a header).
# $snap is the sample time, taken from the file path (the data itself doesn't say when we collected it).
read -r -d '' JQ_ROWS <<'JQ' || true
# clean: the song name for song_key - no brackets, no feat/ft, no punctuation, lowercase
def clean:
    gsub("\\([^)]*\\)|\\[[^\\]]*\\]"; "")
  | gsub("(?i)\\s(feat|ft)\\.?\\s.*$"; "")
  | gsub("[[:punct:]]"; " ")
  | gsub("\\s+"; " ") | ltrimstr(" ") | rtrimstr(" ") | ascii_downcase;

# YouTube titles are usually "Artist - Song": the song name is the part after the first " - "
# (a regex, not index(): jq's index() counts bytes, and a Hebrew letter is 2 bytes)
def yt_song: if test("\\s[-–]\\s") then sub("^.*?\\s[-–]\\s"; "") else . end;

# language of the song name: Hebrew letters -> he, Arabic -> ar, only Latin letters -> en
def lang:
    if test("[\u0590-\u05FF]") then "he"
    elif test("[\u0600-\u06FF]") then "ar"
    elif test("[A-Za-z]") then "en"
    else "other" end;

# numbers come from YouTube as strings ("4857710"); empty when missing
def num: if . == null then null else tonumber end;

(.youtube.items // [] | to_entries[] |
   (.value.snippet.title | yt_song) as $song |
   [ $snap, "youtube", (.key + 1), .value.id,
     .value.snippet.title, .value.snippet.channelTitle, .value.snippet.channelId,
     .value.snippet.publishedAt,
     (.value.statistics.viewCount | num),
     (.value.statistics.likeCount | num),
     (.value.statistics.commentCount | num),
     null,
     ($song | lang),
     ($song | split(" / ")[0] | sub("\\s[-–]\\s.*$"; "") | clean) ]),

(.apple.feed.results // [] | to_entries[] |
   [ $snap, "apple", (.key + 1), .value.id,
     .value.name, .value.artistName, .value.artistId,
     .value.releaseDate,
     null, null, null,
     ([.value.genres[]?.name | select(. != "Music")][0]),
     (.value.name | lang),
     (.value.name | clean) ])
| @csv
JQ

# (b) every raw file -> rows. The path raw/YYYY-MM-DD/HHMM.json gives the time of the sample.
COUNT=0
for f in raw/*/*.json; do
    [ -e "$f" ] || continue
    day=$(basename "$(dirname "$f")")          # YYYY-MM-DD
    hhmm=$(basename "$f" .json)                # HHMM
    if [[ ! "$day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ || ! "$hhmm" =~ ^[0-9]{4}$ ]]; then
        echo "WARNING: skipping $f (name is not raw/YYYY-MM-DD/HHMM.json)" >&2
        continue
    fi
    snap="${day}T${hhmm:0:2}:${hhmm:2:2}:00Z"
    if ! jq -r --arg snap "$snap" "$JQ_ROWS" "$f" >> "$TMP"; then
        echo "WARNING: skipping $f (could not read it as JSON)" >&2
        continue
    fi
    COUNT=$((COUNT + 1))
done

# Header first, then the rows sorted by time and source. -s keeps the rank order inside each
# sample; LC_ALL=C makes the order the same on every computer.
{
    echo "snapshot_utc,source,rank,item_id,title,artist,artist_id,released,views,likes,comments,genre,language,song_key"
    LC_ALL=C sort -s -t, -k1,1 -k2,2 "$TMP"
} > "$OUT"

echo "normalise.sh: $COUNT raw files -> $OUT ($(($(wc -l < "$OUT") - 1)) rows)"
