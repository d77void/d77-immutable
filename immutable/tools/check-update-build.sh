#!/bin/bash
# check-update-build.sh: checks what the update build side puts in an ISO.
#
#   check-update-build.sh <iso> [<version>] [<account seed dir>]
#
# Verifies, reading the ISO's LiveOS/squashfs.img without mounting it:
#   - IMAGE_ID and IMAGE_VERSION in the image's os-release, and that the
#     version is <version> when given;
#   - a kernel and an initramfs in /boot;
#   - xdelta3 in /usr/bin, which d77-update needs to update through deltas;
#   - no xbps-install, and the package database still in /var/db/xbps;
#   - no passwd.new-* or group.new-* left in /etc by the account seed;
#   - no ~/.auto.sh in /etc/skel, and the installer icon only in the live
#     layer (LiveOS/live-layer.sqfs);
#   - when a seed dir is given, that every account in it kept its UID/GID
#     (new accounts are listed, not an error).
# Prints one PASS or FAIL line per check and exits 1 if any failed.

set -u

[ $# -ge 1 ] && [ $# -le 3 ] || { sed -n '2,15s/^# \{0,1\}//p' "$0"; exit 2; }
ISO=$1 WANT=${2:-} SEED=${3:-}
for tool in xorriso unsquashfs; do
	command -v "$tool" >/dev/null || { echo "$tool is required" >&2; exit 2; }
done

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
failed=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; failed=1; }

xorriso -osirrox on -indev "$ISO" -extract /LiveOS/squashfs.img "$WORK/root.sqfs" \
	>/dev/null 2>&1 || { echo "FAIL  no LiveOS/squashfs.img in $ISO"; exit 1; }
unsquashfs -no-progress -no-xattrs -d "$WORK/x" "$WORK/root.sqfs" \
	usr/lib/d77void-os-release etc/passwd etc/group >/dev/null 2>&1
unsquashfs -l -no-progress "$WORK/root.sqfs" >"$WORK/list"

osrel=$WORK/x/usr/lib/d77void-os-release
id=$(sed -n 's/^IMAGE_ID="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$osrel" 2>/dev/null)
ver=$(sed -n 's/^IMAGE_VERSION="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$osrel" 2>/dev/null)
[[ $id == d77void-* ]] && pass "IMAGE_ID=$id" || fail "IMAGE_ID missing or invalid ('$id')"
if [[ $ver =~ ^[0-9]{8}\.(0|[1-9][0-9]*)$ ]]; then
	if [ -n "$WANT" ] && [ "$ver" != "$WANT" ]; then
		fail "IMAGE_VERSION=$ver, expected $WANT"
	else
		pass "IMAGE_VERSION=$ver"
	fi
else
	fail "IMAGE_VERSION missing or invalid ('$ver')"
fi
grep -q '^squashfs-root/etc/os-release$' "$WORK/list" && pass "/etc/os-release present" ||
	fail "/etc/os-release missing"

grep -q '^squashfs-root/boot/vmlinuz-' "$WORK/list" && pass "kernel in /boot" || fail "no kernel in /boot"
grep -q '^squashfs-root/boot/initramfs-.*\.img$' "$WORK/list" && pass "initramfs in /boot" ||
	fail "no initramfs in /boot"

grep -q '^squashfs-root/usr/bin/xdelta3$' "$WORK/list" && pass "xdelta3 in the image (delta updates)" ||
	fail "no xdelta3 in the image: updates would always download the whole image"

if grep -q '^squashfs-root/usr/bin/xbps-install$' "$WORK/list"; then
	fail "xbps-install is still in the image (mklive.sh -X, immutable/strip-xbps.sh)"
else
	pass "no xbps-install in the image"
fi
# The initramfs binds /var/db/xbps read-only over /var at every boot.
grep -q '^squashfs-root/var/db/xbps/pkgdb-.*\.plist$' "$WORK/list" && pass "package database kept in /var/db/xbps" ||
	fail "no package database in /var/db/xbps: the slot would not boot"

# Every user's home is made from /etc/skel: nothing from classic d77void's
# ~/.auto.sh, and the installer icon must not reach installed systems.
grep -q '^squashfs-root/etc/skel/\.auto\.sh$' "$WORK/list" &&
	fail "/etc/skel/.auto.sh is in the image" || pass "no .auto.sh in /etc/skel"
grep -q '^squashfs-root/etc/skel/Desktop/install-d77void\.desktop$' "$WORK/list" &&
	fail "the installer icon is in the installed image" || pass "no installer icon in the installed image"
if xorriso -osirrox on -indev "$ISO" -extract /LiveOS/live-layer.sqfs "$WORK/live.sqfs" >/dev/null 2>&1; then
	unsquashfs -lls -no-progress "$WORK/live.sqfs" >"$WORK/live-list" 2>/dev/null
	grep -Eq '^-rwxr-xr-x .* squashfs-root/etc/skel/Desktop/install-d77void\.desktop$' "$WORK/live-list" &&
		pass "installer icon on the live desktop (executable)" ||
		fail "no executable install-d77void.desktop in the live layer's /etc/skel/Desktop"
else
	fail "no LiveOS/live-layer.sqfs in $ISO"
fi

left=$(grep -E '^squashfs-root/etc/(passwd|group)\.new-' "$WORK/list")
[ -z "$left" ] && pass "no passwd/group .new-* left" || fail "left in /etc: ${left//squashfs-root/}"

if [ -n "$SEED" ]; then
	for f in passwd group; do
		[ -s "$SEED/$f" ] || { fail "no $f in seed '$SEED'"; continue; }
		# passwd compares uid:gid, group compares gid
		# shellcheck disable=SC2016 # awk code, expanded by awk
		if [ $f = group ]; then cols='$3'; else cols='$3 ":" $4'; fi
		out=$(awk -F: "NR == FNR { id[\$1] = $cols; next }
			{ cur = $cols }
			\$1 in id { if (id[\$1] != cur) print \"changed \" \$1 \" \" id[\$1] \" -> \" cur; delete id[\$1]; next }
			{ print \"new \" \$1 \" \" cur }
			END { for (n in id) print \"missing \" n }" "$SEED/$f" "$WORK/x/etc/$f")
		bad=$(grep -E '^(changed|missing) ' <<<"$out")
		new=$(grep '^new ' <<<"$out" | cut -d' ' -f2 | tr '\n' ' ')
		if [ -z "$bad" ]; then
			pass "$f keeps every seed account${new:+ (new: $new)}"
		else
			fail "$f: $(tr '\n' ';' <<<"$bad")"
		fi
	done
fi

exit $failed
