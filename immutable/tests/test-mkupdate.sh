#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; patterns are literal
# Pure functions of immutable/tools/mkupdate.sh.
. "$(dirname "$0")/lib.sh"
T_NAME=mkupdate
D77_SOURCED=1 . "$REPO/immutable/tools/mkupdate.sh"

# newer: versions compared as numbers, date first, then N.
t_ok "20261103.2 newer than 20261103.1" newer 20261103.2 20261103.1
t_ok "20261103.10 newer than 20261103.9" newer 20261103.10 20261103.9
t_ok "20261104.1 newer than 20261103.10" newer 20261104.1 20261103.10
t_no "same version is not newer" newer 20261103.1 20261103.1
t_no "older date is not newer" newer 20261102.9 20261103.1

# to_prune: keeps the newest $KEEP version names, never $VERSION, ignores
# anything that is not a version.
list=$'20261001.1\n20261001.10\n20261001.2\nlatest.json\n20261102.1\nREADME.txt\n20261201.1'
KEEP=3 VERSION=20261201.1
t_eq "keep 3 of 5" "$(printf '20261001.1\n20261001.2')" "$(to_prune <<<"$list")"
KEEP=1
t_eq "keep 1 of 5" "$(printf '20261001.1\n20261001.2\n20261001.10\n20261102.1')" "$(to_prune <<<"$list")"
KEEP=10
t_eq "keep more than there are" "" "$(to_prune <<<"$list")"
KEEP=1 VERSION=20261001.1
t_eq "never prunes the version being published" \
	"$(printf '20261001.2\n20261001.10\n20261102.1')" "$(to_prune <<<"$list")"
KEEP=3 VERSION=20261201.1
t_eq "empty listing" "" "$(to_prune </dev/null)"

# delta_bases: the newest $NDELTA versions older than the one being
# published, whatever else is listed.
VERSION=20261201.1 NDELTA=2
t_eq "deltas from the two versions before" "$(printf '20261001.10\n20261102.1')" "$(delta_bases <<<"$list")"
NDELTA=1
t_eq "or only from the one before" 20261102.1 "$(delta_bases <<<"$list")"
VERSION=20261001.2 NDELTA=2
t_eq "never from a newer version or from itself" 20261001.1 "$(delta_bases <<<"$list")"
VERSION=20261001.1
t_eq "nothing older, no deltas" "" "$(delta_bases <<<"$list")"
VERSION=20261201.1

# make_xdelta: the window is passed to xdelta3, 512 MiB unless overridden.
# shellcheck disable=SC2317,SC2329 # called by make_xdelta
xdelta3() { echo "$*" >"$T_TMP/xd-args"; }
t_eq "default window is 512 MiB" 536870912 "$D77_DELTA_WINDOW"
make_xdelta a b c
t_ok "make_xdelta passes the window" grep -q -- ' -B 536870912 ' "$T_TMP/xd-args"
t_ok "with the options measured on real images" grep -qx -- '-e -f -0 -S none -B 536870912 -s a b c' "$T_TMP/xd-args"
( D77_DELTA_WINDOW=123; make_xdelta a b c; t_ok "a different window is honoured" grep -q -- ' -B 123 ' "$T_TMP/xd-args" )
unset -f xdelta3

# osrel: reads a key without sourcing the file, with or without quotes.
cat >"$T_TMP/os-release" <<'OS'
NAME="d77void"
IMAGE_ID=d77void-plasma
IMAGE_VERSION="20261103.1"
EVIL="$(touch /tmp/should-not-run)"
OS
t_eq "quoted value" 20261103.1 "$(osrel IMAGE_VERSION "$T_TMP/os-release")"
t_eq "unquoted value" d77void-plasma "$(osrel IMAGE_ID "$T_TMP/os-release")"
t_eq "missing key" "" "$(osrel VERSION_ID "$T_TMP/os-release")"
t_eq "never executes the file" '$(touch /tmp/should-not-run)' "$(osrel EVIL "$T_TMP/os-release")"

# upload: a dropped rsync is tried again, up to D77_UPLOAD_TRIES, resuming.
# shellcheck disable=SC2317,SC2329 # called by upload
rsync() { echo "$*" >>"$T_TMP/rsync-args"; n=$((n + 1)); [ "$n" -ge "$ok_at" ]; }
D77_UPLOAD_TRIES=5 D77_UPLOAD_DELAY=0
n=0 ok_at=3; : >"$T_TMP/rsync-args"
t_ok "an upload dropped twice succeeds on the third try" upload -av a b
t_eq "after exactly three tries" 3 "$(wc -l <"$T_TMP/rsync-args")"
t_ok "each try resumes in a hidden partial directory" grep -q -- '--partial-dir=.rsync-partial' "$T_TMP/rsync-args"
t_ok "and gives up on a stalled connection" grep -q -- '--timeout=' "$T_TMP/rsync-args"
t_ok "with the caller's arguments" grep -qx -- '--partial-dir=.rsync-partial --timeout=300 -av a b' "$T_TMP/rsync-args"
n=0 ok_at=99; : >"$T_TMP/rsync-args"
t_no "an upload that keeps failing fails" upload -av a b
t_eq "after D77_UPLOAD_TRIES tries" 5 "$(wc -l <"$T_TMP/rsync-args")"
unset -f rsync

t_done
