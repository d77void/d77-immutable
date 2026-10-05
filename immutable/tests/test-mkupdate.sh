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

t_done
