#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code; patterns are literal
# immutable/build.sh: image identity and account seed lookup.
. "$(dirname "$0")/lib.sh"
T_NAME=build
PROGNAME=mkd77.sh
. "$REPO/immutable/build.sh"

identity() { # <release> -> the two lines appended to os-release
	INCLUDEDIR=$T_TMP/inc$RANDOM
	mkdir -p "$INCLUDEDIR/usr/lib"
	: >"$INCLUDEDIR/usr/lib/d77void-os-release"
	RELEASE=$1 DATE=20261004 d77_image_identity plasma &&
		cat "$INCLUDEDIR/usr/lib/d77void-os-release"
}
t_eq "release recorded" "$(printf 'IMAGE_ID="d77void-plasma"\nIMAGE_VERSION="20261103.2"')" "$(identity 20261103.2)"
t_eq "default is <date>.0" 'IMAGE_VERSION="20261004.0"' "$(identity '' | tail -n 1)"
for bad in 20261103.01 2026110.1 20261103 x 20261103.1x; do
	t_no "invalid release $bad refused" identity "$bad"
done

cd "$T_TMP" && mkdir -p immutable/accounts/x86_64/plasma
t_eq "no seed, no directory" "" "$(d77_accounts_dir x86_64 plasma)"
echo 'root:x:0:0::/root:/bin/sh' >immutable/accounts/x86_64/plasma/passwd
t_eq "seed needs passwd and group" "" "$(d77_accounts_dir x86_64 plasma)"
echo 'root:x:0:' >immutable/accounts/x86_64/plasma/group
t_eq "seed found" "$(pwd -P)/immutable/accounts/x86_64/plasma" "$(d77_accounts_dir x86_64 plasma)"

t_done
