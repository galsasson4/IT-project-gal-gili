#!/bin/bash
# analyse.sh - reads data/dataset.csv (built by normalise.sh) and writes data/findings.json:
# where songs in Israel become hits first, on YouTube or on Apple Music, how many hours it
# takes them to show up on the other platform, and whether Hebrew and English songs differ.
# No parameters. Same dataset -> same findings.json (no "generated at" time inside, so
# git only shows a change when the findings really changed).
set -euo pipefail

cd "$(dirname "$0")/.."            # the project folder (this script lives in bin/)

IN="data/dataset.csv"
OUT="data/findings.json"

if [ ! -s "$IN" ]; then
    echo "ERROR: $IN is missing or empty - run bin/normalise.sh first" >&2
    exit 1
fi

TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT

read -r -d '' JQ_ANALYSE <<'JQ' || true
# --- reading the CSV ---------------------------------------------------------------
# dataset.csv is written by jq's @csv: text is in "...", a " inside text is written "",
# numbers have no quotes, and an empty field is just nothing between two commas.
def fields:
  [ scan("(?:^|,)(\"(?:[^\"]|\"\")*\"|[^,]*)")[0]
    | if startswith("\"") then .[1:-1] | gsub("\"\""; "\"") else . end ];

def median:
  sort | length as $n
  | if $n == 0 then null
    elif $n % 2 == 1 then .[($n - 1) / 2]
    else (.[$n / 2 - 1] + .[$n / 2]) / 2 end;

def hours_between($a; $b): (($b | fromdateiso8601) - ($a | fromdateiso8601)) / 3600;
def round1: (. * 10 | round) / 10;

# Apple is sampled only every 6 hours, so a difference of less than 6 hours can't tell
# which platform was first.
def same_time_hours: 6;

[inputs | select(length > 0) | fields] as $lines
| $lines[0] as $head
| [ $lines[1:][] as $l
    | [ range(0; $head | length) | { key: $head[.], value: $l[.] } ] | from_entries
    | .rank = (.rank | tonumber)
    | .views = (if .views == "" then null else .views | tonumber end) ]
  as $rows

# --- the samples -----------------------------------------------------------------
| ($rows | map(.snapshot_utc) | unique) as $snaps
| { youtube: ($rows | map(select(.source == "youtube") | .snapshot_utc) | unique),
    apple:   ($rows | map(select(.source == "apple")   | .snapshot_utc) | unique) } as $by_src
| { youtube: $by_src.youtube[0], apple: $by_src.apple[0] } as $start

# --- one entry per song (same song_key on both platforms = same song) -------------
| [ $rows | map(select(.song_key != "")) | group_by(.song_key)[]
    | (map(select(.source == "youtube")) | sort_by(.snapshot_utc)) as $yt
    | (map(select(.source == "apple"))   | sort_by(.snapshot_utc)) as $ap
    | ($yt[0].snapshot_utc) as $y
    | ($ap[0].snapshot_utc) as $a
    # "already there": seen in the very first sample of that platform, so we don't know
    # when it really got there - only that it was there no later than that.
    | ($y != null and $y == $start.youtube) as $y_already
    | ($a != null and $a == $start.apple)   as $a_already
    | ( if $y == null then "only_apple"
        elif $a == null then "only_youtube"
        elif ($y_already | not) and ($a_already | not) then
             hours_between($y; $a) as $h
             | if $h >= same_time_hours then "youtube"
               elif $h <= -same_time_hours then "apple"
               else "same_time" end
        elif $y_already and ($a_already | not) and $y < $a then "youtube"
        elif $a_already and ($y_already | not) and $a < $y then "apple"
        else "unknown" end ) as $first
    | { song_key: .[0].song_key,
        title: (($ap[0].title) // ($yt[0].title)),
        artist: (($ap[0].artist) // ($yt[0].artist)),
        language: .[0].language,
        first_on: $first,
        hours_youtube_to_apple:
          (if $y != null and $a != null and ($y_already | not) and ($a_already | not)
           then hours_between($y; $a) | round1 else null end),
        youtube: (if $y == null then null else
          { first_seen: $y, already_there_at_start: $y_already,
            best_rank: ($yt | map(.rank) | min), samples: ($yt | length),
            max_views: ($yt | map(.views // 0) | max) } end),
        apple: (if $a == null then null else
          { first_seen: $a, already_there_at_start: $a_already,
            best_rank: ($ap | map(.rank) | min), samples: ($ap | length) } end) } ]
  as $songs

| ($songs | map(select(.youtube != null and .apple != null))) as $both

# who was first, and how long the move to the other platform took (hours)
| def who_first($list):
    { songs_on_both: ($list | length),
      youtube_first: ($list | map(select(.first_on == "youtube")) | length),
      apple_first:   ($list | map(select(.first_on == "apple")) | length),
      same_time:     ($list | map(select(.first_on == "same_time")) | length),
      unknown_already_on_both_at_start: ($list | map(select(.first_on == "unknown")) | length),
      median_hours_youtube_to_apple:
        ($list | map(.hours_youtube_to_apple | select(. != null)) | median
         | if . == null then null else round1 end),
      songs_with_measured_hours: ($list | map(select(.hours_youtube_to_apple != null)) | length) };

  def share($list):
    ($list | length) as $n
    | $list | group_by(.language)
    | map({ key: .[0].language,
            value: { songs: length, percent: (length * 1000 / $n | round / 10) } })
    | from_entries;

  # YouTube videos: views at the first and the last time we saw them
  ( [ $rows | map(select(.source == "youtube" and .views != null)) | group_by(.item_id)[]
      | sort_by(.snapshot_utc) | .[0] as $f | .[-1] as $l
      | hours_between($f.snapshot_utc; $l.snapshot_utc) as $h
      | { title: $l.title, channel: $l.artist, item_id: $l.item_id, language: $l.language,
          views: $l.views, best_rank: (map(.rank) | min),
          views_per_day: (if $h >= 24 then (($l.views - $f.views) / $h * 24 | round) else null end) } ]
  ) as $videos

| {
    about: {
      question: "Where do new songs in Israel become hits first - on YouTube or on Apple Music - how long does it take them to show up on the other platform, and do Hebrew and English songs behave differently?",
      first_sample: $snaps[0],
      last_sample: $snaps[-1],
      samples: { youtube: ($by_src.youtube | length), apple: ($by_src.apple | length) },
      rows: ($rows | length),
      how_to_read: [
        "A song is the same song on both platforms when it has the same song_key (the cleaned song name, see SOURCE.md).",
        "first_on: the platform where we saw the song first. 'same_time' = less than 6 hours apart (Apple is sampled only every 6 hours). 'unknown' = the song was already on both charts in our first samples, so we don't know which came first.",
        "hours_youtube_to_apple: positive = it was on YouTube that many hours before Apple; negative = Apple first. Only for songs that joined both charts after we started collecting.",
        "already_there_at_start: the song was in the first sample of that platform, so its real first day is earlier than first_seen."
      ]
    },
    who_first: who_first($both),
    who_first_by_language:
      ($both | group_by(.language) | map({ key: .[0].language, value: who_first(.) }) | from_entries),
    language_share: {
      youtube: share($songs | map(select(.youtube != null))),
      apple:   share($songs | map(select(.apple != null)))
    },
    songs_on_one_platform_only: {
      only_youtube: ($songs | map(select(.first_on == "only_youtube")) | length),
      only_apple:   ($songs | map(select(.first_on == "only_apple")) | length)
    },
    songs_on_both: ($both | sort_by(.first_on, (.hours_youtube_to_apple // 0) * -1, .song_key)),
    top_youtube_by_views: ($videos | sort_by(-.views) | .[:10]),
    fastest_growing_youtube: ($videos | map(select(.views_per_day != null))
                              | sort_by(-.views_per_day) | .[:10])
  }
JQ

jq -R -n "$JQ_ANALYSE" "$IN" > "$TMP"
mv "$TMP" "$OUT"
trap - EXIT

echo "analyse.sh: $IN -> $OUT"
jq -r '"  \(.who_first.songs_on_both) songs on both platforms: YouTube first \(.who_first.youtube_first), Apple first \(.who_first.apple_first), same time \(.who_first.same_time), unknown \(.who_first.unknown_already_on_both_at_start)"' "$OUT"
