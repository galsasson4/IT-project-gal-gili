# YouTube vs Apple Music in Israel

Gili Barak, Gal Sasson
https://github.com/galsasson4/IT-project-gal-gili

## What we collect and why

We want to see where new songs in Israel become hits first - on YouTube or on Apple Music - and how long it takes a song to show up on the other platform. We also want to check if Hebrew songs behave differently from English ones.

Every 2 hours we save the most popular music videos on YouTube in Israel (30 videos, with views, likes and comments). Every 6 hours we also save the Apple Music top 100 chart in Israel. Nobody keeps the view counts or the order of these lists over time, so we collect them ourselves. More details in [SOURCE.md](SOURCE.md).

## Schema

Each sample is saved as `raw/YYYY-MM-DD/HHMM.json` (UTC) with both answers in it: `{"youtube": ..., "apple": ...}`. In runs where Apple isn't sampled, `apple` is `null`. If Apple was due but failed, the file also has `"apple_error"` with the reason, e.g. `"failed after 3 tries (HTTP 504)"`, or `"failed (HTTP 403)"` for errors that curl does not retry.

`data/dataset.csv` will have one row per video/song per sample: `snapshot_utc, source, rank, item_id, title, artist, artist_id, released, views, likes, comments, genre, language, song_key`. Every column and its units are explained in SOURCE.md.

## How to run

Needs `curl` and `jq`, and a free YouTube Data API key saved outside the project:

```
mkdir -p ~/.secrets && chmod 700 ~/.secrets
nano ~/.secrets/youtube_key        # paste the key
chmod 600 ~/.secrets/youtube_key
```

Collect one sample:

```
bin/collect.sh
```

The script moves to the project folder by itself (`cd "$(dirname "$0")/.."`), so cron can run it from anywhere.

Every download runs with `--retry 2 --retry-delay 30` (up to 3 tries, only for temporary errors like a timeout, 429 or 504), `--max-time 60` (so a stuck download doesn't hang the script), and a `--user-agent` with our names, emails and the repo link, so the server's admins know who we are. Each answer must have HTTP code 200 and pass a check with `jq` (not empty, the expected fields are there). The files are downloaded to a temp folder outside `raw/`, and the sample is moved into `raw/` with `mv` only after all checks pass.

Build the table from all the samples (deletes and rebuilds `data/dataset.csv`, so running it twice gives the same file): `bin/normalise.sh`. List the missing samples (every even UTC hour since the server started on 1.12.2026, and the missing Apple samples): `bin/gaps.sh`.

### On the course server

Copy the project to the server (from our VM):

```
rsync -av ~/project/ <user>@194.153.101.137:~/project/
```

The API key is not part of the project, so it isn't copied with the project. Create the key file on the server the same way as above (it must never be in the repo).

Set up cron to run the script every 2 hours:

```
EDITOR=nano crontab -e
```

and add this line:

```
0 */2 * * * /home/gili.barak/project/bin/collect.sh >> /home/gili.barak/collect.log 2>&1
```

Every run writes to `~/collect.log` (outside the project), so we can see what happened.

**Checked on 4.12.2026:** cron ran every 2 hours at the right times - all the YouTube-only runs (0200, 0400, 0800, 1000, 1400, 1600, 2000, 2200 UTC) were saved. Most Apple runs (0000/0600/1200/1800) failed; see "What broke". **After the fix, checked on 4.12.2026:** we ran the new collect.sh by hand on the server at 14:25 UTC. The 1200 UTC Apple run was missing, so the script logged "Apple failed or is missing at 12 UTC, trying again now", got Apple on the first try and saved `raw/2026-12-04/1425.json` with both sources. (The cron run at 1400 UTC still used the old script, so it had no Apple.)

## Findings

Data from 1.12 to 29.12.2026, from `data/findings.json` (built by `bin/analyse.sh`):

- **Hebrew rules both charts.** 82.4% of the songs we saw on YouTube's IL music chart are in Hebrew, and 93.5% on Apple's top 100 IL. YouTube also has Arabic songs (15 songs, 12.6%) and Apple has none. English is rare on both (5 songs on YouTube, 7 on Apple).
- **Most songs are on one platform only.** 73 songs were only on YouTube and 107 only on Apple. Only 46 songs were on both.
- **Who is first:** of the 46, YouTube was first for 16 songs, Apple for 12, 12 showed up on both at about the same time (less than 6 hours apart) and 6 were already on both when we started. So YouTube is a little ahead, but not by much.
- **How long it takes:** the median is 4 hours from YouTube to Apple (36 songs where we could measure it). That's less than the 6 hours between Apple samples, so in practice most songs reach both charts at about the same time.
- **Hebrew vs English:** we can't compare them. 45 of the 46 songs on both platforms are in Hebrew - no English song made it to both charts in this period.
- **Careful:** Apple was not sampled from 20.12 06:00 to 25.12 18:00 (see What broke). A song that joined both charts on those days looks "YouTube first" in our data, so the YouTube-first number may be a bit too high.

## What broke and how we handled it

**7.11.2026 - fashion stores blocked us.** Our first idea was prices in online fashion stores (Shopify's `products.json`). Gymshark answered `403 Request blocked` and the others answered `rate_limited` or a normal web page instead of JSON. We didn't try to get around the blocking (that would break the rules about permission), and moved to music sources that are meant to be accessed automatically.

**18.11.2026 - Apple Music returned something that wasn't JSON.** `jq` failed with "parse error: Invalid numeric literal". The Apple URL redirects to another address and `curl -s` doesn't follow redirects. Fix: `curl -sL`. We added `-L` to the collect script too.

**18.11.2026 - YouTube answered PERMISSION_DENIED.** We saved the API key in `~/.youtube_key`, but the commands read it from `~/.secrets/youtube_key`. `cat` failed, so `KEY` was empty and the request went to YouTube without a key. Fix: moved the key to `~/.secrets/youtube_key` (`chmod 700` on the folder), and then the same key worked.

**18.11.2026 - file name didn't match the download time.** In the first manual sample we downloaded the data, and only a few minutes later created the file, so the name (`1739`) didn't match when the data was really collected. Since the file wasn't committed yet, we deleted it and downloaded again so the name and the data have the same time. That's also why `collect.sh` reads the clock once and saves right after downloading.

**YouTube returns 30 videos, not 50.** We ask for `maxResults=50`, but in all our samples the music list in Israel had 30 videos. We updated SOURCE.md and the size estimate.

**1.12.2026 - ssh to the course server failed from our VM.** `ssh` stopped with "ksshaskpass: Unable to parse phrase" and "Host key verification failed". KDE on our VM sets `SSH_ASKPASS`, so ssh sent its yes/no question to a graphic program (ksshaskpass) that couldn't handle it. Fix: `unset SSH_ASKPASS SSH_ASKPASS_REQUIRE` (added to `~/.bashrc`), so ssh asks in the terminal.

**1.12-4.12.2026 - most Apple samples were missing, and the log said nothing.** When we checked the server on 4.12, the files of exactly the Apple hours (0000/0600/1200/1800 UTC) were missing: on 3.12 all four of them, on 2.12 three of them. All the YouTube-only runs worked. The log had only "saved" lines, no errors.
Diagnosis: we downloaded the Apple URL by hand on the server with `curl -sSL -w "%{http_code}"` and got `HTTP 504, 30.76s` - a "504 Gateway Time-out" page from Apple. Apple's server sometimes doesn't answer (we saw the same 504 once on 7.11). In the two Apple runs that did work, the data was fine.
Why we lost the whole sample: `collect.sh` stops on any error (`set -e`), so when Apple failed, the YouTube data from the same run was thrown away too. And because we used `curl -s` (silent) and `jq -e` (prints nothing), the failure left no trace in the log.
Fix (in collect.sh): Apple gets 3 tries, 30 seconds apart. If all 3 fail, the YouTube data is still saved, with `"apple": null` and `"apple_error"` with the reason, e.g. `"failed after 3 tries (HTTP 504)"`, or `"failed (HTTP 403)"` for errors that curl does not retry, and the next run (2 hours later) tries Apple again. Every log line now starts with the UTC time, YouTube errors are printed (`curl -S`), and a failed Apple try is logged with its HTTP code (`WARNING: Apple try 1 failed (HTTP 504)`), so we can count the failures later. Why this fix: missing data is missing (we don't fill gaps), but there's no reason to lose good YouTube data because the other source failed, and retrying is enough when the failure is temporary. The samples that were lost before the fix stay missing.

**4.12.2026 - the YouTube key could be seen by other users on the server (found before it caused a problem).** The key is part of the YouTube URL, and we passed the URL to curl as an argument. On a shared server, other users can see the full command line of running processes with `ps aux`, key included. Fix: the URL now goes to curl through its input (`curl -K - <<< "url = ..."`), so it never appears in the process list.

**Time zone note.** The server runs on Israel time (UTC+2) and cron uses local time. With `0 */2 * * *` the runs fall on even UTC hours, so Apple is sampled at 00/06/12/18 UTC as planned. When daylight saving time starts in Israel (26.3.2027, UTC+3) the runs will move to odd UTC hours and Apple won't be sampled. Our collection is planned to end before that, so it won't affect our data. If we keep collecting after that, we'll change collect.sh to sample Apple when `UTC hour % 6 < 2`, which works for both even and odd hours.


**19.12.2026 - What gaps.sh found.** We ran `bin/gaps.sh` on all the samples from 1.12 to 19.12. On 1-4.12 whole samples are missing at almost every Apple hour (00/06/12/18 UTC). This is the Apple 504 problem above, from before the fix on 4.12. 1.12 16:00 is also missing (the first day of cron, we don't know why). After the fix there are only two gaps, both explained below. The missing samples stay missing (we don't fill gaps).

**6.12.2026 - Apple failed in both tries.** gaps.sh shows Apple missing at 12:00. In the log: 3 tries at 12:00 (HTTP 504, 504, 502) and 3 more at 14:00 (504, 502, 504). Both runs saved the YouTube data with `apple_error`, so this is exactly what the fix from 4.12 should do. Apple was just down for more than 2 hours.

**9.12.2026 - YouTube failed once.** gaps.sh listed `raw/2026-12-09/1000.json` as missing. In the log: `2026-12-09T10:00:21Z ERROR: YouTube download failed, nothing saved`, and the runs at 08:00 and 12:00 were fine, so it was probably a temporary error. At that time the script tried YouTube only once. Since 12.12 every curl runs with `--retry 2 --retry-delay 30`, so an error like this now gets 2 more tries.

**19.12.2026 - Hebrew song names were cut in the wrong place.** In the first version of normalise.sh, the song_key of "מטריקס" came out as "יקס". We used jq's `index(" - ")` to find the dash between the artist and the song, but jq counts the position in bytes, and a Hebrew letter is 2 bytes in UTF-8, so the cut was too far to the right. Fix: find the dash with a regex (`sub("^.*?\\s[-–]\\s"; "")`), which works by letters. We found it by checking that the same song gets the same song_key on YouTube and Apple.

**20.12-25.12.2026 - Apple could not be reached for almost 6 days.** gaps.sh showed Apple missing at every Apple hour from 20.12 06:00 to 25.12 18:00, also in the retries. YouTube was saved every time, so the fix from 4.12 worked. In the samples, `apple_error` was "failed after 3 tries (HTTP 000)" 47 times, and in the log curl wrote `curl: (7) Failed to connect to rss.marketingtools.apple.com port 443 after 0 ms: Connection refused`. HTTP 000 means curl got no answer at all - the connection was refused before any request was sent. It was refused after 0-10 ms, so it wasn't Apple being slow like the 504 in early December, and it was probably blocked somewhere close to the course server, but we don't know where (maybe on purpose, the course server is unstable by design). It came back by itself on 26.12. We also found that the message "failed after 3 tries" was wrong here: each run took 2 seconds, because curl's `--retry` doesn't retry a refused connection, so there was only one try. What we did: nothing to fix for the outage itself - retrying for 6 days wouldn't help and we don't fill gaps. The missing Apple samples stay missing and we mention them in Findings. Next time we'd look at the log more often, so we notice a long outage sooner.
## What we would do differently

- Check from the terminal that a source really answers `curl` before planning a whole project around it (we lost time on the fashion stores).
- Check the time zone of the server before writing the cron line.
- Start the automatic collection earlier - the manual samples were only once a day, so they can't show changes within a day.
