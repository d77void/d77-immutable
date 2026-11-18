#!/bin/bash
# check-xdelta-window.sh: checks that the xdelta3 on this machine makes small
# deltas when data moves by more than its default 64 MiB window, and that it
# rebuilds them the way d77-update does (no options). Run it with the same
# xdelta3 as the image's (the weekly release runs it in the build container).
#
#   immutable/tools/check-xdelta-window.sh
#
# Makes a 160 MiB file and a copy with 80 MiB of new data inserted in the
# middle, so the last 100 MiB are shifted by 80 MiB. Prints PASS or FAIL.

set -u
D77_SOURCED=1 . "$(dirname "$0")/mkupdate.sh"
command -v xdelta3 >/dev/null || { echo "FAIL  xdelta3 is not installed"; exit 1; }
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
failed=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; failed=1; }
MiB=1048576

head -c $((160 * MiB)) /dev/urandom >"$W/old"
{ head -c $((60 * MiB)) "$W/old"; head -c $((80 * MiB)) /dev/urandom; tail -c +$((60 * MiB + 1)) "$W/old"; } >"$W/new"

make_xdelta "$W/old" "$W/new" "$W/d" 2>"$W/err" || { fail "xdelta3 cannot make the delta: $(head -c 200 "$W/err")"; exit 1; }
size=$(( $(stat -c %s "$W/d") / MiB ))
if [ "$size" -le 90 ]; then
	pass "the delta of 80 MiB of new data in 240 MiB is ${size} MiB (window ${D77_DELTA_WINDOW} bytes)"
else
	fail "the delta is ${size} MiB: data that moved by 80 MiB was not matched, so image deltas could be as big as the image"
fi
if xdelta3 -d -c -s "$W/old" "$W/d" 2>"$W/err" | cmp -s - "$W/new"; then
	pass "xdelta3 -d, without options, rebuilds the new file exactly"
else
	fail "xdelta3 -d does not rebuild the new file: $(head -c 200 "$W/err")"
fi
# For reference only: what the default window does here.
xdelta3 -e -f -0 -S none -s "$W/old" "$W/new" "$W/d0" 2>/dev/null &&
	echo "INFO  with the default window the same delta is $(( $(stat -c %s "$W/d0") / MiB )) MiB"
exit "$failed"
