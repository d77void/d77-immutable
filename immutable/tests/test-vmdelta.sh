#!/bin/bash
# shellcheck disable=SC2034,SC2016 # variables are read by the sourced code
# The delta case of vm-failure-tests.sh (immutable/tools/vm-delta-case.sh):
# its signed server, and what the guest does with it, run here against a tiny
# image with the real d77-update, without a VM.
. "$(dirname "$0")/lib.sh"
T_NAME=vmdelta
D77_SOURCED=1 . "$REPO/immutable/d77-update"
. "$REPO/immutable/tools/vm-delta-case.sh"

for tool in minisign xdelta3 mksquashfs unsquashfs grub-editenv; do
	command -v "$tool" >/dev/null || { t_fail "$tool is not installed"; t_done; }
done

# A tiny image that says it is a newer version than DELTA_FROM.
r=$T_TMP/root
mkdir -p "$r/usr/lib" "$r/boot"
printf 'IMAGE_ID="d77void-plasma"\nIMAGE_VERSION="20261201.1"\n' >"$r/usr/lib/d77void-os-release"
echo kernel >"$r/boot/vmlinuz-6.1_1"; echo initrd >"$r/boot/initramfs-6.1_1.img"
head -c 200000 /dev/urandom >"$r/usr/lib/big"
mksquashfs "$r" "$T_TMP/img.sqfs" -quiet -noappend >/dev/null

srv=$T_TMP/srv
t_eq "the server is built for the image's own version" 20261201.1 "$(delta_server_build "$T_TMP/img.sqfs" "$srv" "$T_TMP/keys")"
d=$srv/x86_64/plasma/20261201.1
t_ok "it has a delta" test -s "$d/delta-$DELTA_FROM.xd3"
t_no "and no whole image: the case fails unless the delta is used" test -e "$d/root.sqfs"
t_no "the private key is not in the server" test -e "$srv/test.key"
t_eq "the delta is listed for the claimed old version" "delta-$DELTA_FROM.xd3" "$(manifest_delta "$d/manifest.json" "$DELTA_FROM" | cut -d' ' -f1)"
t_ok "the manifest passes the client's rules" bash -c 'D77_SOURCED=1 . "$1"; check_manifest "$2" x86_64/plasma 20261201.1' _ "$REPO/immutable/d77-update" "$d/manifest.json"

# The guest's side: the same update, as the injected service runs it.
D77_KEY=$srv/test.pub D77_CONF_SYS=$T_TMP/sys.conf D77_CONF_ETC=$T_TMP/etc.conf D77_OS_RELEASE=$T_TMP/os-release
D77_DISK=$T_TMP/disk D77_RUN=$T_TMP/run D77_CMDLINE=$T_TMP/cmdline D77_GRUBENVS=$T_TMP/disk/boot/grub/grubenv
printf 'URL=file://%s\nCHANNEL=x86_64/plasma\nPOLICY=stage\n' "$srv" >"$D77_CONF_SYS"
printf 'IMAGE_VERSION="%s"\n' "$DELTA_FROM" >"$D77_OS_RELEASE"
mkdir -p "$D77_DISK/slots/B" "$D77_DISK/boot/grub"
cp "$T_TMP/img.sqfs" "$D77_DISK/slots/B/root.sqfs"      # the running slot
mkdir -p "$D77_DISK/slots/A"; echo broken >"$D77_DISK/slots/A/root.sqfs"   # the inactive one, left broken by case 3
grub-editenv "$D77_GRUBENVS" create; grub-editenv "$D77_GRUBENVS" set d77_slot=B
echo "BOOT_IMAGE=/slots/B/vmlinuz root=d77:UUID=1 d77.slot=B quiet" >"$D77_CMDLINE"
# shellcheck disable=SC2317,SC2329 # called by extract_boot
open_image() { rmdir "$2" && unsquashfs -q -d "$2" "$1" >/dev/null; }
# shellcheck disable=SC2317,SC2329
close_image() { :; }
out=$( (set -euo pipefail; cmd_stage) 2>&1; echo "rc=$?" )
t_ok "the update ends in staged" grep -q '^staged 20261201.1$' <<<"$out"
t_ok "through the delta" grep -q "delta from $DELTA_FROM" <<<"$out"
t_ok "and the slot holds the image" cmp -s "$T_TMP/img.sqfs" "$D77_DISK/slots/A/root.sqfs"
t_eq "GRUB is asked to try the rebuilt slot" "d77_slot=B d77_try=A " "$(grub-editenv "$D77_GRUBENVS" list | grep -v '=$' | tr '\n' ' ')"
t_ok "and its manifest is written" test -s "$D77_DISK/slots/A/manifest.json"

# Injection into the d77 partition's /etc upper, and its removal.
p=$T_TMP/part; u=$p/state/etc/upper
mkdir -p "$u" "$p/testsrv"; echo log >"$p/delta-test.log"; touch "$u/passwd"
delta_guest_install "$p"
t_ok "the service script is executable and valid" sh -n "$u/sv/$DELTA_SVC/run"
t_ok "it is executable" test -x "$u/sv/$DELTA_SVC/run"
t_eq "the service is enabled like the image's own" "/etc/sv/$DELTA_SVC" "$(readlink "$u/runit/runsvdir/default/$DELTA_SVC")"
t_eq "the client is pointed at the partition's server" "URL=file:///run/d77/disk/testsrv" "$(cat "$u/d77/update.conf")"
t_ok "the system claims the older version" grep -qx "IMAGE_VERSION=\"$DELTA_FROM\"" "$u/os-release"
t_ok "the service trusts only the test key" grep -q 'D77_KEY=/run/d77/disk/testsrv/test.pub' "$u/sv/$DELTA_SVC/run"
t_eq "the client reads that configuration" "file:///run/d77/disk/testsrv" "$(D77_CONF_SYS=/nonexistent D77_CONF_ETC=$u/d77/update.conf conf URL)"
t_eq "the claimed version is read by the client" "$DELTA_FROM" "$(D77_OS_RELEASE=$u/os-release current_version)"
delta_guest_remove "$p"
t_eq "removal leaves only what was there before" "passwd" "$(cd "$u" && find . -mindepth 1 | sed 's|^\./||' | tr '\n' ' ' | sed 's/ $//')"
t_no "and the server and log are gone" test -e "$p/testsrv" -o -e "$p/delta-test.log"

t_done
