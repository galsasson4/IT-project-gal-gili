# Pair work

Gili Barak, Gal Sasson

## Week 2 - Project setup and source ideas
- **Gal:** Created the GitHub repo (IT-project-gal-gili) and the first
  README.md, and added Gili as a collaborator. Looked into the YouTube Data
  API as a possible source: what it returns for most popular videos and
  whether it is free.
- **Gili:** Looked for a second music source to compare with YouTube and
  found the Apple Music RSS chart for Israel. Checked that it needs no key
  and returns JSON.
- **Together (one meeting):** Chose which sources to propose in exercise 1
  and wrote the proposal.

## Week 3 - Source approval, manual samples, schema
- **Together** wrote the final project idea

## Week 4 - First try with cron
- **Gili:** co created the commit and took 3 days of samples
- **Gal:** co created the commit and took 2 days of samples

## Week 5 - collect.sh (exercise 4)
- **Gili:** wrote the first version of bin/collect.sh, ran it with the
  real API key, committed and pushed it with the first automatic sample
- **Gal:** reviewed the script against the contract with Claude (AI) and
  suggested fixes: curl timeout, no overwrite in raw/, one date call,
  checks that YouTube and Apple really returned data

### AI use in week 5
We used Claude (AI) to review collect.sh against the project contract and
find edge cases. We decided on the sampling schedule ourselves, tested the
script, and we both understand every line.
Prompts (Gal):
> "זה הקולקט שיצרנו מה אתה היית משאיר או משנה" (what would you keep or change in our collect.sh)
> "זה המתוקן לפי מה ששלחת נקודות לשימור ושיפור" (this is the fixed version, what to keep and improve)

## Week 6 - Moving to the course server (exercise 5)
- **Gili:** copied the project to the course server with rsync, created the
  API key file there (`chmod 600`), and set up the cron line to run
  `collect.sh` every 2 hours. Fixed ssh from our VM (`ksshaskpass` /
  `SSH_ASKPASS`). Checked the server on 4.12 and found that most Apple samples
  were missing; diagnosed it by downloading the Apple URL by hand on the
  server (`HTTP 504`, 30.76s) and found why the YouTube data was lost too
  (`set -e`) and why the log was empty (`curl -s`). Fixed `collect.sh`: Apple
  retries, keeping YouTube when Apple fails (`apple_error`), logging HTTP
  codes, and passing the URL to curl with `-K -` so the key doesn't show in
  `ps`. Deployed the fix to the server and documented everything in README
  ("What broke", time zone note). Used Claude to help diagnose and write the fix.
- **Gal:** reviewed Gili's `collect.sh`, README and SOURCE. Suggested hiding
  the YouTube key from `ps` on the shared server, trying Apple again in the
  next run when it fails, adding the 504 to the limitations in SOURCE, and
  adding the rsync command and the key setup on the server to README. Used
  Claude to review the files.

## Week 7 - A more robust collect.sh (exercise 6)
- **Gal:** updated `collect.sh`. Every curl now runs with `--retry 2
  --retry-delay 30`, `--max-time 60` and a `--user-agent` with our names,
  emails and the repo link. The script checks that the HTTP code is 200 and
  that the JSON is valid (not empty, the expected fields are there) in a temp
  folder outside `raw/`, and only then moves the sample into `raw/` with `mv`.
  Replaced our manual Apple retry loop with curl's `--retry`. Tested the
  script with a fake curl (Apple 200/504/403/HTML, YouTube 200/403/empty/no
  answer, the retry in the next run, no overwrite). Committed and pushed it.
  Used Claude to help write and test the script.
- **Gili:** reviewed Gal's script and tested curl's retry against a server
  that returns 504 (3 tries, one HTTP code, no duplicate file). Deployed the
  new script to the course server with rsync, checked that it's executable
  there, and checked the log after the next cron run. Updated README and
  SOURCE (the new `apple_error` text with the HTTP code). Used Claude to
  review the script (the 504 test was run by Claude). Copied the samples collected on the server since 1.12 into the repo with rsync.

  #Ai use in week 7: We used Claude (AI) initial prompt:
  "יש לי סקריפט bash שרץ על שרת עם cron ומוריד JSON עם curl. אני רוצה לשפר את העמידות שלו עם ניסיונות חוזרים עם השהייה ביניהם, זמן ריצה מקסימלי, user agent, וקבלת הקובץ רק אם התקבל HTTP 200 והוא עבר בדיקת פורמט מחוץ ל-raw/. תסביר לי קודם את הרעיון של כל תנאי ותן לי לנסות לכתוב את זה בעצמי."
## Week 8 - normalise.sh and gaps.sh (exercise 7)
- **Gal:** wrote `bin/normalise.sh` (all raw/ samples -> data/dataset.csv by
  the schema in SOURCE.md, with jq and sort) and `bin/gaps.sh` (lists the
  missing cron runs and missing Apple samples). Found and fixed a bug where
  jq's `index()` counted bytes instead of letters, so Hebrew song names were
  cut wrong ("מטריקס" -> "יקס"). Committed and pushed both scripts, each in
  its own commit. Used Claude to help write and test them.
- **Gili:** reviewed both scripts and had Claude test them on test data
  (missing hour, failed Apple with a retry, broken file). Downloaded the
  server samples with rsync, ran the scripts on all our data, pushed raw/ and
  data/dataset.csv, and updated README (how to run, the gaps found) and
  SOURCE (song_key details, why CSV).
  ## Week 9 - analyse.sh (exercise 8)
- **Gal:** wrote `bin/analyse.sh` (data/dataset.csv -> data/findings.json):
  for every song on both platforms, which one had it first and how many hours
  later it reached the other one, the same split by language, the language
  share on each platform, and the top YouTube videos by views and by views per
  day. Decided that songs already on a chart in our first sample don't get a
  "first seen" time, and that less than 6 hours apart counts as the same time
  (Apple is sampled every 6 hours). Committed and pushed the script. Used
  Claude to help write and test it.
- **Gili:** downloaded the server samples 19.12-29.12 with rsync, ran
  normalise.sh, gaps.sh and analyse.sh on all the data and pushed raw/,
  dataset.csv and findings.json. Found the Apple outage of 20.12-25.12 with
  gaps.sh and the log (HTTP 000, connection refused), and wrote the Findings
  section and the What broke entry in README. Used Claude to read the logs and
  to help write the README text.
