#!/bin/bash
# shellcheck disable=SC2034 # T_NAME is read by lib.sh
# immutable/tools/weekly-release.sh: the version of the week.
. "$(dirname "$0")/lib.sh"
T_NAME=weekly
D77_SOURCED=1 . "$REPO/immutable/tools/weekly-release.sh"

t_eq "first release of the day" 20261011.1 "$(next_version 20261011)"
t_eq "older days do not count" 20261011.1 "$(next_version 20261011 20261006.1 20261005.2)"
t_eq "one past the day's highest" 20261011.3 "$(next_version 20261011 20261011.1 20261011.2 20261006.1)"
t_eq "numbers compared as numbers" 20261011.11 "$(next_version 20261011 20261011.9 20261011.10)"
t_eq "a version listed twice (here and published)" 20261011.2 "$(next_version 20261011 20261011.1 20261011.1)"
t_ok "publishing needs every check first" bash -c "grep -n 'run ' '$REPO/immutable/tools/weekly-release.sh' | grep -B10 'run publish' | grep -q 'run vm-failure-tests'"
t_eq "days between two dates" 7 "$(days_since 20261012 20261019)"
t_eq "across a month" 4 "$(days_since 20261029 20261102)"
( unset D77_MIN_DAYS; t_no "without D77_MIN_DAYS nothing is recent" recent_release 20261019.1 20261019 )
( D77_MIN_DAYS=4; t_ok "published today is recent" recent_release 20261019.1 20261019 )
( D77_MIN_DAYS=4; t_ok "3 days ago is recent" recent_release 20261016.2 20261019 )
( D77_MIN_DAYS=4; t_no "4 days ago is not" recent_release 20261015.1 20261019 )
( D77_MIN_DAYS=4; t_no "nothing published: publish" recent_release "" 20261019 )
( D77_MIN_DAYS=four; t_no "a D77_MIN_DAYS that is not a number is ignored" recent_release 20261019.1 20261019 2>/dev/null )
# delta_summary: what the weekly summary says about the deltas published.
echo '{"deltas": [{"from": "20261102.1", "size": 267386880}, {"from": "20261026.1", "size": 321912832}]}' >"$T_TMP/m.json"
t_eq "deltas listed with their sizes" "PASS  deltas from 20261102.1 (255 MiB), 20261026.1 (307 MiB)" "$(delta_summary "$T_TMP/m.json")"
echo '{"deltas": []}' >"$T_TMP/m.json"
t_ok "no deltas is a warning, not a failure" grep -q '^WARN  no deltas' <<<"$(delta_summary "$T_TMP/m.json")"
echo '{}' >"$T_TMP/m.json"
t_ok "nor is a manifest without the list" grep -q '^WARN  no deltas' <<<"$(delta_summary "$T_TMP/m.json")"

t_done
