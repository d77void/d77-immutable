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
# network_failure: only a network reason at the end of the log counts.
log=$T_TMP/build.log
cat >"$log" <<'LOG'
noise
ERROR: [trans] failed to download `calamares-3.4.3_1' signature from `https://sourceforge.net/projects/d77void/files/d77void-repo': Connection timed out
ERROR: Transaction failed! see above for errors.
LOG
t_ok "a timeout at the end of the log" network_failure "$log"
t_ok "prints the line it found" grep -q 'Connection timed out' <<<"$(network_failure "$log")"
printf 'curl: (56) Recv failure: Connection reset by peer\n' >"$log"
t_ok "a reset" network_failure "$log"
printf 'curl: (6) Could not resolve host: sourceforge.net\n' >"$log"
t_ok "no DNS" network_failure "$log"
cat >"$log" <<'LOG'
ERROR: [reposync] failed to fetch file `https://repo-default.voidlinux.org/current/musl/x86_64-repodata': Not Found
ERROR: package foo-1.0_1 not found
LOG
t_no "a missing package is not a network failure" network_failure "$log"
{ echo 'Connection timed out'; seq 1 100; } >"$log"
t_no "an error long before the end does not count" network_failure "$log"
: >"$log"
t_no "an empty log" network_failure "$log"

# run: PASS, FAIL (stops), and the one retry after a network failure.
out=$T_TMP/out summary=$T_TMP/out/summary.txt version=20261201.1
mkdir -p "$out"; D77_RETRY_DELAY=0
reset() { rm -f "${out:?}"/*; : >"$summary"; rm -f "$T_TMP/n"; }
flaky() { n=$(($(cat "$T_TMP/n" 2>/dev/null || echo 0) + 1)); echo "$n" >"$T_TMP/n"; if [ "$n" -lt "$1" ]; then echo "Connection timed out"; return 1; fi; echo built; }
reset
t_ok "a step that passes" run s true
t_eq "is one PASS line" "PASS  s" "$(cat "$summary")"
reset
t_no "a failing step stops" bash -c "$(declare -f say run network_failure); out=$out summary=$summary version=$version; run s false"
t_ok "and says so" grep -q '^FAIL  s' "$summary"
reset
t_no "a network failure without D77_NET_RETRY is not retried" bash -c "$(declare -f say run network_failure flaky); out=$out summary=$summary version=$version T_TMP=$T_TMP; run b flaky 2"
t_eq "it ran once" 1 "$(cat "$T_TMP/n")"
reset
t_ok "with D77_NET_RETRY a network failure is retried" bash -c "$(declare -f say run network_failure flaky); out=$out summary=$summary version=$version T_TMP=$T_TMP D77_RETRY_DELAY=0; D77_NET_RETRY=1 run b flaky 2"
t_eq "it ran twice" 2 "$(cat "$T_TMP/n")"
t_ok "the summary says it was retried" grep -q '^RETRY b: network error (Connection timed out)' "$summary"
t_ok "and passed the second time" grep -qx 'PASS  b (second try)' "$summary"
t_ok "the first log is kept" grep -q 'Connection timed out' "$out/b-1.log"
t_eq "and the second is the one that counts" built "$(cat "$out/b.log")"
reset
t_no "only one retry" bash -c "$(declare -f say run network_failure flaky); out=$out summary=$summary version=$version T_TMP=$T_TMP D77_RETRY_DELAY=0; D77_NET_RETRY=1 run b flaky 3"
t_eq "it ran twice, not three times" 2 "$(cat "$T_TMP/n")"
t_ok "and the failure is reported" grep -q '^FAIL  b' "$summary"
reset
t_no "a failure that is not the network is not retried" bash -c "$(declare -f say run network_failure); out=$out summary=$summary version=$version D77_RETRY_DELAY=0; D77_NET_RETRY=1 run b bash -c 'echo ERROR: package not found; exit 1'"
t_no "so there is no first log" test -e "$out/b-1.log"
t_ok "only the build step asks for the retry" grep -qx $'\tD77_NET_RETRY=1 run build sudo ./mkd77.sh -d "$date" -R "$version" -r "$D77REPO" -b plasma -- -T d77void' "$REPO/immutable/tools/weekly-release.sh"
t_no "no other step does" grep -q 'D77_NET_RETRY=1 run \(check\|vm\|publish\)' "$REPO/immutable/tools/weekly-release.sh"

t_ok "the xdelta window check runs before the build" bash -c "a=\$(grep -n 'run xdelta-window' '$REPO/immutable/tools/weekly-release.sh' | cut -d: -f1); b=\$(grep -n 'run build' '$REPO/immutable/tools/weekly-release.sh' | cut -d: -f1); [ -n \"\$a\" ] && [ \"\$a\" -lt \"\$b\" ]"

# delta_summary: what the weekly summary says about the deltas published.
echo '{"deltas": [{"from": "20261102.1", "size": 267386880}, {"from": "20261026.1", "size": 321912832}]}' >"$T_TMP/m.json"
t_eq "deltas listed with their sizes" "PASS  deltas from 20261102.1 (255 MiB), 20261026.1 (307 MiB)" "$(delta_summary "$T_TMP/m.json")"
echo '{"deltas": []}' >"$T_TMP/m.json"
t_ok "no deltas is a warning, not a failure" grep -q '^WARN  no deltas' <<<"$(delta_summary "$T_TMP/m.json")"
echo '{}' >"$T_TMP/m.json"
t_ok "nor is a manifest without the list" grep -q '^WARN  no deltas' <<<"$(delta_summary "$T_TMP/m.json")"

t_done
